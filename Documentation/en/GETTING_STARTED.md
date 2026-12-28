[English](GETTING_STARTED.md) | [简体中文](../GETTING_STARTED.md)

# Getting Started

This guide walks through installing MelismaKit 1.x on macOS 15+, iOS 18+, and iPadOS 18+, selecting the right library products, building a first working SwiftUI integration for each capability, and resolving common setup issues.

## Requirements

- **OS**: macOS 15.0+, iOS 18.0+ / iPadOS 18.0+
- **Toolchain**: Swift 6.1+ (Xcode 16.3+)
- **Graphics and frameworks**: Lyrics and backdrop rendering require Metal; transport controls require Core Animation only; lyric parsing and data models depend on Foundation only.
- **Dependencies and privacy**: Zero third-party package dependencies; no network requests, telemetry, or system permissions; all six public products ship `PrivacyInfo.xcprivacy`.

## 1. Installation

### Swift Package Manager

1. Add the package dependency to `Package.swift` (targeting `1.0.0` or later):

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0")
]
```

2. Link only the public products your target needs:

```swift
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "MelismaKit", package: "melismakit"),
        .product(name: "MelismaModel", package: "melismakit"),
        .product(name: "MelismaFormats", package: "melismakit"),
        .product(name: "MelismaBackground", package: "melismakit"),
        .product(name: "MelismaControls", package: "melismakit"),
        .product(name: "MelismaStage", package: "melismakit")
    ]
)
```

### Xcode

1. Choose **File -> Add Package Dependencies...**.
2. Enter `https://github.com/kmgcc/melismakit.git`.
3. Select **Up to Next Major Version** starting from `1.0.0`.
4. Check only the products required for your target.

## 2. Choosing Products by Use Case

| Use Case | Products to Link | Notes |
|---|---|---|
| Word-timed lyrics overlay over your own UI (TTML input) | `MelismaKit` | Includes `LyricsPlayer`, `LyricsView`, `LyricsController`, and `TTMLDecoder` |
| Lyrics from LRC / YRC / QRC / LYS / LYL / LQE sources | `MelismaKit` + `MelismaFormats` | `MelismaFormats` handles detection, repair, cleaning, and merging into `LyricsDocument` |
| Standalone fluid artwork backdrop | `MelismaBackground` | Does not pull in lyric layout or parsers |
| Animated play/pause and skip buttons only | `MelismaControls` | Core Animation only; no Metal dependency |
| Single-canvas backdrop and lyrics together | `MelismaStage` + `MelismaKit` (add `MelismaBackground` for custom grading) | Shares one `CAMetalLayer` and one command buffer |
| Background jobs, CLI tools, lyric converters, or pure model layer | `MelismaFormats` or `MelismaModel` | Pure Foundation; no GPU or UI framework dependencies |

## 3. First Working SwiftUI Integration

### 3.1 Native Lyrics (`MelismaKit`)

The declarative initializer `LyricsPlayer(document:time:isPlaying:)` uses an O(1) storage-identity fast path so periodic `time` updates do not deep-diff the entire `LyricsDocument`:

```swift
import Foundation
import MelismaKit
import SwiftUI

struct MinimalLyricsView: View {
    let ttmlData: Data
    let currentTime: Double
    let isPlaying: Bool
    let onSeek: (Double) -> Void

    @State private var document: LyricsDocument?

    var body: some View {
        LyricsPlayer(
            document: document,
            time: currentTime,
            isPlaying: isPlaying
        )
        .onLineTap { event in
            onSeek(event.seekTime)
        }
        .task(id: ttmlData) {
            document = try? await TTMLDecoder().decodeAsync(ttmlData)
        }
    }
}
```

When you need high-frequency clock updates without invalidating parent SwiftUI views, variable playback rates, or `.cascade` seek transitions, switch to `LyricsController`:

```swift
import MelismaKit
import SwiftUI

struct ControllerLyricsView: View {
    let controller: LyricsController
    let onSeek: (Double) -> Void

    var body: some View {
        LyricsPlayer(controller: controller)
            .onLineTap { event in
                onSeek(event.seekTime)
            }
    }
}
```

Drive the controller directly from your `@MainActor` playback coordinator:

```swift
controller.install(document: document, mediaDuration: 214.0, time: 0, playing: true)
controller.synchronize(time: currentTime, playing: true, rate: 1.0)
controller.synchronize(time: targetTime, playing: true, rate: 1.0, seek: true, motion: .cascade)
```

### 3.2 Fluid Artwork Backdrop (`MelismaBackground`)

`MelismaBackdropView` accepts `CGImage?` on all platforms, and provides `nsImage:` on macOS and `uiImage:` on iOS:

```swift
import CoreGraphics
import MelismaBackground
import SwiftUI

struct MinimalBackdropView: View {
    let artwork: CGImage?
    let isPlaying: Bool

    var body: some View {
        MelismaBackdropView(
            artwork: artwork,
            configuration: .standard,
            isPlaying: isPlaying
        )
        .ignoresSafeArea()
    }
}
```

To drive audio-reactive motion from live metering, pass an `audioEnergyProvider` closure instead of mutating SwiftUI `@State` on every audio callback. The renderer samples the closure on the main thread right before each rendered frame.

### 3.3 Animated Transport Controls (`MelismaControls`)

`TransportControls` arranges previous, play/pause, and next buttons horizontally. Use `PlayPauseButton` and `SkipButton` individually for custom layouts:

```swift
import MelismaControls
import SwiftUI

struct MinimalTransportBar: View {
    @Binding var isPlaying: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void

    var body: some View {
        TransportControls(
            isPlaying: isPlaying,
            canSkipPrevious: true,
            canSkipNext: true,
            configuration: .standard,
            onPrevious: onPrevious,
            onPlayPause: { isPlaying.toggle() },
            onNext: onNext
        )
    }
}
```

