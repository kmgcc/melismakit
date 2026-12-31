[English](BACKGROUND.md) | [简体中文](../BACKGROUND.md)

# MelismaBackground Guide

`MelismaBackground` is a Metal-powered fluid artwork backdrop library for Apple platforms. It downsamples album artwork to a `256x256` texture, runs a three-layer rotating composition, quarter-resolution separable Gaussian blur (render passes only, no compute passes), and a `64x64` monotonic silk-fold mesh, with smooth artwork crossfades, 4-band audio reactivity, and automatic idle sleep.

In `Package.swift`, `MelismaBackground` has zero dependency on `MelismaKit`, `MelismaModel`, or any other package target; it bundles only its own Metal shaders.

## When to Use MelismaBackground vs. MelismaStage

- **Use `MelismaBackground` standalone** when you do not display synchronized lyrics alongside the backdrop (such as media cards, album headers, custom overlays, or your own Metal pipeline).
- **Use `MelismaStage`** when displaying both the fluid backdrop and `MelismaKit` lyrics together. Stacking `MelismaBackdropView` under `LyricsPlayer` in a `ZStack` uses two `CAMetalLayer`s and two command buffers; `MelismaStage` encodes `BackdropRenderPass` and lyrics in a single drawable and command buffer.

## Installation and Requirements

- **OS**: macOS 15+, iOS 18+, iPadOS 18+
- **Toolchain**: Swift 6.1+
- **Graphics**: Metal (render passes only; no compute passes)

```swift
// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "MyPlayer",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "MyPlayer",
            dependencies: [
                .product(name: "MelismaBackground", package: "melismakit"),
            ]
        ),
    ]
)
```

Import `MelismaBackground` for `MelismaBackdropView` and `FluidBackdropView` (no `MetalKit` import needed). Import `Metal` additionally when using `BackdropRenderPass`.

## Minimal SwiftUI Integration

`MelismaBackdropView` is a `@MainActor` SwiftUI wrapper around `FluidBackdropView`. Pass `CGImage?` on all platforms, or use platform convenience initializers (`artwork: NSImage` / `nsImage:` on macOS; `artwork: UIImage` / `uiImage:` on iOS/iPadOS):

```swift
import CoreGraphics
import MelismaBackground
import SwiftUI

struct NowPlayingBackdrop: View {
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

If a parent view refreshes frequently, pre-cache a `CGImage` and use `artwork: CGImage?` so macOS `NSImage.cgImage(...)` does not allocate a new instance on every body evaluation and retrigger crossfades.

## Common Scenarios

### Artwork Crossfades and Fallback

`MelismaBackdropView` and `FluidBackdropView` detect artwork changes by `CGImage` reference identity (`!==`):

1. Initial mount displays the artwork immediately without a transition.
2. Subsequent artwork updates crossfade with an ease-out cubic curve over `configuration.crossfadeDuration` (default `0.8 s`). Set `<= 0.001` or call `FluidBackdropView.setArtwork(_:animated: false)` for an instant cut.
3. Passing `nil` (or failing upload) crossfades to a procedurally generated `64x64` deep-slate dual-glow fallback texture.
4. Artwork with alpha channels composites over opaque `RGB(0.04, 0.05, 0.08)` before upload to avoid transparent edge artifacts.

### Color Grading and Motion Tuning

The shader pipeline applies pre-dimming (`dimAmount`), Rec.709 saturation (`saturation`), quarter-resolution Gaussian blur (`blurScale`), `64x64` silk-fold mesh warping (`foldIntensity`, `flowSpeed`), shadow mist lift (`shadowLift`), perceptual gamut taming, soft near-white legibility ceiling, overall brightness (`brightness`), and 64×64 isotropic blue-noise dithering (`ditherStrength`) on integer pixel formats (floating-point targets such as `.rgba16Float` bypass dithering automatically).

For high legibility beneath light text or controls:

```swift
import MelismaBackground

