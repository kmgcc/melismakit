[English](ARCHITECTURE.md) | [简体中文](../ARCHITECTURE.md)

# Architecture

MelismaKit is a native music UI toolkit for macOS, iOS, and iPadOS. The core lyrics engine folds lyric documents into an immutable per-frame render snapshot drawn by a shared Metal pipeline while leaving audio playback and clock ownership to the host app. This document outlines the module graph, data flow, rendering pipeline, and core state contracts.

## 1. Modules and Targets

| Target / Product | Responsibility |
|---|---|
| `MelismaModel` | Format-agnostic lyric value types (lines, words, Ruby, translations, romanization, ranges) |
| `MelismaTTML` | Internal shared TTML decoder target |
| `MelismaKit` | Timing preprocessing, timeline, Core Text layout, glyph atlas, Metal renderer, motion, interaction, and public APIs |
| `MelismaBackground` | Standalone fluid artwork backdrop views and reusable `BackdropRenderPass` |
| `MelismaStage` | Single-canvas stage sharing one `CAMetalLayer` and command stream between backdrop and lyrics |
| `MelismaFormats` | Parsing, repair, cleaning, merging, export, and one-step conversion (`LyricsConverter`) across 8 formats |
| `MelismaControls` | Spring-animated vector transport controls |
| `MelismaKitDemo` | macOS AppKit sample app covering word-timed, line-timed, glow, duet/Ruby, and background vocals |
| `MelismaKitProbe` | Deterministic render probe outputting frame timings, cache stats, and offscreen PNGs |
| `MelismaKitBench` | Load and steady-state frame benchmark CLI with JSON output and corpus verification |
| `MelismaKitBenchCore` | Shared benchmark metrics and synthetic TTML generator |
| `MelismaKitParity` | Pixel-parity diagnostics comparing settled-blur caching vs. live re-filtering |
| `MelismaKitTests` | Cross-platform XCTest unit and regression suite |

Dependency direction is defined in [Package.swift](../../Package.swift). `MelismaKit` and `MelismaFormats` independently depend on `MelismaModel` and internal `MelismaTTML` with no cross-dependency between them. `MelismaBackground` and `MelismaControls` have zero internal dependencies. `MelismaStage` composes only `MelismaKit` and `MelismaBackground`. `script/check-architecture.sh --strict` enforces dependency edges, exported products, and test wiring.

### 1.x Compatibility Boundary

Public products are strictly the six `.library` products in `Package.swift`; `MelismaTTML`, Demo, Probe, Bench, Parity, Playground, tests, Fixtures, and `specs/` are not part of the third-party contract. See [API Stability and Release Policy](API_STABILITY.md) for full SemVer and compatibility rules.

## 2. Source Organization and Data Flow

`Sources/MelismaKit/` is organized into `Configuration/`, `Timeline/`, `Motion/`, `Layout/`, `Rendering/`, `View/`, `SwiftUI/`, and `Shaders/`. Core rendering files are `GlyphCache.swift`, `GlyphAtlas.swift`, `LyricsScene.swift`, `LyricsRenderSnapshot.swift`, `LyricsMetalSurface.swift`, `RowBlurPool.swift`, `LyricsMetalRenderer.swift`, and `MetalRenderQueue.swift`.

```text
TTML Data
  │
  ├─ TTMLDecoder
  │    ├─ XML tree & namespace parsing
  │    ├─ Timing parsing (AMLL absolute / W3C relative)
  │    ├─ Duets, background vocals, Ruby, translations, romanization, metadata
  │    └─ LyricsDocument (Equatable, Codable, Sendable value model)
  │
  ├─ TimingPolicy
  │    └─ PreparedGroup / PreparedLine (lead-in, overlap repair, short-gap bridging)
  │
  ├─ LyricsTimeline + LyricsClock
  │    └─ Playing set, highlighted set, scroll focus, interludes, extrapolated clock
  │
  ├─ TextLayoutEngine (Core Text)
  │    └─ Line, word, glyph, Ruby, translation, and romanization geometry & wrapping
  │
  └─ LyricsScene (GroupNode -> LineNode -> WordNode -> GlyphNode)
       └─ LyricsRenderSnapshot (immutable draw instances)
            ├─ .r8Unorm mask pages in GlyphAtlas
            └─ LyricsMetalRenderer -> MetalRenderQueue (dedicated serial render queue)
```

### Decoding, Timing, and Layout

- **`TTMLDecoder`**: `Sendable` value type supporting `.absolute` (default) and `.w3cRelative` timing profiles, emitting immutable `LyricsDocument` values safe to pass across threads and share across views.
- **`TimingPolicy` & `LyricsTimeline`**: Computes `PreparedGroup` display intervals without mutating source timestamps (lead-in, near switches, overlap repair, short-gap bridging up to `3.5 s`, and open-end fallbacks). `LyricsCueSheet` reuses the exact same `TimingPolicy`, `LyricsTimeline`, and `OutroController` logic without allocating UI or GPU resources.
- **`TextLayoutEngine`**: Caches font resolution and metrics by key; resolves independent Latin and CJK fonts/weights; performs `.automatic`/`.natural`/`.balanced` wrapping; aligns mixed Latin/CJK/digit baselines; handles Ruby, translations, word-aligned romanization, long words, RTL, Emoji, and combining characters; and materializes glyphs lazily within viewport + `overscan` with frame-budgeted incremental reflow on resize.

## 3. Cross-Platform Rendering Pipeline

`Platform.swift` defines `MelismaPlatformView` (`NSView` / `UIView`) and `MelismaPlatformMenuItem` (`NSMenuItem` / `UIMenuElement`) so scene state, layout, shaders, and rendering are shared across macOS, iOS, and iPadOS:

