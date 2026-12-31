[English](CHANGELOG.md) | [简体中文](../../CHANGELOG.md)

# Changelog

Release history begins at `0.2.0`. The format is based on Keep a Changelog, and MelismaKit adheres to Semantic Versioning.

## [Unreleased]

### Added

- In Low Power Mode, lyrics disable row blur and long-note glow and cap the refresh rate at 60 Hz by default. Customize this overlay with `performance.lowPowerMode` without changing the authored configuration.
- With Reduce Motion, rows can fade out, change position, and fade back in. The fluid backdrop still crossfades artwork but stops sampling audio and drawing continuously once settled.
- Align each wrapped lyric row left, center, or right using `layout.horizontalAlignment` or the live Playground control. The default layout and duet lanes are unchanged.

### Fixed

- Fixed an entry-point conflict on macOS and a missing entry point on iOS when Xcode builds the internal `MelismaKitParity` tool as part of the whole package. The six public libraries are unchanged.
- Center lyric typography inside its rounded interaction row without changing focus anchors, hit regions, or intro/interlude spacing.

### Changed

- On iOS, main and backing lyrics now default to `.bold` instead of `.semibold`; translation and romanization lines default to `.semibold` instead of `.regular`. macOS defaults and explicit font weights are unchanged.

### Lyric formats

- Added `LyricsImporter` for plain-text KRC, SPL, SRT and WebVTT without changing the 1.x format or error enums. Supports KRC translations and timed romanization, deferred SPL words and inline WebVTT timestamps. Protected binary KRC is not decoded.

## [1.3.0] - 2026-12-28

### Added

- **Multi-line bracket background vocals**: When `inferBracketBackground` is enabled, lyric lines whose opening and closing parentheses span two adjacent lines are merged into a single background line attached to its parent main line, preserving word-level timestamps and both lines' translations. Remains off by default.
- **Three-line lyric folding**: Co-timestamped original, romanization, and translation lines fold into a single group regardless of the order of the two secondary lines. Applies only to CJK primary lines; regular duet/chorus lines remain untouched. `LyricsCleanReport.foldedRomanizationLineCount` records the number of folded romanization lines.
- **Platform notice cleaning**: Credit stripping now also removes platform notices (such as AI-generation disclaimers, "lyrics for reference only", promotional banners, and NetEase musician attributions) as well as email-only contact lines.
- **Custom credit cleaning rules**: `LyricsCreditRules` allows adding or excluding credit keywords and supplying custom literal or regex notice patterns via `LyricsCleanOptions.creditRules` and `LyricsTrackMergeOptions.creditRules`.
- **`content` classification enum**: `LyricsPipelineResult` and `LyricsConversionResult` add a `content` property distinguishing lyrics, instrumental placeholders, and empty results so placeholder lyrics are not misclassified. `isInstrumentalPlaceholder` is kept for compatibility.
- **Privacy manifests & DocC / SPI readiness**: Bundled `PrivacyInfo.xcprivacy` (no tracking, no data collection, no Required Reason APIs) and `.docc` catalogs in all six public modules, plus root `.spi.yml` for Swift Package Index listing and documentation hosting.
- **Deterministic parser fuzz tests & supply-chain checks**: Added deterministic multi-format and XML mutation fuzz tests in `MelismaFormatsTests` and `MelismaTTMLTests`; `script/check-architecture.sh --strict` now enforces zero third-party dependencies, zero networking imports, Required Reason API guards, `PrivacyInfo.xcprivacy`, `.spi.yml`, and commit-SHA-pinned GitHub Actions.
- **Project website & brand icons**: Added a static single-page GitHub Pages site with automated deployment workflow and updated the web and brand icons to a single-letter `M` mark.

### Changed

