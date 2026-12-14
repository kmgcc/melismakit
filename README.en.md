[English](README.en.md) | [简体中文](README.md)

# MelismaKit

**Native Music UI Toolkit for Apple Platforms**

Native Swift music UI toolkit for macOS 15+, iOS 18+, and iPadOS 18+. Built without WebViews on Core Text, Metal, and Core Animation, MelismaKit provides word-timed lyrics rendering, artwork-driven fluid backdrops, animated transport controls, and multi-format lyric parsing, cleaning, and conversion.

<p align="center">
  <img src="Documentation/images/playback-preview.webp" width="688" alt="Static preview of MelismaKit lyrics showing word-level highlight, duet alignment, Chinese translation, and depth-of-field blur">
</p>

## Core Capabilities

### Native Lyrics Rendering (`MelismaKit`)

Lays out text with Core Text and renders through a single Metal pipeline capable of up to 120 Hz ProMotion refresh rates. Glyphs are cached in an `.r8Unorm` texture atlas, word sweep masks are evaluated analytically in the fragment shader, long-syllable emphasis glow is reconstructed on local multi-scale textures, and out-of-focus rows receive per-row depth-of-field blur.

- Supports smooth word-by-word sweep and discrete highlight modes, emphasis float/scale/glow, independent background vocal expansion, and three-dot interlude indicators.
- Supports duet split alignment, multi-language translations, Japanese Ruby annotations, romanization, RTL text, and separate Latin/CJK font and weight configuration.
- Exposes SwiftUI `LyricsPlayer` (declarative mode and zero-parent-redraw `LyricsController` mode) alongside native AppKit/UIKit `LyricsView`.

<p align="center">
  <img src="Documentation/images/playback.gif" width="688" alt="Side-by-side animated playback preview of two tracks in MelismaKit">
</p>

| | |
| :---: | :---: |
| <img src="Documentation/images/word-highlight.png" width="440" alt="Word sweep highlight and duet alignment"> | <img src="Documentation/images/ruby.png" width="440" alt="Japanese Ruby annotations and romanization above primary text"> |
| Word-level sweep and duet alignment | Japanese Ruby, translation, and romanization |
| <img src="Documentation/images/interlude-dots.png" width="440" alt="Three-dot interlude breathing indicator"> | <img src="Documentation/images/glow.png" width="440" alt="Long-syllable emphasis float and glow"> |
| Interlude three-dot breathing indicator | Long-syllable emphasis float, glow, and background vocals |

### Fluid Artwork Backdrop (`MelismaBackground`)

Metal fluid-mesh and quarter-resolution Gaussian blur pipeline exposed via `MelismaBackdropView` (SwiftUI) and `FluidBackdropView` (AppKit/UIKit).

- Crossfades between album covers (default 0.8 s) with perceptual saturation, dimming, and shadow lift controls so bright covers remain readable behind foreground UI.
- Supports 4-band audio reactivity (`BackdropAudioEnergy`) and a per-frame `audioEnergyProvider` closure so audio analysis feeds the renderer without triggering SwiftUI invalidation on every sample.
- Automatically relaxes and pauses the display loop when `isPlaying` is `false` and `pauseWhenIdle` is `true` (default).

<p align="center">
  <img src="Documentation/images/backdrop-preview.png" width="688" alt="Three live Metal MelismaBackground fluid silk renders generated from distinct artwork palettes">
</p>

### Animated Transport Controls (`MelismaControls`)

Provides a morphing play/pause button (`PlayPauseButton`), three-arrow vector relay skip buttons (`SkipButton`), and a three-button transport bar (`TransportControls`), backed by native `PlayPauseButtonView`, `SkipButtonView`, and `TransportControlsView`.

