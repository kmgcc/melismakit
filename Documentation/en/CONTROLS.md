[English](CONTROLS.md) | [简体中文](../CONTROLS.md)

# MelismaControls

`MelismaControls` provides pure-vector media transport controls for macOS 15+, iOS 18+, and iPadOS 18+: a morphing play/pause button, three-arrow relay skip buttons, and a three-button transport bar. All vector paths and spring choreography execute via Core Graphics and Core Animation `CAShapeLayer`—requiring neither Metal nor any other MelismaKit module.

## Installation and Import

```swift
// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "YourPlayerApp",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0"),
    ],
    targets: [
        .target(
            name: "YourPlayerApp",
            dependencies: [
                .product(name: "MelismaControls", package: "melismakit"),
            ]
        ),
    ]
)
```

```swift
import MelismaControls
```

Links only Apple system frameworks (Foundation, CoreGraphics, QuartzCore, AppKit/UIKit, CoreImage, SwiftUI) with zero Metal shaders.

## Minimal SwiftUI Examples

### Transport Bar (`TransportControls`)

`TransportControls` composes previous, play/pause, and next buttons horizontally at a fixed size of `(hitSize * 3 + spacing * 2) x hitSize`:

```swift
import MelismaControls
import SwiftUI

struct PlayerBarView: View {
    @State private var isPlaying = false
    @State private var trackIndex = 0
    private let trackCount = 5

    var body: some View {
        TransportControls(
            isPlaying: isPlaying,
            canSkipPrevious: trackIndex > 0,
            canSkipNext: trackIndex + 1 < trackCount,
            onPrevious: { trackIndex = max(0, trackIndex - 1) },
            onPlayPause: { isPlaying.toggle() },
            onNext: { trackIndex = min(trackCount - 1, trackIndex + 1) }
        )
    }
}
```

### Standalone `PlayPauseButton` and `SkipButton`

```swift
import MelismaControls
import SwiftUI

struct CustomTransportView: View {
    @State private var isPlaying = false

    var body: some View {
        HStack(spacing: 24) {
            SkipButton(direction: .previous) { /* previous */ }
            PlayPauseButton(isPlaying: isPlaying) { isPlaying.toggle() }
            SkipButton(direction: .next) { /* next */ }
        }
    }
}
```

## Native AppKit and UIKit Integration

`PlayPauseButtonView`, `SkipButtonView`, and `TransportControlsView` inherit `ControlPlatformView` (`NSView` on macOS, `UIView` on iOS/iPadOS), are `@MainActor`-isolated, and report `intrinsicContentSize` (`init?(coder:)` is unavailable).

```swift
#if os(macOS)
import AppKit
import MelismaControls

@MainActor
final class TransportBarController: NSViewController {
    private let transportView = TransportControlsView(isPlaying: false, configuration: .standard)

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 60))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        transportView.translatesAutoresizingMaskIntoConstraints = false
        transportView.onPrevious = { [weak self] in self?.handlePrevious() }
        transportView.onPlayPause = { [weak self] in self?.handlePlayPause() }
        transportView.onNext = { [weak self] in self?.handleNext() }
        view.addSubview(transportView)
        NSLayoutConstraint.activate([
            transportView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            transportView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    /// Animate external state changes (media keys, spacebar, Control Center).
    func syncPlaybackState(isPlaying: Bool) {
        transportView.setPlaying(isPlaying, animated: true)
    }

    private func handlePrevious() {}
    private func handlePlayPause() {
        transportView.setPlaying(!transportView.isPlaying, animated: false)
    }
    private func handleNext() {}
}
#endif
```

### `isPlaying` vs. `setPlaying(_:animated:)`

- Assigning `view.isPlaying = newValue` is equivalent to `setPlaying(newValue, animated: false)` (a changed host value swaps immediately; repeated snapshots do not restart the handoff).
- Call `setPlaying(newValue, animated: true)` for external events (media keys, headphone remotes, track end) to run the full morph handoff.
- Reading `view.isPlaying` returns the external truth rather than the optimistic in-flight visual state.