For toolbars or mini-players, pass `configuration: .compact`.

### 3.4 Multi-Format Parsing and Conversion (`MelismaFormats`)

For playback display, run `LyricsPipeline(.playback)` to auto-detect the format, apply offset and timing repair, fold bilingual lines, strip credit lines, and truncate long interludes:

```swift
import Foundation
import MelismaFormats

func loadLyricsForPlayback(data: Data) async throws -> LyricsDocument {
    let result = try await LyricsPipeline(.playback).processAsync(data)
    return result.document
}
```

For format conversion (such as converting LRC, YRC, or QRC into TTML or LRC-A2), call `LyricsConverter` and inspect `isLossless` / `diagnostics`:

```swift
import MelismaFormats

func convertLyricsToTTML(_ rawText: String) async throws -> (text: String, isLossless: Bool) {
    let converted = try await LyricsConverter.convertAsync(rawText, to: .ttml)
    return (converted.text, converted.isLossless)
}
```

`LyricsConverter` defaults to `.standard` (deterministic structural and timing repair without deleting original lines). Pass `configuration: .raw` for zero-mutation parsing.

### 3.5 Combined Backdrop and Lyrics (`MelismaStage`)

Use `MelismaStage` to render both the fluid backdrop and lyrics into a single `CAMetalLayer` drawable and command buffer:

```swift
import CoreGraphics
import MelismaKit
import MelismaStage
import SwiftUI

struct MinimalNowPlayingStage: View {
    let document: LyricsDocument?
    let currentTime: Double
    let isPlaying: Bool
    let artwork: CGImage?
    let onSeek: (Double) -> Void

    var body: some View {
        MelismaStage(
            document: document,
            time: currentTime,
            isPlaying: isPlaying,
            artwork: artwork
        )
        .onLineTap { event in
            onSeek(event.seekTime)
        }
    }
}
```

In declarative mode, `isPlaying` drives both the lyric timeline and `stageConfiguration.isPlaying`. To control backdrop playback independently or supply non-1x rates, use `MelismaStage(controller:configuration:stageConfiguration:artwork:audioEnergyProvider:)`.

## 4. Common First-Time Pitfalls

| Symptom | Cause | Fix |
|---|---|---|
| Blank lyrics or backdrop surface in headless CI or non-Metal VM | `LyricsView` and `FluidBackdropView` call `MTLCreateSystemDefaultDevice()` and skip Metal setup when it returns `nil` | Verify rendering on a Metal-capable device or simulator; guard UI tests with `MTLCreateSystemDefaultDevice() != nil`; link only `MelismaFormats` or `MelismaModel` for headless parsing |
| Plus Lighter looks the same as normal blending on an iOS device | The backdrop and lyrics are separate layers, so the blend depends on system compositing | Use `MelismaStage`, which blends both in one canvas. Verify on a physical device with an A14 / M1 or newer chip: the simulator cannot read backdrop pixels and only approximates the result. See [Plus Lighter Looks Unchanged on iOS](STAGE.md#plus-lighter-looks-unchanged-on-ios) |
| Compiler error: no such module `MelismaTTML` | `MelismaTTML` is an internal package target, not an exported product in `Package.swift` | Remove `MelismaTTML` from target dependencies and imports; use `TTMLDecoder` via `MelismaKit` or `MelismaFormats` |
| Cannot find `LyricsDocument`, `LyricsController`, or `BackdropConfiguration` after importing `MelismaStage` | `MelismaStage` does not publicly re-export `MelismaKit` or `MelismaBackground` | Explicitly link and import `MelismaKit` (and `MelismaBackground` when customizing backdrop grading or audio energy) |
| First lyrics view clears unexpectedly when a second view opens | A single `LyricsController` can only attach to one visible surface at a time; attaching to a new view detaches and clears the previous one | Create one `LyricsController` instance per simultaneously visible lyrics surface |
| Declarative `LyricsPlayer` ignores playback rate or `.cascade` seeks | Declarative mode pins `playbackRate` to `1` and does not expose `LyricsSeekMotion` | Switch to `LyricsPlayer(controller:)` and call `controller.synchronize(time:playing:rate:seek:motion:)` |
| `MelismaStage` shows default dark backdrop after passing artwork | `MelismaStage` accepts `CGImage?` on all platforms, and `UIImage.cgImage` is `nil` for `CIImage`-backed images | On macOS use `nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)`; on iOS rasterize via `CIContext().createCGImage(_:from:)` or `UIGraphicsImageRenderer` when `uiImage.cgImage` is `nil` |

## 5. Next Steps

- Run the interactive app: open `Examples/MelismaPlayground/MelismaPlayground.xcodeproj` on macOS or an iOS / iPadOS 18+ Simulator to tune all modules live and export configuration diffs ([MelismaPlayground Guide](../../Examples/MelismaPlayground/README.en.md)).
- Inspect external public API usage: see [Examples/ConsumerSmoke](../../Examples/ConsumerSmoke).
- Review the public API boundary, versioning, and release policy: [API Stability and Release Policy](API_STABILITY.md).
- Dive into module guides:
  - [Lyrics Guide](LYRICS.md) and [Configuration Reference](CONFIGURATION.md)
  - [Background Guide](BACKGROUND.md)
  - [Controls Guide](CONTROLS.md)
  - [Formats Guide](FORMATS.md) and [Data Model Reference](MODEL.md)
  - [Stage Guide](STAGE.md) and [Playback Integration](PLAYBACK_INTEGRATION.md)