let lyricFriendlyConfig = BackdropConfiguration(
    saturation: 1.50,
    dimAmount: 0.42,
    shadowLift: 0.06,
    brightness: 0.92,
    blurScale: 0.90,
    foldIntensity: 0.85,
    flowSpeed: 0.80,
    ditherStrength: 1.0
)
```

- Set `foldIntensity = 0` for a flat rotating blurred palette without mesh folding.
- Set `flowSpeed = 0` to freeze continuous drift while preserving artwork crossfades and audio pulses.

### Reduce Motion

`FluidBackdropView` follows the system setting unless overridden through `reduceMotionOverride`. `MelismaBackdropView` forwards the SwiftUI accessibility preference. For a custom compositor, set `BackdropRenderPass.isReduceMotionEnabled` when system preferences change. With `.forceReduced` or system Reduce Motion, the artwork settles into a still gradient. Audio updates and playback toggles do not restart continuous rendering; new artwork crossfades and settles again. `.ignore` keeps the usual animation. Low Power Mode itself does not change the backdrop policy.

### Frame Rate and Idle Power Management

```swift
import MelismaBackground

let lowPowerConfig = BackdropConfiguration(
    preferredFramesPerSecond: 30,
    pauseWhenIdle: true
)
```

When `pauseWhenIdle == true` and `isPlaying` becomes `false`:

1. Motion velocity decays smoothly (`τ = 0.45 s`) to `0` while mesh folds relax (`1.22x`) and blur widens (`1.55x`).
2. Audio energy decays rapidly (`τ = 0.28 s`) to `0`.
3. Once crossfades complete and motion/energy settle below `0.001`, the final static frame renders and `MTKView.isPaused = true` drops GPU work to `0 fps`.

### Audio Energy Reactivity

`BackdropAudioEnergy` accepts four normalized `0...1` bands (`init(bass:lowMid:midHigh:presence:)`) or a single scalar (`init(level:)`, distributed as `1.0 / 0.85 / 0.70 / 0.55`). Out-of-range and non-finite inputs clamp safely.

Always wire 60/120 Hz audio meters through `audioEnergyProvider` rather than mutating SwiftUI `@State`:

```swift
import CoreGraphics
import MelismaBackground
import SwiftUI

@MainActor
final class AudioMeterBridge {
    private var latestEnergy: BackdropAudioEnergy = .zero

    func update(bass: Float, lowMid: Float, midHigh: Float, presence: Float) {
        latestEnergy = BackdropAudioEnergy(
            bass: bass,
            lowMid: lowMid,
            midHigh: midHigh,
            presence: presence
        )
    }

    func currentEnergy() -> BackdropAudioEnergy {
        latestEnergy
    }
}

struct ReactiveBackdrop: View {
    let artwork: CGImage?
    let isPlaying: Bool
    let meter: AudioMeterBridge

    private var configuration: BackdropConfiguration {
        BackdropConfiguration(
            audioReactivity: 0.90,
            audioResponse: BackdropAudioResponse(
                threshold: 0.12,
                lowMidMix: 0.25,
                zoom: 0.20,
                decay: 0.35,
                colorResponse: 0.20
            )
        )
    }