## Common Scenarios

### Sizing Presets and Custom Geometry

`ControlMetrics` decouples interactive hit area (`hitSize`) from symbol stage (`playSymbolSize`, `skipSymbolSize`); `masksToBounds` is `false` so skip arrows can extend past `hitSize` without clipping:

```swift
let standardConfig = ControlConfiguration.standard
let compactConfig = ControlConfiguration.compact
let largeConfig = ControlConfiguration(metrics: .large)
let scaledConfig = ControlConfiguration(metrics: ControlMetrics.regular.scaled(by: 1.25))
let customConfig = ControlConfiguration(
    metrics: ControlMetrics(hitSize: 40, playSymbolSize: 22, skipSymbolSize: 38, spacing: 14, hitSlop: 10)
)
```

### Colors, Dynamic Appearance, and Color Transitions

`ControlColor` supports system labels (`.primary`, `.secondary`, `.tertiary`), explicit `.srgb(...)`, `.displayP3(...)`, `.white(_:alpha:)`, `.dynamic(light:dark:)`, and bridges from `NSColor`, `UIColor`, and `SwiftUI.Color`. Inside a SwiftUI animation transaction (`withAnimation`), color changes animate `CAShapeLayer.fillColor` over `style.colorTransitionDuration` (default `0.35 s`); native AppKit/UIKit updates apply immediately.

### Blend Modes

`ControlStyle.blendMode` defaults to `.normal` (preserving compatibility across solid toolbars and native UIKit), while `ControlBlendMode` exposes all 18 SwiftUI blend modes (disabled state always reverts to `.normal`):

- **Dark dynamic backdrop**: Light `tintColor` + `.plusLighter`.
- **Bright dynamic backdrop**: Dark `tintColor` + `.plusDarker` (SwiftUI; native AppKit lacks a public `CIFilter` equivalent and falls back to `.normal`).
- **Solid opaque surface**: Keep `.normal` and tune `tintColor` alpha.

Note that controls render outside `MelismaStage`'s Metal canvas:
1. SwiftUI views apply all 18 modes via `.blendMode(_:)` (disabling `CALayer.compositingFilter` to avoid double-blending).
2. Native AppKit views map 16 non-normal modes (all except `.plusDarker`) to public `CIFilter` compositing filters.
3. Native UIKit views never touch `CALayer.compositingFilter`; wrap them in `UIVisualEffectView(effect: UIVibrancyEffect(...))` or use the SwiftUI wrappers. On physical iOS devices over Metal backdrops, verify `.plusLighter` visually on screen using translucent white tint (e.g., `.white(1, alpha: 0.5)`); if unchanged, fall back to `.normal`.

### Press Highlight, External Feedback, and Haptics

- `ControlStyle.showsPressHighlight` (default `false`): Displays a `10%`-alpha circular highlight (`diameter == hitSize`) during pointer/touch press, fading out with a critically damped spring (`duration * 1.65`, `bounce = 0`).
- `ControlStyle.showsExternalPressHighlight` (default `false`): Pulses that circular highlight during external media feedback independently of pointer presses.
- `ControlMotionConfiguration.animatesExternalStateChanges` (default `true`): Animates SwiftUI `PlayPauseButton` and `TransportControls` when external code toggles `isPlaying` (unless the transaction sets `disablesAnimations = true`).
- **External skip/play feedback**: Attach `.controlFeedback(_:)` with `ControlFeedbackEvent` (`.previous()`, `.playPause()`, `.next()`) in SwiftUI, or call `triggerPressFeedback(includesHighlight:)` / `triggerFeedback(_:includesHighlight:)` on native views. Skip feedback plays the spring bounce and three-arrow relay **without** invoking `onTrigger`/`onNext`/`onPrevious`. Omit feedback on automatic natural track advance so auto-advance stays calm.