| Stage | Implementation |
|---|---|
| Glyph drawing | Core Text rasterizes 8-bit single-channel masks packed into `.r8Unorm` atlas pages and rendered via instanced batches per page |
| Word sweep & ink | Fragment shader analytically blends two ink colors via `smoothstep` (smooth) or `step` (discrete), applies independent top/bottom viewport edge fades, and converts sRGB / Display P3 colors to extended linear sRGB |
| Out-of-focus blur | Per-row separable Gaussian blur over cropped glyph bounds + filter padding, reusing cached settled rows; drops to 1/2 or 1/4 resolution for large radii and composites bilinearly in a single canvas pass |
| Emphasis glow | Local multi-scale blur reconstructing inverse-square falloff, composited back onto the canvas |
| Hover pills & interlude dots | Analytic SDF rounded rectangles and circles drawn inside the same command stream |
| Platform interaction | macOS: hover blur clearing, wheel/trackpad scrolling, right-click menu, overlay pointer suppression; iOS: native `UIScrollView` inertia & bounce, tap highlight, `UIContextMenuInteraction` / `onLongPress` |

## 4. Motion State Machine

- **Scroll springs**: Driven by `springDuration`, `springBounce`, and cadence-aware `dynamicSpringDuration` (with `customPositionSpring` override). Row scale and focus brightness share the position spring pace.
- **Emphasis & glow**: Long syllables drive lift, scale, and glow envelopes that return smoothly to identity on line exit.
- **Interlude breathing**: `LyricsTimeline.interludeLayoutRows` reserves mid-song interlude space through the start of the next line. Under default compact mode (`focusesInterludeSlot && compactsInterludeSlot`), height caps at one plain main row while adjacent rows spring together, keeping the three dots centered between neighboring group bounds.
- **Bidirectional cascade**: `.cascade` seeks stagger rows from the first visible line by `motion.clickStagger` in both forward and backward directions.

## 5. Threading Model and State Ownership

| State | Owner |
|---|---|
| Document, layout, scene, springs, scroll interaction | `LyricsView` (`@MainActor`) |
| Media time, play/pause, seek | Host application |
| Configuration snapshot | Constructed by host, stored by `LyricsView` |
| Decoded document cache | Optional host cache (`LyricsDocument` is `Sendable`) |

- All `LyricsView` access is `@MainActor`; each frame produces one immutable `LyricsRenderSnapshot`.
- `GlyphAtlas` rasterizes missing glyphs off-thread during playback; manual stepping uses a soft 1.5 ms budget. Atlas resets bump a generation counter so stale snapshots and raster jobs cannot reuse evicted pages.
- `MetalRenderQueue` acquires `nextDrawable()`, uploads atlas updates, encodes commands, and commits on a dedicated serial queue, keeping only the latest pending snapshot when the GPU falls behind. Live resize presents synchronously; teardown waits until GPU idle.
- `BackdropRenderPass` consumes main-thread artwork, configuration, and energy snapshots atomically and renders serially.

## 6. Core Rendering Contracts

Regression suites (`BehaviorRegressionTests`, `TimelineTests`, `MotionTests`, `LayoutTests`, `IncrementalInstallationTests`, `OutroControllerTests`, `IOSRenderingTests`) protect these invariants:

- Parallel foreground lines stay illuminated until the group finishes; sequential lines fade on focus transition.
- Blur transitions interpolate smoothly over `effects.blurTransition`, clear during hover/browsing, and restore smoothly afterward.
- `seek: true` recalculates timeline state immediately and cancels in-flight springs.
- Sweep mask control points remain strictly monotonic in text space; minor backward jitter never reverses highlight progress.
- Background vocals expand/collapse with bounce-free interpolation anchored to the transformed main line.
- Smooth exit catch-up finishes within `catchUpMinimum...catchUpMaximum`; discrete mode skips catch-up and fades from its active state.

## 7. Key Design Trade-offs and Evolution

These architectural decisions explain why the current boundaries exist and what trade-offs they accept:

- **Core Animation layer tree -> unified Metal pipeline (0.x -> 1.0)**: Early releases relied on `CALayer` hierarchies with `CIGaussianBlur` and `vImage` blur ladders, creating divergent macOS/iOS code paths and higher compositing cost at high resolution. 1.0 unified rendering onto `.r8Unorm` glyph atlas pages and one Metal pipeline shared across platforms, at the cost of having no CPU fallback when Metal is unavailable.
- **Single-canvas stage (`MelismaStage`)**: Encoding `BackdropRenderPass` and lyrics into one `CAMetalLayer` and command buffer lets `backdropFrameStride` cut backdrop GPU cost and lets the fragment shader read live backdrop pixels on framebuffer-fetch GPUs (avoiding broken two-layer `Plus Lighter` blending on iOS). The trade-off is that arbitrary views cannot be inserted between the backdrop and lyrics.
- **Non-observable `LyricsController`**: `LyricsController` intentionally does not conform to `ObservableObject` or `@Observable`. Clock updates flow straight into `LyricsView` without triggering parent SwiftUI invalidations.
- **Pure Foundation models and format pipeline**: `MelismaModel` and `MelismaFormats` avoid UI, Metal, and media frameworks so CLI tools, extensions, and background importers can link them cleanly.
- **Drawable and blur memory reductions (1.2)**: Lyrics output defaults to dithered 8-bit Display P3 drawables (while keeping 16-bit float internal blending and blur), and backdrop wide Gaussian blur moved from compute passes to two render passes to avoid resident driver buffers.
- **Zero third-party dependencies and privacy boundary**: All six public products link Apple system frameworks only, make no network requests, avoid direct Required Reason APIs such as `ProcessInfo.systemUptime`, bundle `PrivacyInfo.xcprivacy`, and are checked automatically by `script/check-architecture.sh --strict`.