- All spring choreography and vector morphing run natively on the Core Animation render server with zero SwiftUI `@State` animation drivers.
- Ships platform-adaptive geometry (`ControlMetrics.regular`: 36 pt hit target on macOS, 44 pt on iOS/iPadOS; `ControlMetrics.compact`: 26 pt hit target).
- Supports 18 blend modes (`ControlBlendMode`), configurable haptic feedback, and system Reduce Motion adaptation. Does not require Metal.

<p align="center">
  <img src="Documentation/images/controls.gif" width="680" alt="Animated demonstration of MelismaControls play/pause morphing and three-arrow skip relay">
</p>

### Multi-Format Lyric Processing and Conversion (`MelismaFormats` and `MelismaModel`)

Pure Foundation implementation with no UI framework or GPU dependencies, suitable for apps, extensions, and CLI tools.

- Auto-detects and parses 8 formats: `TTML`, `LRC`, `LRC-A2`, `YRC`, `QRC`, `LYS`, `LYL`, and `LQE`.
- `LyricsPipeline` runs a deterministic 7-stage flow covering offset/bounds repair, bilingual folding, credit stripping, interlude truncation, bracket-based background/duet inference, and side-track merging with `.raw`, `.standard`, and `.playback` presets.
- `LyricsConverter` and `LyricsExporter` serialize documents to `TTML`, `LRC`, or `LRC-A2` while emitting structured loss diagnostics (`LyricsExportDiagnostic`) whenever a target format cannot represent a feature.

### Single-Canvas Stage Compositing (`MelismaStage`)

`MelismaStage` (SwiftUI) and `MelismaStageView` (AppKit/UIKit) encode both the animated backdrop and lyrics into a single `CAMetalLayer` drawable and one command buffer. Default `backdropFrameStride` is `2` (30 fps backdrop at 60 fps lyrics, 60 fps backdrop at 120 fps lyrics).

## Requirements and Installation

- **Platforms**: macOS 15.0+, iOS 18.0+ / iPadOS 18.0+
- **Toolchain**: Swift 6.1+ (package builds in Swift 5 language mode)
- **Graphics**: Metal is required for `MelismaKit`, `MelismaBackground`, and `MelismaStage`. `MelismaControls` uses Core Animation only. `MelismaModel` and `MelismaFormats` depend only on Foundation and require no GPU.

This documentation targets **MelismaKit 1.0**.

### Swift Package Manager

Add the package dependency to `Package.swift` (targeting `1.0.0`):

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0")
]
```

Link only the products your target uses:

```swift
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "MelismaKit", package: "melismakit"),
        .product(name: "MelismaBackground", package: "melismakit"),
        .product(name: "MelismaControls", package: "melismakit"),
        .product(name: "MelismaFormats", package: "melismakit"),
        .product(name: "MelismaStage", package: "melismakit")
    ]
)
```

### Xcode

1. Choose **File -> Add Package Dependencies...**.
2. Enter `https://github.com/kmgcc/melismakit.git`.
3. Select **Up to Next Major Version** starting from `1.0.0`.
4. Check the required library products and add them to your app target.

## Module Selection

MelismaKit exports 6 public library products:

| Product | Purpose | Graphics / Framework Dependencies |
|---|---|---|
| `MelismaKit` | SwiftUI `LyricsPlayer`, native `LyricsView`, `LyricsController`, `LyricsConfiguration`, and `TTMLDecoder` | Metal, Core Text, SwiftUI / AppKit / UIKit |
| `MelismaBackground` | Standalone fluid artwork backdrop (`MelismaBackdropView`, `FluidBackdropView`) | Metal, MetalKit, SwiftUI / AppKit / UIKit |
| `MelismaControls` | Animated transport buttons (`TransportControls`, `PlayPauseButton`, `SkipButton`) | Core Animation, SwiftUI / AppKit / UIKit (no Metal) |
| `MelismaFormats` | 8-format detection, parsing, repair, cleaning, merging, and export (also re-exports `MelismaModel` and `TTMLDecoder`) | Foundation only (no GPU) |
| `MelismaModel` | Format-agnostic lyric value types (`LyricsDocument`, `LyricGroup`, `LyricLine`, `LyricWord`) | Foundation only (no GPU) |
| `MelismaStage` | Single-canvas backdrop and lyrics surface (`MelismaStage`, `MelismaStageView`) | Metal, SwiftUI / AppKit / UIKit |