```swift
struct RemoteAwareTransport: View {
    @State private var isPlaying = false
    @State private var feedback: ControlFeedbackEvent?

    var body: some View {
        TransportControls(
            isPlaying: isPlaying,
            onPrevious: {},
            onPlayPause: { isPlaying.toggle() },
            onNext: {}
        )
        .controlFeedback(feedback)
    }

    func handleRemoteNext() { feedback = .next() }
    func handleAutoAdvance() { /* Do not set feedback */ }
}
```

`ControlStyle.hapticFeedback` defaults to `.automatic` (`.light` on iOS with `prepare()` on touch-down; `.none` on macOS, where explicit `.light`/`.selection`/`.medium` invoke `NSHapticFeedbackManager`).

### Motion Tuning and Reduce Motion

Tune spring timing proportionally with `ControlMotionConfiguration.tuned(playPause:skipRelease:skipRelay:)`. `reduceMotionBehavior` defaults to `.system` (also honors SwiftUI `@Environment(\.accessibilityReduceMotion)`), alongside `.forceReduced` and `.ignore`. Under Reduce Motion:

1. Press scale settles to `0.85`, press opacity to `0.90`, and press/cancel springs lose bounce (`duration` clamped to `0.12...0.20 s`).
2. Play/pause switches via a `0.16 s` bounce-free crossfade.
3. Skip buttons skip the three-arrow path relay, keeping only a subtle container bounce.

### Disabled State and Accessibility

`TransportControls` combines `isEnabled`, `@Environment(\.isEnabled)`, and per-button `canSkipPrevious` / `canSkipNext`. Disabled rendering uses `style.disabledColor` or multiplies `tintColor` alpha by `style.disabledOpacity` (`0.35`), cancels in-flight presses, and reverts blend mode to `.normal`.

`ControlAccessibilityLabels.default` provides English defaults (`"Play"`, `"Pause"`, `"Previous Track"`, `"Next Track"`). Pass localized strings in `ControlConfiguration(accessibilityLabels:)` for non-English apps.

## Public API Reference

### Views and Feedback Types

| Type | Framework | Key Initializers & Members |
| --- | --- | --- |
| `ControlPlatformView` | AppKit / UIKit | `NSView` on macOS, `UIView` on iOS / iPadOS |
| `PlayPauseButton` | SwiftUI | `init(isPlaying:isEnabled:configuration:action:)` |
| `SkipButton` | SwiftUI | `init(direction:isEnabled:configuration:action:)` |
| `TransportControls` | SwiftUI | `init(isPlaying:isEnabled:canSkipPrevious:canSkipNext:configuration:onPrevious:onPlayPause:onNext:)` |
| `PlayPauseButtonView` | AppKit / UIKit | `isPlaying`, `isEnabled`, `configuration`, `onToggle`, `setPlaying(_:animated:)`, `triggerPressFeedback(includesHighlight:)` |
| `SkipButtonView` | AppKit / UIKit | `direction`, `isEnabled`, `configuration`, `onTrigger`, `triggerRelayAnimation()`, `triggerPressFeedback(includesHighlight:)` |
| `TransportControlsView` | AppKit / UIKit | `isPlaying`, `isEnabled`, `canSkipPrevious`, `canSkipNext`, `configuration`, `onPrevious`, `onPlayPause`, `onNext`, `setPlaying(_:animated:)`, `triggerFeedback(_:includesHighlight:)` |
| `ControlFeedbackEvent` | SwiftUI / Common | `.previous(id:)`, `.playPause(id:)`, `.next(id:)`, modifier `.controlFeedback(_:)` |

### `ControlMetrics` Built-In Presets (pt)

| Preset | `hitSize` | `playSymbolSize` | `skipSymbolSize` | `spacing` | `hitSlop` |
| --- | --- | --- | --- | --- | --- |
| `.regular` (macOS) | `36` | `20` | `35` | `12` | `8` |
| `.regular` (iOS / iPadOS) | `44` | `22` | `38` | `16` | `8` |
| `.compact` | `26` | `18` | `28` | `12` | `8` |
| `.large` | `48` | `26` | `46` | `20` | `8` |