- **Unified `GlyphAtlas` timing clock**: Replaced `ProcessInfo.processInfo.systemUptime` in `GlyphAtlas.drain(budget:)` with `CACurrentMediaTime()`, aligning with the rest of `MelismaKit` and removing direct Required Reason API calls.
- **Preserve authored sustained tails by default**: `fixOverlaps` no longer clips authored word tails that extend into the next line, restricting clipping to intra-line overlaps and estimated ends. Set `LyricsRepairOptions.clipAuthoredTails = true` to restore the previous behavior.
- **Fewer false positives on vocal role labels**: Role labels such as lead vocal, singer, or chorus tags are preserved when they appear mid-song, while still stripped at the intro, outro, or adjacent to other credit lines.
- **Text-length-aware end estimation**: Open-ended final lines now estimate 2.5–8 seconds instead of a fixed 4 seconds, and open-ended final words estimate by syllable count up to 3 seconds with `fallbackLastWordDuration` acting as the minimum. Pre-interlude lines also estimate spaced CJK text by character count so lines do not end prematurely.

### Fixed

- **Unparseable side tracks no longer fail main lyrics**: Invalid translation or romanization side tracks are skipped and recorded in `LyricsPipelineResult.skippedSideTracks` instead of throwing.
- **Single-word lines preserve word-timed sweep**: Single-word lines in word-timed LRC and single-word bracketed background vocals now sweep word-by-word; lines without an explicit end and line-timed lyrics remain unchanged.
- **Implausible timestamps no longer invalidate the entire song**: Timestamps beyond 100 hours are treated as corrupted, dropping only the affected line and counting it in `LyricsRepairReport.droppedImplausibleLineCount`. Exporting very large timestamps no longer writes `0`.
- **Co-starting words keep sweep duration**: When a subsequent word in the same line starts at or before the current word, `fixOverlaps` preserves the current word's duration instead of clipping it to zero; partial overlaps are still trimmed.

## [1.2.0] - 2026-12-23

### Added

- **Visible-region on-demand canvas**: When a view extends beyond a clip mask, the lyrics surface can allocate its Metal drawable only for the visible rect while layout, scrolling, and interaction still use the full view bounds. The canvas grows in steps when the rect expands and shrinks after settling to avoid per-frame reallocation.
- **External media control feedback**: Transport controls now animate in response to external triggers such as hardware media keys, Control Center, and headphone remotes. External press highlighting is decoupled from pointer hover and disabled by default; automatic track advance at natural track end does not trigger skip animations.
- **Three interlude layout modes (defaulting to Compact)**: Playground offers Push Following Down, Lift Previous Up, and Compact modes. Compact reserves at most one plain lyric row for the dots and pulls following lines up to remove excess gap; previous layouts remain configurable.

### Changed

- **Compact 8-bit lyrics drawable by default**: Output defaults to dithered 8-bit Display P3, cutting drawable memory in half while keeping internal blending, blur, and glow at 16-bit floating point. 16-bit output remains selectable (and stays enabled automatically where framebuffer fetch is unavailable).
- **Render-pass backdrop blur**: The fluid backdrop's wide Gaussian blur moved from compute passes to two render passes with at most 1/255 visual delta, eliminating roughly 40 MB of persistent driver-retained compute buffers.
- **Reclaim canvas on resource release**: Releasing rendering resources now also releases the lyrics layer's drawable (clearing the surface to transparent) and automatically recreates it with a fresh frame when visible again. Single-canvas stages are unaffected.

### Fixed

- **Eliminate backdrop gradient banding**: Backdrop rendering and shared caches moved to a 16-bit floating-point pipeline with 64×64 blue-noise dithering for integer outputs, removing dark-area banding without adding grain.
- **Prevent occasional stale frames after cropped-canvas release**: Resizing now waits for the previous frame to finish so unpresented frames do not linger inside implicit background transactions and pin the layer.
- **Verification script and test stability**: Fixed failure reporting in `script/verify.sh` under UTF-8 locales and stabilized three layout tests sensitive to frame layout time budgets.

### Documentation

- Added blend-mode recommendations across dark dynamic backdrops, light dynamic backdrops, and solid surfaces.