Notes on module boundaries:

- `MelismaTTML` is an internal target, not a public library product. Do not link or import `MelismaTTML` directly; access `TTMLDecoder` through `MelismaKit` or `MelismaFormats`.
- `MelismaStage` does not publicly re-export `MelismaKit` or `MelismaBackground`. Link and import `MelismaKit` when referencing `LyricsDocument`, `LyricsController`, or `LyricsConfiguration`, and `MelismaBackground` when configuring `BackdropConfiguration` or `BackdropAudioEnergy`.

## Minimal Examples

### 1. Native Lyrics (`MelismaKit`)

Decode once via `let document = try await TTMLDecoder().decodeAsync(ttmlData)`, then drive `LyricsPlayer`:

```swift
import MelismaKit
import SwiftUI

struct LyricsPanel: View {
    let document: LyricsDocument
    let time: Double
    let isPlaying: Bool
    let seek: (Double) -> Void

    var body: some View {
        LyricsPlayer(document: document, time: time, isPlaying: isPlaying)
            .onLineTap { seek($0.seekTime) }
    }
}
```

### 2. Fluid Artwork Backdrop (`MelismaBackground`)

```swift
import CoreGraphics
import MelismaBackground
import SwiftUI

struct CoverBackdrop: View {
    let artwork: CGImage?
    let isPlaying: Bool

    var body: some View {
        MelismaBackdropView(
            artwork: artwork,
            configuration: .standard,
            isPlaying: isPlaying
        )
    }
}
```

### 3. Animated Transport Controls (`MelismaControls`)

```swift
import MelismaControls
import SwiftUI

struct PlaybackBar: View {
    let isPlaying: Bool
    let onPrevious: () -> Void
    let onPlayPause: () -> Void
    let onNext: () -> Void

    var body: some View {
        TransportControls(
            isPlaying: isPlaying,
            configuration: .standard,
            onPrevious: onPrevious,
            onPlayPause: onPlayPause,
            onNext: onNext
        )
    }
}
```

### 4. Multi-Format Parsing and Conversion (`MelismaFormats`)

```swift
import MelismaFormats

func convertToTTML(_ rawLyrics: String) async throws -> String {
    let result = try await LyricsConverter.convertAsync(rawLyrics, to: .ttml)
    return result.text
}
```

### 5. Combined Backdrop and Lyrics (`MelismaStage`)

```swift
import CoreGraphics
import MelismaKit
import MelismaStage
import SwiftUI

struct NowPlayingStage: View {
    let document: LyricsDocument?
    let time: Double
    let isPlaying: Bool
    let artwork: CGImage?
    let seek: (Double) -> Void

    var body: some View {
        MelismaStage(
            document: document,
            time: time,
            isPlaying: isPlaying,
            artwork: artwork
        )
        .onLineTap { seek($0.seekTime) }
    }
}
```

## Example Projects

- **[Examples/MelismaPlayground](Examples/MelismaPlayground/README.md)**: Cross-platform (macOS / iOS / iPadOS) SwiftUI visual tuning and Now Playing app covering Lyrics, Formats, Controls, Background, and Now Playing views, with live configuration inspection, diff-only Swift export, and a performance HUD. Open `Examples/MelismaPlayground/MelismaPlayground.xcodeproj` in Xcode to run.
- **[Examples/ConsumerSmoke](Examples/ConsumerSmoke)**: Separate-identity Swift package that verifies all 6 public products compile against public API symbols under Swift 6 concurrency checks.

## Documentation