### `ControlStyle` Defaults

| Member | Type | Default | Range |
| --- | --- | --- | --- |
| `tintColor` | `ControlColor` | `.primary` | — |
| `disabledColor` | `ControlColor?` | `nil` | — |
| `disabledOpacity` | `Double` | `0.35` | `[0, 1]` |
| `colorTransitionDuration` | `TimeInterval` | `0.35` | `>= 0` |
| `blendMode` | `ControlBlendMode` | `.normal` | 18 modes |
| `hapticFeedback` | `ControlHapticFeedback` | `.automatic` | `.automatic`, `.none`, `.light`, `.medium`, `.selection` |
| `showsPressHighlight` | `Bool` | `false` | — |
| `showsExternalPressHighlight` | `Bool` | `false` (mutable property) | — |

### `ControlMotionConfiguration` Defaults

| Member | Default | Clamped Range |
| --- | --- | --- |
| `press` / `cancel` | `(0.19, 0.12)` / `(0.40, 0.24)` | `duration: [0.05, 2.0]`, `bounce: [-0.5, 0.6]` |
| `skipPress` / `skipCancel` | `nil` (inherits `press` / `cancel`) | Same as above |
| `symbolExit` / `symbolEnter` | `(0.19, 0.12)` / `(0.45, 0.40)` | Same as above |
| `skipRelease` / `skipRelay` | `(0.60, 0.40)` / `(0.48, 0.45)` | Same as above |
| `playPausePressScale` / `skipPressScale` / `pressOpacity` | `0.56` / `0.84` / `0.88` | `[0.2, 1.0]` |
| `symbolHandoffDelay` / `actionCommitDelay` | `0.04 s` / `0.016 s` | `[0, 0.15 s]` / `[0, 0.05 s]` |
| `reduceMotionBehavior` | `.system` | `.system`, `.forceReduced`, `.ignore` |
| `animatesExternalStateChanges` | `true` (mutable property) | — |

## Render Server Execution and Reconciliation

- **Single-transaction handoff**: Exit and delayed enter animations commit in one `CATransaction` so the Core Animation Render Server keeps animating smoothly even if audio session startup briefly stalls the main thread.
- **120 Hz pre-sampled skip relay**: Three `CAShapeLayer`s (`standby`, `gliding`, `exiting`) animate via 120 Hz spring-sampled `path` and `opacity` keyframes which continue from the currently visible poses on repeated input. Each button owns its own relay.
- **Optimistic tap + reconciliation**: Local taps switch optimistically. A repeated writeback does not restart the handoff; a changed host value retargets both glyphs immediately, without a second handoff delay. The press envelope runs on a separate layer. If the host never confirms the new `isPlaying` state (for example, stream failure), the button crossfades back to external truth after settling. Set `actionCommitDelay = 0` when synchronous callback timing is required (such as unit tests).
- **Automatic cleanup**: Window detach, `isEnabled = false`, macOS key-window resignation, and SwiftUI dismantle automatically cancel active presses and pending callbacks.

## Platform Differences and Troubleshooting

- **Do not shrink via outer `.frame`**: Adjust `ControlMetrics` (such as `.compact`) instead; outer `.frame` smaller than `hitSize` clips or misaligns hit targets.
- **Native blend modes**: `.plusDarker` falls back to `.normal` on native AppKit; native UIKit requires `UIVisualEffectView` vibrancy or the SwiftUI wrappers.
- **Double-flipping in `onToggle`**: Route `onToggle` to a single player toggle command and let player state flow back unidirectionally into `isPlaying`.
- **Missing color transition**: Wrap `tintColor` mutations in `withAnimation` in SwiftUI with `colorTransitionDuration > 0`.