## [1.1.1] - 2026-12-16

### Fixed

- Mixed Latin and CJK runs on the same line now share a single baseline so digits and CJK characters no longer shift vertically; synchronized across primary lines, translations, romanizations, Ruby annotations, and word emphasis.

## [1.1.0] - 2026-12-15

### Added

- **`LyricsCueSheet` (`MelismaKit`)**: Immutable, `Sendable`, `Equatable`, `Hashable` lyric schedule constructible synchronously on any thread. Reuses the native renderer's timing preprocessing, interlude markers, and outro eligibility to expose display `groups`, index-aligned `sourceGroups`, `interludes`, effective `mediaDuration`, `outroRange`, and visual-advance-free `seekTime(forGroup:)` without creating views, clocks, or rendering resources.
- **Shared configuration & docs**: `LyricsCueSheet` uses the same `LyricsConfiguration` timing and outro settings as `LyricsView` with no duplicate configuration model. Added usage guidance and custom renderer examples to the Lyrics guide.
- **Consumer verification**: Added Swift 6 compilation, background construction, and runtime invocation tests for `LyricsCueSheet` in `Examples/ConsumerSmoke`; `script/verify.sh` runs consumer tests on both macOS and iOS.

### Fixed

- `LyricsView.seekTime(forGroup:)` now returns `nil` instead of an invalid target when the source main line start is `NaN` or infinite, preventing spurious tap, long-press, and context-menu events.

## [1.0.0] - 2026-12-14

### Core Architecture and API Changes

- **Breaking change**: Removed `MelismaKitSwiftUI`. SwiftUI, AppKit, and UIKit now share `MelismaKit`, with `LyricsPlayer` and `LyricsController` replacing the legacy wrapper layer. Tap callbacks use `onLineTap`, and long-press events provide `group` and `seekTime`.
- Documents now carry an optional `sourceID`, structured diagnostics, and an independent `mediaDuration`; `LyricsConfiguration` is organized into eight groups. TTML decoding errors use `TTMLDecodingError`.
- Six public library products: `MelismaKit`, `MelismaModel`, `MelismaFormats`, `MelismaBackground`, `MelismaControls`, and `MelismaStage`. `MelismaFormats` provides multi-format parsing, repair, cleaning, merging, and export. `MelismaTTML` is an internal shared target.
- Pass `rate:` on every `synchronize` call for variable-speed playback, and call `setMediaDuration(_:)` when audio duration arrives asynchronously. Re-attaching a controller restores its latest state; use separate controllers for simultaneously visible surfaces.

### Fixes and Verification

- Delegated iOS and iPadOS lyric drag, deceleration, and edge bounce to native `UIScrollView` while keeping the Metal canvas fixed; auto-follow resume timers start only after deceleration and bounce settle.
- Added live parameter inspection and workspace switching directly from the iOS Playground Now Playing page; the fluid backdrop fills the screen while controls remain inside safe areas.
- Preserved playback position and rate across view switches, allowed scrubbing while paused, cancelled iOS scroll inertia on track changes and seeks, and recalculated open-ended final lines when `mediaDuration` arrives late.
- Improved side-track timing and vocal-part retention, added lossy conversion diagnostics, and wired async task cancellation into parsing and cleaning.
- Kept `MelismaStage` backdrop updates active when no lyrics are loaded, and ensured paused artwork crossfades render through their final frame.
- Moved glyph rasterization outside the cache lock, adapted mask resolution to atlas capacity for ultra-long text, and added standalone Swift 6 consumer build verification for macOS and iOS.

### Lyric Motion and Timing

