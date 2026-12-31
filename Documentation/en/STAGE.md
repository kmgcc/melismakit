[English](STAGE.md) | [简体中文](../STAGE.md)

# MelismaStage Single-Canvas Stage Guide

`MelismaStage` combines `MelismaBackground`'s fluid artwork backdrop and `MelismaKit`'s lyrics surface into a single `CAMetalLayer` and a single `MTLCommandBuffer`. Designed for macOS 15+, iOS 18+, and iPadOS 18+ Now Playing screens, it eliminates competing Metal drawables, cuts backdrop GPU cost via configurable frame striding, and enables direct display-space blending against live backdrop pixels.

## When to Use MelismaStage vs. ZStack

`MelismaStageView` owns a single `.rgba16Float` (extended linear sRGB) `CAMetalLayer` and a `BackdropRenderPass`. Each frame encodes the backdrop first, then renders the lyrics pass directly onto the same texture with `loadAction = .load`. On Apple GPUs supporting framebuffer fetch (A14 / M1 or newer, excluding simulators), non-`.normal` blend modes (default `.plusLighter`) and long-syllable emphasis glow sample the live backdrop luminance directly inside the fragment shader.

Prefer `MelismaStage` whenever your background is `MelismaBackground`'s fluid cover effect and no intermediate UI layer needs to sit *between* backdrop and lyrics. Otherwise use a standard SwiftUI `ZStack`.