    var body: some View {
        MelismaBackdropView(
            artwork: artwork,
            configuration: configuration,
            isPlaying: isPlaying,
            audioEnergyProvider: { meter.currentEnergy() }
        )
        .ignoresSafeArea()
    }
}
```

Internally, audio inputs pass through low-pass filtering, leaky peak-hold, asymmetric attack/release, and quintic smootherstep: `bass` and `lowMid` drive subtle layer zoom (`bass` also nudges contrast), `midHigh` modulates saturation via `colorResponse`, and `presence` participates in envelope retention and idle settling.

### Native AppKit and UIKit Integration

`FluidBackdropView` inherits `NSView` on macOS and `UIView` on iOS/iPadOS, managing an opaque `.rgba16Float` `MTKView` internally.

| Member (`@MainActor`) | Type / Signature | Description |
|---|---|---|
| `artwork` | `CGImage?` | Active artwork (first set is immediate; subsequent changes crossfade) |
| `configuration` | `BackdropConfiguration` | Grading, speed, frame rate, and idle pause settings (default `.standard`) |
| `isPlaying` | `Bool` | Controls animation playback (default `true`) |
| `audioEnergy` | `BackdropAudioEnergy` | Discrete 4-band audio energy input (default `.zero`) |
| `audioEnergyProvider` | `(@MainActor () -> BackdropAudioEnergy)?` | Main-thread pull closure sampled right before each rendered frame |
| `setArtwork(_:animated:)` | `(CGImage?, Bool)` / `(NSImage?, Bool)` / `(UIImage?, Bool)` | Sets artwork with optional crossfade |
| `renderSnapshot(size:)` | `(CGSize) -> CGImage?` | Synchronously renders an sRGB `CGImage` snapshot |
| `releaseRenderingResources()` | `Void` | Pauses rendering and frees GPU textures and renderer state |

### Custom Metal Pipeline Integration (`BackdropRenderPass`)

Encode the fluid backdrop directly into your own `MTLCommandBuffer` and target `MTLTexture`:

1. **Initial playback state**: Unlike `FluidBackdropView`, `BackdropRenderPass.isPlaying` defaults to `false`—set it to `true` to animate.
2. **Thread safety**: `configuration`, `artwork`, `isPlaying`, `audioEnergy`, and `frameStride` synchronize internally, allowing main-thread writes and render-thread `encode(into:commandBuffer:hostTime:)` calls.
3. **Frame stride caching (`frameStride`)**: Defaults to `2`, rendering the full fluid simulation into an internal `.rgba16Float` cache texture every second frame and replaying it via one fullscreen triangle pass on intermediate frames. Set to `1` to disable caching. Config, artwork, size, or variant changes and settled final frames always refresh the cache.
4. **Target texture**: Must belong to the same `MTLDevice`, have `sampleCount == 1`, and have non-zero dimensions. The final present pass converts cached sRGB into linear space, so pass a linear extended sRGB target (`.rgba16Float`) or an sRGB-converting target (`.bgra8Unorm_srgb`).

```swift
import CoreGraphics
import MelismaBackground
import Metal
import QuartzCore

final class CustomBackdropPipeline {
    private let pass: BackdropRenderPass

    init(device: MTLDevice) throws {
        pass = try BackdropRenderPass(device: device)
        pass.configuration = BackdropRenderPass.Configuration(
            frameStride: 2,
            backdrop: .standard
        )
        pass.isPlaying = true
    }

    func setArtwork(_ image: CGImage?) { pass.artwork = image }
    func setAudioEnergy(_ energy: BackdropAudioEnergy) { pass.audioEnergy = energy }

    @discardableResult
    func encodeFrame(into linearTarget: MTLTexture, commandBuffer: MTLCommandBuffer) -> Bool {
        pass.encode(into: linearTarget, commandBuffer: commandBuffer, hostTime: CACurrentMediaTime())
    }