- Added default top and bottom edge opacity fades (`effects.topEdgeFadeFraction` = 8%, `effects.bottomEdgeFadeFraction` = 14%, configurable 0–50%; set `0` to disable).
- Aligned word lift, emphasis, and glow with line transition timing; added `effects.groupsEmphasisByWord` (disable to emphasize raw timed syllables precisely).
- Synchronized background vocal expansion with main-line delay and spring curves, increased entrance/exit scale range, and added `behavior.timing.backgroundYieldsToNextLine` (enabled by default) so background vocals yield cleanly as the next line enters.
- Shared per-line spring pacing across scale, focus brightness, and position; adaptive springs account for pauses and line intervals, with inactive rows defaulting to `0.98` scale.
- Replaced emphasis glow with a continuous falloff curve governed by exposure and spread; light-colored glow on a shared stage attenuates against bright backdrops before Plus Lighter compositing.
- Kept ongoing word lift, emphasis scale, and horizontal expansion playing on the outgoing line during early transitions while highlight and glow fade independently.
- Unified track offset and visual advance (`behavior.timing.trackOffset = oldTrackOffset - oldGlobalAdvance`). Added `behavior.timing.highlightAdvance` (default `0 s`) to shift continuous sweep timing alone.
- Backward seeks to earlier lines move the target line down first while lower rows follow with `motion.clickStagger`.
- Aligned sweep gradient edges with the first and last characters, fixing delayed start on the first glyph.
- Anchored exit fade and exit blur to line exit with configurable delays (`motion.exitFadeDelay` = `0.08 s`, `motion.exitBlurDelay` = `0.2 s`).
- Set default long-outro parameters: `behavior.outro.minimumDuration = 8 s`, `behavior.outro.hideDelay = 1.8 s`, `motion.outroExitDuration = 1.2 s`, `behavior.outro.fadeDuration = 0.8 s`.

### Added

- **`LyricsConverter`**: Synchronous and asynchronous one-step format conversion from `String` or `Data`, defaulting to `.standard` (structural/timing repair without deleting source text) while preserving detected format, pipeline reports, and lossy export diagnostics.
- **Declarative `MelismaStage`**: `MelismaStage(document:time:isPlaying:mediaDuration:artwork:...)` renders backdrop and lyrics in one Metal canvas without manually holding a `LyricsController`, syncing `isPlaying` to the backdrop; added `Sendable` conformance to `MelismaStageConfiguration`.
- **`MelismaStage` product**: Shares one `CAMetalLayer` and command stream between fluid backdrop and lyrics, redrawing the backdrop every second frame by default (`backdropFrameStride = 2`).
- **`MelismaBackground.BackdropRenderPass`**: Encodes the fluid backdrop into an external command buffer and target texture while reusing cached renders.
- **Extended `LyricsFrame` telemetry**: Added `gpuMilliseconds`, `drawCalls`, `glyphAtlasBytes`, and `glyphAtlasPages`.
- **Playground stage upgrade**: Lyrics page uses `MelismaStage` (solid backgrounds still use standalone `LyricsView`), adds a backdrop frame-rate picker, and surfaces GPU time, draw calls, and glyph atlas metrics in the HUD.

### Rendering and Performance

- Replaced the layer-tree renderer with a single Metal pipeline: glyph masks render via instanced draws from an `.r8Unorm` atlas, word sweep evaluates analytically in the shader, and emphasis glow reconstructs inverse-square falloff via multi-scale filtering.
- Computed out-of-focus depth-of-field blur per row with separable Gaussian passes at 1/2 or 1/4 resolution (progressive 1/2 -> 1/4 downsampling) clamped to each row's written bounds to prevent wide-radius streaking.
- Added `effects.blurRowStep`, `effects.glowExposure`, `effects.glowRadiusScale`, and `effects.inactiveRowScale`; raised `maxBlurRadius` limit to `64` and changed default `wordFadeWidth` to `1.0`.
- Evaluated surface blending in display space alongside linear light to match Core Animation layer compositing.
- Kept clock, springs, incremental layout, and scene snapshots on the main thread while moving `nextDrawable()`, atlas uploads, and command encoding to a dedicated render queue that drops stale snapshots when the GPU falls behind.
- Backed `LyricsView` with a transparent `CAMetalLayer`; `snapshotImage(scale:)` exports the lyrics layer and explicit background color synchronously offscreen (including blur and glow, excluding Stage backdrop).