| Dimension | `MelismaStage` | SwiftUI `ZStack` (`MelismaBackdropView` + `LyricsPlayer`) |
| --- | --- | --- |
| Metal layers & drawables | One `CAMetalLayer`, one drawable acquisition, one `MTLCommandBuffer` per frame | Two `CAMetalLayer`s, separate drawables, system compositing |
| Backdrop frame stride | Built-in `backdropFrameStride` (default `2`: 60->30 fps / 120->60 fps) | Backdrop runs at its own `preferredFramesPerSecond` |
| Lyrics-to-backdrop blending | Direct in-canvas shader blend against live extended linear sRGB pixels; glow adapts to backdrop brightness | SwiftUI `.blendMode(...)` across separate layers; [may appear inactive on physical iOS devices](#plus-lighter-looks-unchanged-on-ios) |
| Custom non-fluid backdrop | Not applicable (fixed to `BackdropRenderPass`) | Supports gradients, solid fills, video, or custom Metal/Core Image backdrops |
| Intermediate layers between backdrop & lyrics | Not supported (controls sit above or outside the stage) | Supports inserting blur cards, dimmers, or decorations between layers |
| Independent hierarchy / clipping | Shared host view (constrain lyrics via `lyricsFrame`) | Separate hierarchies, windows, or transitions |

## Installation and Import

Link `MelismaStage` along with `MelismaKit` and `MelismaBackground` as needed in `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0"),
],
targets: [
    .target(
        name: "YourPlayer",
        dependencies: [
            .product(name: "MelismaStage", package: "melismakit"),
            .product(name: "MelismaKit", package: "melismakit"),
            .product(name: "MelismaBackground", package: "melismakit"),
        ]
    ),
]
```

`MelismaStage` does not publicly re-export `MelismaKit` or `MelismaBackground`. Import them explicitly when referencing `LyricsController`, `LyricsDocument`, `LyricsConfiguration`, `BackdropConfiguration`, or `BackdropAudioEnergy`:

```swift
import CoreGraphics
import MelismaBackground
import MelismaKit
import MelismaStage
import SwiftUI
```

## Declarative Entry Point

```swift
MelismaStage(
    document: LyricsDocument?,
    time: Double,
    isPlaying: Bool,
    mediaDuration: Double? = nil,
    artwork: CGImage? = nil,
    configuration: LyricsConfiguration = LyricsConfiguration(),
    stageConfiguration: MelismaStageConfiguration = MelismaStageConfiguration(),
    audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? = nil
)
```

```swift
import CoreGraphics
import MelismaKit
import MelismaStage
import SwiftUI

struct SimpleStageView: View {
    let document: LyricsDocument?
    let artwork: CGImage?
    let currentTime: Double
    let isPlaying: Bool
    let duration: Double?
    let onSeek: (Double) -> Void

    var body: some View {
        MelismaStage(
            document: document,
            time: currentTime,
            isPlaying: isPlaying,
            mediaDuration: duration,
            artwork: artwork
        )
        .onLineTap { event in
            onSeek(event.seekTime)
        }
        .ignoresSafeArea()
    }
}
```

Declarative behavior notes:

1. Reuses `LyricsPlayer`'s O(1) document storage identity check so periodic `time` updates do not deep-diff `LyricsDocument`.
2. Copies `isPlaying` into `stageConfiguration.isPlaying`, driving both lyric playback and backdrop motion together.
3. Pins lyric playback rate to `1.0` and does not expose `LyricsSeekMotion`. Switch to the controller initializer for variable speed, independent backdrop playback, or zero parent-view redraws.

`MelismaStage` supports the same SwiftUI modifiers as `LyricsPlayer`: `.onLineTap(_:)`, `.onLongPress(_:)`, `.onUserScroll(_:)`, `.onOutroStateChange(_:)`, `.onFrame(_:)`, `.onRowVisibilityChange(_:)`, `.contextMenuItems(copyTitle:_:)`, and `.rowVisibilityMenu(translationTitle:romanizationTitle:)`.

## Controller Entry Point

```swift
MelismaStage(
    controller: LyricsController,
    configuration: LyricsConfiguration = LyricsConfiguration(),
    stageConfiguration: MelismaStageConfiguration = MelismaStageConfiguration(),
    artwork: CGImage? = nil,
    audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? = nil
)
```

```swift
import CoreGraphics
import MelismaBackground
import MelismaKit
import MelismaStage
import SwiftUI

struct ControlledStageView: View {
    let controller: LyricsController
    let artwork: CGImage?
    let isBackdropPlaying: Bool
    let lyricsConfiguration: LyricsConfiguration
    let backdropConfiguration: BackdropConfiguration
    let sampleAudioEnergy: @MainActor () -> BackdropAudioEnergy
    let onTapLine: (Double) -> Void

    var body: some View {
        MelismaStage(
            controller: controller,
            configuration: lyricsConfiguration,
            stageConfiguration: MelismaStageConfiguration(
                backdrop: backdropConfiguration,
                backdropFrameStride: 2,
                isPlaying: isBackdropPlaying
            ),
            artwork: artwork,
            audioEnergyProvider: sampleAudioEnergy
        )
        .onLineTap { event in
            onTapLine(event.seekTime)
        }
        .ignoresSafeArea()
    }
}
```

Controller mode adds three production capabilities over declarative mode:

- **Zero parent invalidation**: `controller.synchronize(...)` writes directly to `LyricsView` without recalculating SwiftUI `body`.
- **Variable speed and seek choreography**: Supports any positive `rate` and `.immediate`, `.cascade`, or `.preview` seek transitions.
- **Independent backdrop state**: `stageConfiguration.isPlaying` is preserved as given rather than overwritten by lyric playback.

## Native AppKit and UIKit Integration

Embed `MelismaStageView` directly in AppKit (`NSView` with `isFlipped == true`, top-left origin) or UIKit (`UIView` with `layerClass == CAMetalLayer.self`):

| Member | Type | Description |
| --- | --- | --- |
| `lyricsView` | `LyricsView` (read-only) | Embedded lyrics surface; attach a `LyricsController` or call `install`/`synchronize`/`clear` directly |
| `stageConfiguration` | `MelismaStageConfiguration` | Backdrop settings, frame stride, playback state, and `lyricsFrame` |
| `artwork` | `CGImage?` | Active artwork; changes crossfade over `backdrop.crossfadeDuration` |
| `isPlaying` | `Bool` | Mirrors `stageConfiguration.isPlaying` and updates `BackdropRenderPass` |
| `audioEnergy` | `BackdropAudioEnergy` | Direct 4-band audio energy input (default `.zero`) |
| `audioEnergyProvider` | `(@MainActor () -> BackdropAudioEnergy)?` | Sampled on the main thread right before each frame via `lyricsView.willRenderFrame` |
| `reduceMotionOverride` | `Bool?` | Defaults to `nil` (system). Applies to both lyrics and backdrop; the backdrop policy can be overridden independently. |
| `releaseRenderingResources()` | `()` | Unbinds compositing target, stops display link, and frees all lyrics & backdrop GPU resources |

```swift
import CoreGraphics
import MelismaBackground
import MelismaKit
import MelismaStage
#if os(macOS)
import AppKit
typealias PlatformViewController = NSViewController
#else
import UIKit
typealias PlatformViewController = UIViewController
#endif

@MainActor
final class StageHostViewController: PlatformViewController {
    let stageView = MelismaStageView(frame: .zero)
    let controller = LyricsController()

    override func loadView() {
        view = stageView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        stageView.lyricsView.attach(controller: controller)
        stageView.lyricsView.onLineTap = { [weak self] event in
            self?.controller.synchronize(
                time: event.seekTime,
                playing: true,
                seek: true,
                motion: .cascade
            )
        }
        stageView.stageConfiguration = MelismaStageConfiguration(
            backdrop: .standard,
            backdropFrameStride: 2,
            isPlaying: true
        )
    }

    func tearDown() {
        stageView.lyricsView.detach(controller: controller)
        stageView.releaseRenderingResources()
    }
}
```

## Layout and Performance Configuration

`MelismaStageConfiguration` conforms to `Equatable` and `Sendable`:

| Property | Type | Default | Constraints & Purpose |
| --- | --- | --- | --- |
| `backdrop` | `BackdropConfiguration` | `.standard` | Backdrop saturation, dimming, shadow lift, blur scale, fold intensity, flow speed, audio reactivity, and crossfade |
| `backdropFrameStride` | `Int` | `2` | Redraws the fluid backdrop every `n` frames (clamped `>= 1`) |
| `isPlaying` | `Bool` | `true` | Drives backdrop motion vs. relaxed idle pause (overridden by `isPlaying` in declarative `MelismaStage`) |
| `lyricsFrame` | `CGRect?` | `nil` | Sub-rect for lyrics in the stage's top-left-origin point coordinates (`nil` fills the full stage) |

### Constraining Lyrics with `lyricsFrame`

With `lyricsFrame` set, the fluid backdrop still fills `stage.bounds`, while `lyricsView` is positioned at `lyricsFrame` with `compositeCanvasSize = stage.bounds.size`. Wrapping width, horizontal padding, vertical focus anchor, pointer/touch hit testing, GPU scissor clipping (`MTLScissorRect`), and top/bottom edge fades all automatically stay inside `lyricsFrame`.

`lyricsFrame` always uses **top-left-origin** stage coordinates in points on both iOS and macOS (`MelismaStageView` overrides `isFlipped = true` on macOS).

```swift
import CoreGraphics
import MelismaBackground
import MelismaKit
import MelismaStage
import SwiftUI

struct SafeAreaStageLayoutView: View {
    let controller: LyricsController
    let artwork: CGImage?
    let isPlaying: Bool

    private let headerHeight: CGFloat = 68
    private let footerHeight: CGFloat = 112

    var body: some View {
        GeometryReader { proxy in
            let safeTop = proxy.safeAreaInsets.top
            let safeBottom = proxy.safeAreaInsets.bottom
            let safeLeading = proxy.safeAreaInsets.leading
            let safeTrailing = proxy.safeAreaInsets.trailing
            let fullWidth = proxy.size.width + safeLeading + safeTrailing
            let fullHeight = proxy.size.height + safeTop + safeBottom

            let lyricsRect = CGRect(
                x: safeLeading,
                y: safeTop + headerHeight,
                width: max(0, fullWidth - safeLeading - safeTrailing),
                height: max(0, fullHeight - safeTop - safeBottom - headerHeight - footerHeight)
            )

            ZStack {
                MelismaStage(
                    controller: controller,
                    stageConfiguration: MelismaStageConfiguration(
                        backdropFrameStride: 2,
                        isPlaying: isPlaying,
                        lyricsFrame: lyricsRect
                    ),
                    artwork: artwork
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: headerHeight)
                        .overlay { Text("Track Title").foregroundStyle(.white) }

                    // Disable hit testing on the transparent placeholder so taps/scrolls reach the stage
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)

                    Color.clear
                        .frame(height: footerHeight)
                        .overlay { Text("Transport Bar").foregroundStyle(.white) }
                }
            }
        }
    }
}
```

### Frame Stride (`backdropFrameStride`)

`BackdropRenderPass` caches its fluid output into a private `.rgba16Float` texture—preserving full floating-point gradients without banding—and replays it via a single full-screen pass (converting sRGB to extended linear sRGB) on intermediate frames:

- `backdropFrameStride = 2` (default): 60 fps lyrics / 30 fps backdrop on 60 Hz displays; 120 fps lyrics / 60 fps backdrop on 120 Hz ProMotion displays.
- `backdropFrameStride = 1`: Redraws the full fluid simulation every frame with no cache reuse.

Final frames of artwork crossfades and settled idle states always force a fresh cache render. Once both lyrics and backdrop settle, `CADisplayLink` stops completely.

### Zero-Redraw Audio Metering (`audioEnergyProvider`)

Never write 60/120 Hz audio meter values into `@State` or `@Observable` properties. Supply `audioEnergyProvider` instead so `lyricsView.willRenderFrame` pulls the latest `BackdropAudioEnergy` right before encoding each frame:

```swift
@MainActor
final class AudioEnergyMeter {
    private var latest = BackdropAudioEnergy.zero

    func update(_ energy: BackdropAudioEnergy) {
        latest = energy
    }

    func current() -> BackdropAudioEnergy {
        latest
    }
}

MelismaStage(
    controller: controller,
    artwork: artwork,
    audioEnergyProvider: { meter.current() }
)
```

## Plus Lighter Looks Unchanged on iOS

**Symptom**: Lyrics over a dynamic backdrop have `surfaceBlendMode = .plusLighter` (or `.blendMode(.plusLighter)`), yet on a physical iPhone they look identical to `.normal`—flat translucent white instead of picking up backdrop color.

**Solution**: Use `MelismaStage` on iOS / iPadOS so both layers render in one canvas. When backdrop and lyrics live in separate Metal layers, blending relies on system compositing and may appear indistinguishable from `.normal` on physical hardware.

### Who Performs the Blend

| Integration Path | Blend Executor | iOS Recommendation |
| --- | --- | --- |
| `MelismaStage` / `MelismaStageView` | MelismaKit fragment shader reading live backdrop pixels in the same texture | Recommended |
| `ZStack` with backdrop + `LyricsPlayer` | SwiftUI `.blendMode(...)` across two system-composited layers | May have no effect; verify on physical hardware |
| Standalone `LyricsView` (`defersSurfaceBlendToHost = false`) | Draws into its own transparent canvas—**cannot read underlying views** | Cannot blend with views behind it |
| Standalone `LyricsView` (`defersSurfaceBlendToHost = true`) | Deferred to host compositing | Same as `ZStack` |

### Migrating to MelismaStage

For new screens, `surfaceBlendMode` already defaults to `.plusLighter`—do **not** add an outer `.blendMode(.plusLighter)` on `MelismaStage`:

```swift
MelismaStage(controller: controller, artwork: artwork)
    .ignoresSafeArea()
```

For existing two-layer screens where the backdrop fills the page and lyrics occupy a region, swap the background for a full-screen `MelismaStage` and feed a hit-test-disabled placeholder's frame into `lyricsFrame`:

```swift
import MelismaBackground
import MelismaKit
import MelismaStage
import SwiftUI

struct PlayerPage: View {
    let controller: LyricsController
    let artwork: CGImage?
    let isPlaying: Bool
    let showsLyrics: Bool

    @State private var lyricsFrame: CGRect?

    private var configuration: LyricsConfiguration {
        var value = LyricsConfiguration()
        value.appearance.compositing.surfaceBlendMode = .plusLighter
        // Hide only lyrics text when leaving the lyrics tab while keeping backdrop running
        if !showsLyrics { value.appearance.contentOpacity = 0 }
        // Let MelismaKit apply edge fades inside the shared canvas
        value.effects.topEdgeFadeFraction = 0.06
        value.effects.bottomEdgeFadeFraction = 0.12
        return value
    }

    var body: some View {
        ZStack {
            MelismaStage(
                controller: controller,
                configuration: configuration,
                stageConfiguration: MelismaStageConfiguration(
                    isPlaying: isPlaying,
                    lyricsFrame: lyricsFrame
                ),
                artwork: artwork
            )
            .ignoresSafeArea()
            .allowsHitTesting(showsLyrics)

            VStack(spacing: 0) {
                Color.clear.frame(height: 68) // Track header

                Color.clear // Lyrics placeholder; pass touches through to stage
                    .allowsHitTesting(false)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)
                    } action: { frame in
                        lyricsFrame = frame
                    }

                Color.clear.frame(height: 112) // Transport controls
            }
        }
    }
}
```

Migration checklist for view modifiers previously attached to `LyricsPlayer`:

| Previous Approach | After Migrating to `MelismaStage` |
| --- | --- |
| Outer `.blendMode(.plusLighter)` | Remove (handled in-canvas by stage) |
| Outer `.mask(...)` gradient | Use `topEdgeFadeFraction` and `bottomEdgeFadeFraction` |
| Outer `.opacity(...)` transition | Update `configuration.appearance.contentOpacity` |
| Outer `.offset(...)` | Update `lyricsFrame` |
| Outer `.scaleEffect(...)` / `.blur(...)` | Does not affect embedded lyrics; use an alternative transition |
| Dimmer or material between backdrop & lyrics | Adjust backdrop via `BackdropConfiguration` |
| Disabling `automaticDisplayUpdates` when hiding lyrics | Keep `automaticDisplayUpdates = true` (it drives the shared backdrop too) |
| Touch handling on lyrics overlay | Keep placeholder `.allowsHitTesting(false)` with no blocking overlays |

> **Do not resize `lyricsFrame` during scrolling.** On iOS, changing `lyricsFrame` width or height mid-scroll interrupts active drag or deceleration. Keep `lyricsFrame` fixed and overlay collapsible controls with a taller bottom edge fade.

For custom non-fluid backdrops (video, custom gradients, or custom Metal), either switch to `surfaceBlendMode = .normal` with palette/opacity tuning, or verify `.blendMode(.plusLighter)` on target hardware while keeping text legible if it falls back.

### Verifying Plus Lighter on a Physical Device

In display space, white text with opacity `α` over backdrop channel luminance `c` yields:

- `.normal`: `α + (1 - α) * c`
- `.plusLighter`: `min(1, α + c)`

Before clamping, the difference is `α * c` (for `α = 0.25`: `0` on black, `0.05` at `c = 0.2`, `0.125` at `c = 0.5`, `0.15` at `c = 0.8`). Test with bright, saturated artwork and observe **unhighlighted translucent text** while alternating modes every 2 seconds:

```swift
import MelismaKit
import MelismaStage
import SwiftUI

struct BlendModeCheck: View {
    let controller: LyricsController
    let artwork: CGImage?

    @State private var usesPlusLighter = true

    private var configuration: LyricsConfiguration {
        var value = LyricsConfiguration()
        // Pin light ink for both modes so palette changes are not mistaken for blend changes
        value.appearance.palette = .dark
        value.appearance.compositing.surfaceBlendMode = usesPlusLighter ? .plusLighter : .normal
        return value
    }

    var body: some View {
        MelismaStage(controller: controller, configuration: configuration, artwork: artwork)
            .ignoresSafeArea()
            .overlay(alignment: .topTrailing) {
                Text(usesPlusLighter ? "PLUS" : "NORMAL")
                    .padding()
                    .background(.black)
                    .foregroundStyle(.yellow)
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2))
                    usesPlusLighter.toggle()
                }
            }
    }
}
```

Simulators, in-app screenshots (`drawHierarchy`), `snapshotImage()`, and layer property checks cannot substitute for inspecting the physical screen—in MeloX's investigation on iPhone 16, two-layer SwiftUI `.blendMode(.plusLighter)` showed a measurable delta in in-app screenshots yet looked identical to `.normal` on screen, whereas moving to `MelismaStageView` made Plus Lighter visibly active on screen.

### Hardware Requirements and Checklist

In-canvas backdrop pixel reads require Apple GPU family 7 (A14, M1, or newer). Simulators and older devices fall back to approximate linear additive blending for `.plusLighter` and `.normal` for other modes.

If Plus Lighter still appears inactive, verify:

1. Physical device with A14 / M1 or newer.
2. Both backdrop and lyrics are rendered by the same `MelismaStage` / `MelismaStageView`.
3. `appearance.compositing.surfaceBlendMode == .plusLighter` and all `channelBlend` fields are `nil`.
4. `stageView.lyricsView.defersSurfaceBlendToHost == false` (default).
5. Light ink is active (`palette == nil` or `.dark`); for light backdrops use `.plusDarker` with `.light` ink.
6. Bright, saturated artwork is loaded and you are comparing unhighlighted text.

## Lifecycle and Platform Differences

- **Automatic light ink**: When `palette == nil` and `surfaceBlendMode == .plusLighter`, `LyricsView` on a shared stage automatically selects dark-theme light ink even inside a light macOS Aqua window. When switching to `.plusDarker` on bright backdrops, set `palette = .light` explicitly.
- **Instrumental tracks**: Calling `controller.clear(...)` or passing `document: nil` clears lyrics while keeping the shared stage connected so the fluid backdrop keeps animating and sampling `audioEnergyProvider` until paused and settled.
- **Accessibility and power**: `MelismaStage` forwards SwiftUI Reduce Motion to both passes. A static backdrop does not sample `audioEnergyProvider`, even while lyrics need frames. Set `stageConfiguration.backdrop.reduceMotionBehavior` to choose an independent policy. Low Power Mode affects lyric blur, glow and the shared display-link cap, not the backdrop policy itself.
- **Window detach and occlusion**: `MelismaStageView` releases `BackdropRenderPass` intermediate textures when `window == nil`; on macOS the embedded `LyricsView` also pauses on window occlusion, miniaturization, and `viewDidHide` after draining the GPU queue.
- **iOS backgrounding**: Observes `UIScene` background/foreground notifications, draining in-flight command buffers via `waitUntilIdle()` before pausing to avoid background GPU termination.
- **Teardown**: SwiftUI `MelismaStage` automatically detaches and calls `releaseRenderingResources()` on dismantle; native `MelismaStageView` hosts must call `stageView.releaseRenderingResources()` manually before disposal.

## Troubleshooting

| Symptom | Common Cause | Fix |
| --- | --- | --- |
| `.plusLighter` looks identical to `.normal` on iPhone | Separate Metal layers or very dark artwork | Switch to `MelismaStage`; see [Plus Lighter Looks Unchanged on iOS](#plus-lighter-looks-unchanged-on-ios) |
| Scrolling stops abruptly on iOS | `lyricsFrame` width or height changed mid-scroll | Keep `lyricsFrame` constant while scrolling; overlay controls with bottom fade |
| Black bars under status bar or home indicator | Missing `.ignoresSafeArea()` on `MelismaStage` | Apply `.ignoresSafeArea()` to `MelismaStage` and constrain lyrics via `lyricsFrame` |
| Lyrics invisible or tap targets shifted | `lyricsFrame` outside bounds, zero-sized, or bottom-left macOS coordinates | Keep `lyricsFrame` inside `stage.bounds` using top-left-origin points on both platforms |
| Lyrics ignore taps or scroll gestures | Transparent overlay (such as `Color.clear`) intercepting touches | Add `.allowsHitTesting(false)` to non-interactive overlays above the lyrics region |
| Fluid backdrop hidden by solid fill | Opaque `backgroundColor` on `lyricsView`, or non-nil `appearance.backdropColor` reused in a `ZStack` | Keep `appearance.backdropColor = nil` and transparent view backgrounds |
| GPU memory stays elevated after closing native view | Forgot to call `stageView.releaseRenderingResources()` | Detach controller and call `releaseRenderingResources()` during teardown |
| Changing `stageConfiguration.isPlaying` does not affect backdrop | Declarative `MelismaStage(document:time:isPlaying:...)` overwrites `stageConfiguration.isPlaying` | Use `MelismaStage(controller:stageConfiguration:...)` for independent backdrop control |