    func purgeCache() { pass.releaseResources() }
}
```

## Public Configuration Reference

### `BackdropConfiguration` (`.standard`)

| Property | Type | Default | Clamped Range | Description |
|---|---|---|---|---|
| `saturation` | `Float` | `1.80` | `>= 0` | Rec.709 saturation multiplier in perceptual sRGB space |
| `dimAmount` | `Float` | `0.30` | `0...0.95` | Pre-saturation dimming factor to tame bright artwork |
| `shadowLift` | `Float` | `0.08` | `0...0.5` | Subtle mist lift applied to dark regions to prevent crushed blacks |
| `brightness` | `Float` | `1.0` | `0.1...2.0` | Final post-tonemapping brightness multiplier |
| `blurScale` | `Float` | `0.75` | `0.25...2.0` | Quarter-resolution Gaussian sigma multiplier (final sigma `4...130`) |
| `foldIntensity` | `Float` | `1.0` | `0...1` | `64x64` silk-fold warp amplitude (`0` = flat blurred color field) |
| `flowSpeed` | `Float` | `1.0` | `>= 0` | Rotation and ~22-second mesh-cycle speed multiplier (`0` freezes drift) |
| `audioReactivity` | `Float` | `0.85` | `>= 0` | Global multiplier for audio-driven zoom, contrast, and saturation (`0` disables) |
| `audioResponse` | `BackdropAudioResponse` | `BackdropAudioResponse()` | See below | Threshold, band blend, zoom depth, peak decay, and color response |
| `crossfadeDuration` | `Double` | `0.8` | `>= 0 s` | Ease-out cubic crossfade duration (`<= 0.001` cuts immediately) |
| `preferredFramesPerSecond` | `Int` | `60` | `1...120` | Target `MTKView` frame rate for `FluidBackdropView` |
| `pauseWhenIdle` | `Bool` | `true` | `true` / `false` | Stops render loop once paused and settled |
| `ditherStrength` | `Float` | `1.0` | `0...2.0` | 64×64 blue-noise dither strength for integer formats (`1.0` = `±0.5 LSB`; bypassed on float targets) |
| `reduceMotionBehavior` | `BackdropReduceMotionBehavior` | `.system` | `.system` / `.forceReduced` / `.ignore` | Freeze continuous movement and audio pulses under Reduce Motion while retaining artwork crossfades. |

### `BackdropAudioResponse`

| Property | Type | Default | Clamped Range | Description |
|---|---|---|---|---|
| `threshold` | `Float` | `0.10` | `0...0.8` | Noise floor subtracted from `bass` before peak-hold |
| `lowMidMix` | `Float` | `0` | `0...1` | Share of `lowMid` blended into zoom pulse alongside `bass` |
| `zoom` | `Float` | `0.17` | `0...0.4` | Maximum zoom increment at `audioReactivity == 1` |
| `decay` | `Float` | `0.40` | `0.15...1.5 s` | Leaky peak-hold decay constant for `bass` |
| `colorResponse` | `Float` | `0.15` | `0...1` | Saturation modulation gain driven by `midHigh` |

### `BackdropRenderPass.Configuration`

| Property | Type | Default | Clamped Range | Description |
|---|---|---|---|---|
| `frameStride` | `Int` | `2` | `>= 1` | Full fluid redraw cadence (`1` disables caching) |
| `backdrop` | `BackdropConfiguration` | `.standard` | Same as above | Visual grading and state settings |

## Lifecycle and Memory Bounds

- **Window detach**: `FluidBackdropView` pauses `MTKView` automatically when `window == nil` and resumes on reattach.
- **SwiftUI dismantle**: `MelismaBackdropView` calls `releaseRenderingResources()` automatically on unmount.
- **Explicit purge**: `FluidBackdropView.releaseRenderingResources()` releases textures and renderer (rebuilding lazily if reused); `BackdropRenderPass.releaseResources()` frees the `.rgba16Float` cache and quarter-res intermediate textures while retaining pipeline states and uploaded artwork.
- **Bounded VRAM**: Intermediate `.rgba16Float` textures cap their longest edge at `64...256 px`, and artwork uploads downsample to `256x256`.
- **Headless safety**: When `MTLCreateSystemDefaultDevice()` is `nil`, `FluidBackdropView` skips Metal setup without crashing and `renderSnapshot(size:)` returns `nil`.

## Troubleshooting

- **High CPU or frame drops with audio metering**: Pass `audioEnergyProvider` instead of driving `MelismaBackdropView(audioEnergy:)` from SwiftUI `@State`.
- **Letterboxed borders around safe areas**: Apply `.ignoresSafeArea()` to `MelismaBackdropView`.
- **GPU usage while covered or backgrounded**: Set `isPlaying = false` when offscreen (with `pauseWhenIdle = true`) and call `releaseRenderingResources()` for long-lived hidden views.
- **Very bright/white artwork hurts foreground legibility**: Raise `dimAmount` (`0.40...0.55`), lower `shadowLift` (`0.03...0.06`), and keep `brightness <= 1.0`.
- **Repeated crossfades on macOS or slate fallback on iOS**: Pre-convert `NSImage` / `CIImage`-backed `UIImage` into a cached `CGImage` before passing to `MelismaBackdropView(artwork:)`.