### Removed

- Legacy layer-tree renderer, live `CIGaussianBlur`, static-row blur baking, `shouldRasterize` anti-jitter workarounds, and the iOS `vImage` blur ladder. `effects.bakesSettledBlur` now controls Metal settled-row reuse.

## [0.5.2] - 2026-12-06

### Fixed

- Secondary lines (translations and romanizations) now consistently use `palette.translation` for both word-timed and line-timed lyrics.
- Seeking backward into an already-played interlude resets the interlude clock so the three-dot breathing animation replays smoothly.

## [0.5.1] - 2026-12-06

### Added

- `LyricsTimingConfiguration.bridgeShortGap`: Extends a line's active interval across short gaps (configurable up to `3.5 s`) so lines do not shrink and blur right before the next line enters, without altering word timestamps or swallowing longer pauses and interludes.
- `LyricsMotionConfiguration.focusInterludeSlot`: Lifts the finished line out of the focus slot during mid-song interludes so the three-dot indicator occupies the top focus slot and transitions smoothly into the next line without overshoot.

## [0.5.0] - 2026-12-06

Unified macOS and iOS / iPadOS into a single cross-platform Swift Package sharing the core rendering engine, adding mobile progressive blur, touch interaction, and rendering optimizations.

### Added

- **Unified macOS 15 and iOS 18 / iPadOS 18 support**: Single `MelismaKit` and `MelismaKitSwiftUI` products link directly on both platforms without source duplication.
- `LyricsConfiguration.systemFontName` (`"system-ui"`): Resolves the platform system font (SF Pro) by weight on macOS and iOS.
- `LyricsConfiguration.horizontalPadding` and `LyricsConfiguration.lineWrapping` (`.automatic` / `.natural` / `.balanced`) for explicit side insets and natural wrapping on narrow viewports.
- `LyricsConfiguration.inactiveRowOpacity` and `LyricsConfiguration.tapHighlight` for inactive row dimming and tap/long-press capsule feedback.
- `LyricsMotionConfiguration.dynamicSpringDuration` and `LyricsMotionConfiguration.browseResumeDelay` for row-height-aware spring pacing and configurable auto-follow resume delay.
- `LyricsView.onUserScroll` (`LyricsScrollEvent`) and `LyricsView.onLongPress` (`LyricsLongPressEvent`).
- Four-step iOS `vImage` progressive blur ladder, normalized `1.0`-scale blur alignment, stepped active-row de-blur, and warm blur retention on exit.
- iOS Simulator CI workflow and iOS rendering/blur regression tests.

### Changed

- Emphasized words now settle gently back toward baseline after peaking during line playback rather than holding until line end; removed 32-point lookup jitter.
- Tap-to-seek cascades bidirectionally and preserves in-flight cascades across small async audio seek jumps.
- Added direct-draw `CALayer` fast path for unhighlighted white glyphs and per-line shared gradient `CGColor` array caching.
- Height-only layout updates (unchanged width) skip text re-layout.

### Fixed

- Fixed inconsistent inactive row brightness caused by a race between initial `darkAlpha` and settled-blur state.
- Fixed `GroupLayers.setRasterized` ignoring initial rasterization scale due to `CGFloat.nan`.
- Fixed iOS display link stalls on visibility-only fade-ins (`alpha == 0`) and premature loop stops after paused seeks before blur baking finished.

## [0.4.0] - 2026-12-05

Reworked romanization layout and added host context-menu extensibility.

### Added

- Preferred `springDuration` (`0.55`) and `springBounce` (`0.75`) for position springs while retaining `positionSpring` as a low-level override.
- `LyricsView.contextMenuItems`: Appends host menu items anywhere in the lyrics column, including gaps between lines.
- `LyricsView.copyLyricsMenuTitle`: Customizes the built-in "Copy Lyrics" item title.
- Smooth reflow springs when toggling translations, romanization, or Ruby annotations, fading new glyphs in and removed glyphs out in place.