Most deep-dive module guides are currently maintained in Chinese, with bilingual entry guides for getting started.

| Area | Document | Coverage |
|---|---|---|
| Getting Started | [Getting Started (EN)](Documentation/GETTING_STARTED.en.md) / [快速开始 (ZH)](Documentation/GETTING_STARTED.md) | Installation, module selection, first working integration, and common pitfalls |
| Index | [Documentation Index (ZH)](Documentation/README.md) | Full catalog of public guides and references |
| Lyrics | [LYRICS.md](Documentation/LYRICS.md) | `LyricsPlayer`, `LyricsView`, `LyricsController`, callbacks, context menus, and outro state |
| Configuration | [CONFIGURATION.md](Documentation/CONFIGURATION.md) | Full `LyricsConfiguration` reference, macOS/iOS defaults, and presets |
| Backdrop | [BACKGROUND.md](Documentation/BACKGROUND.md) | `MelismaBackdropView`, `FluidBackdropView`, color grading, and audio energy input |
| Controls | [CONTROLS.md](Documentation/CONTROLS.md) | `TransportControls`, `PlayPauseButton`, `SkipButton`, metrics, blend modes, and motion |
| Formats | [FORMATS.md](Documentation/FORMATS.md) | 8-format parser, 7-stage pipeline, repair/clean options, side-track merge, and export diagnostics |
| Model | [MODEL.md](Documentation/MODEL.md) | `LyricsDocument`, `LyricGroup`, `LyricLine`, `LyricWord`, and timing semantics |
| Stage | [STAGE.md](Documentation/STAGE.md) | `MelismaStage`, `MelismaStageView`, frame stride, layout frames, and resource teardown |
| Playback | [PLAYBACK_INTEGRATION.md](Documentation/PLAYBACK_INTEGRATION.md) | Clock synchronization, playback rate, seek transitions, multi-view handling, and audio metering |
| Engineering | [ARCHITECTURE.md](Documentation/ARCHITECTURE.md) | Decoding, layout, Metal pipeline, glyph atlas, and caching design |
| Engineering | [PERFORMANCE.md](Documentation/PERFORMANCE.md) | GPU/CPU frame budgets, benchmark methodology, and local regression checks |
| Engineering | [TESTING.md](Documentation/TESTING.md) | Unit tests, deterministic render probes, and parity verification |
| Releases | [CHANGELOG.md](CHANGELOG.md) | Release history and notable changes |

## Projects Using MelismaKit

- **[Muci](https://player.kmgccc.cn)** ([GitHub](https://github.com/kmgcc/Muci)): Native local music player for macOS powered by MelismaKit for word-timed lyrics, fluid cover backdrops, and transport controls.
- **[MeloX](https://melox.luoxe.cn)** ([GitHub](https://github.com/youshen2/MeloX)): Native third-party NetEase Cloud Music client for iOS and macOS using MelismaKit for word-timed lyrics rendering.

If your app ships with MelismaKit, open a pull request or issue with the project name, URL, and modules used.

## Related Projects

- **[apple-like-waves](https://github.com/kmgcc/apple-like-waves)**: Audio spectrum visualizer inspired by Apple's system animations, available for Swift and the web. Maintained independently from MelismaKit, it complements music player visual interfaces and can be paired alongside it as needed.

## Acknowledgments and License

MelismaKit translates and adapts lyric timing, layout, motion curves, and format parsing rules from [AMLL (Apple Music-like Lyrics)](https://github.com/steve-xmh/applemusic-like-lyrics) into native Swift, Metal, Core Text, and Core Animation implementations for Apple platforms. Thanks to [@Steve-xmh](https://github.com/Steve-xmh) and the AMLL contributors.

Distributed under the **GNU Affero General Public License v3.0 (AGPL-3.0-only)**. See [LICENSE](LICENSE) for full terms and [NOTICE](NOTICE) for upstream attribution and third-party notices.