### Changed

- Word-aligned romanization: each syllable aligns to its character's leading edge and expands spacing only when wider than the character; line breaks follow the primary lyric text unless widened syllables overflow the column.
- Line-timed romanization renders as a full secondary line above translations.

### Fixed

- Fixed romanization misalignment under non-zero `trackOffset`.
- Fixed missing syllables on multi-character words or words containing internal spaces.
- Removed stray leading whitespace after line wraps.

## [0.3.0] - 2026-11-02

Formalized MelismaKit as a standalone macOS lyrics package and resolved incremental installation and duet interlude issues.

### Added

- Complete integration, configuration, architecture, testing, and contributing documentation.
- `CHANGELOG.md`, issue templates, and pull request template.
- Clear distinction between display offset (`trackOffset`) and tap seek offset (`seekOffset`).

### Changed

- Removed temporary roadmaps and validation logs from the repository; folded reusable rendering contracts into architecture docs and test procedures into the testing guide.
- Updated documentation and examples to use MelismaKit APIs and sample assets.
- Updated README installation version to `0.3.0`.

### Fixed

- Preserved existing lyric layers during incremental installation for continuous transitions across track reloads.
- Aligned duet interlude markers with main-line timing.
- Completed exit highlight fill before blur returns while keeping the final line illuminated.
- Reused per-engine word tokenizers to avoid repeated NaturalLanguage initialization on reflow.

### Verification

- `swift build` (Debug/Release, warnings-as-errors)
- `swift test`
- `MelismaKitProbe` realistic-scale smoke test
- `MelismaKitBench --verify-fixtures`
- `script/bench_gate.py`

## [0.2.2] - 2026-09-23

### Fixed

- Moved parity diagnostics out of the lyric render loop so per-frame paths run only rendering work.
- Reduced playback hitching caused by blur baking.

## [0.2.1] - 2026-09-22

### Added

- Settled-row blur baking so the render server reuses pre-blurred bitmaps on subsequent frames.
- Offscreen bake/live comparison tool `MelismaKitParity`.

### Performance

- Reduced sustained compositing overhead during full-screen and multi-line blurred playback.

## [0.2.0] - 2026-09-12

### Changed

- Renamed package, products, and targets to `MelismaKit` / `MelismaKitSwiftUI`.
- Extracted implementation from host app into a standalone Swift Package retaining decoder, renderer, tests, Demo, and Probe.
- Added standalone build, test, and benchmark entry points.

### Added

- `MelismaKitDemo` samples for word-timed, line-timed, glow, duet/Ruby, and background vocals.
- `MelismaKitProbe` deterministic rendering and screenshot export.
- Performance benchmarks and synthetic TTML corpus.

### Documentation

- Added integration, licensing, and source provenance notes.
- Clarified AMLL attribution and AGPL-3.0-only distribution.

[Unreleased]: https://github.com/kmgcc/melismakit/compare/v1.3.0...HEAD
[1.3.0]: https://github.com/kmgcc/melismakit/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/kmgcc/melismakit/compare/v1.1.1...v1.2.0
[1.1.1]: https://github.com/kmgcc/melismakit/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/kmgcc/melismakit/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/kmgcc/melismakit/compare/v0.5.2...v1.0.0
[0.5.2]: https://github.com/kmgcc/melismakit/compare/v0.5.1...v0.5.2
[0.5.1]: https://github.com/kmgcc/melismakit/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/kmgcc/melismakit/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/kmgcc/melismakit/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/kmgcc/melismakit/releases/tag/v0.3.0
[0.2.2]: https://github.com/kmgcc/melismakit/compare/v0.2.1...v0.2.2
[0.2.1]: https://github.com/kmgcc/melismakit/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/kmgcc/melismakit/tree/v0.2.0
