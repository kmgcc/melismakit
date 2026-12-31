[English](LYRICS.md) | [简体中文](../LYRICS.md)

# Lyrics Guide

`MelismaKit` is a native lyric presentation module for macOS 15+, iOS 18+, and iPadOS 18+ (Swift 6.1+ toolchain) designed for SwiftUI, AppKit, and UIKit apps displaying word-timed or line-timed synchronized lyrics.

It handles TTML decoding, timing preprocessing, Core Text layout, Metal glyph-atlas rendering with depth-of-field blur and emphasis glow, spring scrolling, and tap/browse interaction. Inputs are value-type documents, configuration structs, and media timestamps—decoupled from music libraries, audio engines, and host persistence.

Importing `MelismaKit` publicly re-exports core types from `MelismaModel` and `MelismaTTML`, so you do not need to import them separately:

- Data model: `LyricsDocument`, `LyricGroup`, `LyricLine`, `LyricWord`, `LyricTextLayer`, `LyricRange`, `RubySyllable`, `LyricsTimingMode`, `LyricsDiagnostic`, `LyricsMetadataKey`.
- TTML decoding: `TTMLDecoder`, `TTMLDecoderOptions`, `TTMLTimingProfile`, `TTMLDecodingError`.

See the [Configuration Reference](CONFIGURATION.md) for all eight option groups and [Playback Integration](PLAYBACK_INTEGRATION.md) for a complete `AVPlayer` integration.

## Installation and Product Selection

Linking `MelismaKit` alone provides TTML decoding and the full lyrics UI. Link `MelismaFormats` as well if you need to parse, repair, clean, or merge LRC, YRC, QRC, Lyricify, or external translation/romanization side tracks.

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0")
],
targets: [
    .target(
        name: "MyPlayer",
        dependencies: [
            .product(name: "MelismaKit", package: "melismakit"),
            // Add only when parsing LRC / YRC / QRC / Lyricify formats
            .product(name: "MelismaFormats", package: "melismakit"),
        ]
    )
]
```

Decode raw bytes off the main thread into a `Sendable` `LyricsDocument`, then install on `@MainActor`:

```swift
import Foundation
import MelismaKit

func decodeTTML(_ data: Data) async throws -> LyricsDocument {
    let document = try await TTMLDecoder().decodeAsync(data)
    try Task.checkCancellation()
    return document
}
```

For non-TTML formats, use `LyricsPipeline` from `MelismaFormats`:

```swift
import Foundation
import MelismaFormats
import MelismaKit

func decodeAnyFormat(_ data: Data) async throws -> LyricsDocument {
    let result = try await LyricsPipeline(.playback).processAsync(data)
    try Task.checkCancellation()
    return result.document
}
```

## View-Independent Lyric Cue Sheet

`LyricsCueSheet` packages the exact timing preprocessing used by `LyricsView` into an immutable, `Sendable` value. It is built for custom renderers, floating desktop lyrics, timeline editors, and external displays that do not instantiate `LyricsView`. Construction is synchronous, callable from any thread or actor, and creates no views, display links, Metal devices, clocks, or background tasks.

### Construction and Updates

```swift
import Foundation
import MelismaKit

func prepareCueSheet(
    document: LyricsDocument,
    configuration: LyricsConfiguration,
    mediaDuration: Double?
) async -> LyricsCueSheet {
    await Task.detached {
        LyricsCueSheet(
            document: document,
            configuration: configuration,
            mediaDuration: mediaDuration
        )
    }.value
}
```

`configuration` shares the same `LyricsConfiguration` type as `LyricsView`, reading only `behavior.timing` and `behavior.outro`; typography, appearance, content, motion, interaction, and performance settings do not affect the sheet. Pass the same configuration to both the native view and custom surfaces to keep timing aligned. `mediaDuration` is the host media duration in seconds: a positive, finite value overrides `document.mediaDuration`; `nil`, zero, negative, `NaN`, or infinite values fall back to the document's duration (or unknown if both are unavailable).

A cue sheet is a snapshot that copies lyric data upon creation. Rebuild it only when the document, timing/outro configuration, or effective media duration changes—not per frame or per seek. It conforms to `Equatable`, `Hashable`, and `Sendable`.

### Display Timing vs. Source Timing

`groups` holds preprocessed groups in display order (in seconds) with `trackOffset`, lead-in, near-switch adjustments, short-gap bridging, background yielding, and malformed-time sanitization already applied. Custom renderers read `groups[index]` directly without re-applying offsets. Each `LyricGroup` provides `main`, optional `background`, and synchronized word/Ruby/translation/romanization timestamps; `main.range` is the group's active display span. `highlightAdvance` affects only continuous sweep sampling and does not alter these spans.

`sourceGroups` holds unmodified copies of the original groups aligned by index with `groups` (which may differ from `document.groups` file order). It preserves open ends (`end == nil`), `NaN`, infinities, negative values, and inverted spans without `trackOffset` or lead-in. Use `sheet.sourceGroups[index]` rather than indexing `document.groups` with a display index because preprocessing sorts by display start and source documents may contain duplicate `sourceID`s.

Display main and background ranges in `groups` are guaranteed finite, closed, and non-negative; missing ends fall back in order to the next line's display start, the effective media duration, or `start + 5.0 s`.

### Seek Targets

Call `sheet.seekTime(forGroup: index)` for tap or jump targets rather than reading `groups[index].main.range.start`. It computes the source main start plus `behavior.timing.seekOffset`, clamped to `>= 0`, excluding lead-in and `trackOffset`. Out-of-bounds indices or non-finite source starts return `nil`. `LyricsView.seekTime(forGroup:)` uses the identical calculation, and the native view suppresses tap/long-press/menu events when the source start is invalid.

### Interludes and Outro

`interludes` matches the interlude markers used by `LyricsView` on the preprocessed display timeline (`anchor == -1` denotes an intro interlude; otherwise it is the preceding display group's index). Ending outros are not placed in `interludes`.

`outroRange` is the source-time long-outro eligibility window `[reliableLyricEndTime, effectiveMediaDuration)`. It is non-nil only when `behavior.outro.autoHide` is enabled, the source lyric end is reliable (neither open, malformed, nor estimated), total duration is known, and the gap is at least `behavior.outro.minimumDuration`. Exit delay, fade duration, manual browse recovery, and `LyricsOutroState` remain managed by the live view state machine.

### Static Schedule vs. Live Playback State

`LyricsCueSheet` describes *when* lines and intervals occur, not *which* line is currently singing. It does not track playback time, `playing`, `highlighted`, `focus`, interlude breathing, springs, blur, entrance animations, or manual browsing. Read live state from `LyricsFrame.timeline` and `LyricsOutroState`, or implement your own live state machine from media time. Because lead-in or overlap repairs can cause a later group's display start to precede an earlier one, do not assume `groups` starts are strictly monotonic or rely solely on binary search by start time.

### Custom Renderer Example

```swift
import MelismaKit
import SwiftUI

struct CueSheetLyricsPanel: View {
    let sheet: LyricsCueSheet
    let time: Double
    let onSeek: (Double) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(sheet.groups.indices, id: \.self) { index in
                    let group = sheet.groups[index]
                    let isActive = group.main.range.contains(time)
                    Button {
                        if let target = sheet.seekTime(forGroup: index) {
                            onSeek(target)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.main.text)
                                .foregroundStyle(isActive ? Color.primary : Color.secondary)
                            if let background = group.background, !background.text.isEmpty {
                                Text(background.text)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
    }
}
```

`Examples/ConsumerSmoke/Sources/KitOnly/CueSheetCustomRenderer.swift` exercises this same pattern in a standalone Swift 6 package.

### Boundaries

- `LyricsCueSheet` lives in `MelismaKit`. Constructing it allocates no rendering resources, though importing `MelismaKit` still links the rendering product.
- Do not assume `sourceGroups` ranges are closed or finite; use `groups` for rendering.
- When media duration is unknown, open final lines use the same 5-second fallback as native preprocessing; rebuild the sheet once valid duration arrives.
- Layout, animation, and focus remain governed by `LyricsView` or your custom renderer.

## Declarative SwiftUI Integration

When a parent view already owns the current playback time and does not need non-1x rate extrapolation or explicit seek motion, use `LyricsPlayer(document:time:isPlaying:mediaDuration:configuration:)`:

```swift
import MelismaKit
import SwiftUI

struct SimpleLyricsPanel: View {
    let document: LyricsDocument?
    let currentTime: Double
    let isPlaying: Bool
    let mediaDuration: Double?
    let onSeek: (Double) -> Void

    var body: some View {
        LyricsPlayer(
            document: document,
            time: currentTime,
            isPlaying: isPlaying,
            mediaDuration: mediaDuration,
            configuration: LyricsConfiguration()
        )
        .onLineTap { event in
            onSeek(event.seekTime)
        }
        .frame(minHeight: 240)
    }
}
```

Internally, declarative updates use an O(1) document storage identity fast path so periodic `time` ticks do not deep-diff the document. Keep two limits in mind:

- Changing `time` still invalidates the parent SwiftUI `View` that owns it.
- Declarative mode always synchronizes with `rate: 1` and `seek: false`, without exposing playback rate or `LyricsSeekMotion`.

## Controller-Driven Integration

Production players should pair `LyricsController` with `LyricsPlayer(controller:configuration:)`. `LyricsController` intentionally does not conform to `ObservableObject` or `@Observable`: clock updates flow straight into the underlying `LyricsView` without triggering SwiftUI parent redraws.

Store `LyricsController` in a long-lived session coordinator or `@State`—never instantiate it inside `body`.

```swift
import MelismaKit
import SwiftUI

@MainActor
final class PlaybackLyricsDriver {
    let controller = LyricsController()

    func loadTrack(ttmlData: Data, duration: Double?, time: Double, isPlaying: Bool) async throws {
        let document = try await TTMLDecoder().decodeAsync(ttmlData)
        try Task.checkCancellation()
        controller.install(
            document: document,
            mediaDuration: duration,
            time: time,
            playing: isPlaying
        )
    }

    func updateDuration(_ duration: Double?) {
        // Update asynchronously when media duration resolves without reloading the document
        controller.setMediaDuration(duration)
    }

    func sampleClock(time: Double, isPlaying: Bool, rate: Double) {
        controller.synchronize(time: time, playing: isPlaying, rate: rate)
    }

    func seek(to targetTime: Double, isPlaying: Bool, rate: Double, motion: LyricsSeekMotion) {
        controller.synchronize(
            time: targetTime,
            playing: isPlaying,
            rate: rate,
            seek: true,
            motion: motion
        )
    }

    func clear(time: Double = 0, isPlaying: Bool = false) {
        controller.clear(time: time, playing: isPlaying)
    }
}

struct ControllerLyricsPanel: View {
    let driver: PlaybackLyricsDriver
    let onSeek: (Double) -> Void

    var body: some View {
        LyricsPlayer(controller: driver.controller)
            .onLineTap { event in
                onSeek(event.seekTime)
            }
    }
}
```

Key synchronization rules:

1. **Variable playback rate**: Pass a positive, finite `rate:` on every `synchronize` call (default `1`), including pause and seek calls. Pause with `playing: false`—never pass `rate: 0` (non-positive rates are ignored).
2. **Explicit seek transitions (`LyricsSeekMotion`)**: Passing `seek: true` recalculates the timeline immediately and cancels prior springs. Use `.immediate` for scrubber commits or programmatic jumps, `.cascade` for lyric line taps (bidirectional staggered wave), and `.preview` for live scrubber dragging (critically damped, temporarily clears blur).
3. **Late media duration**: Call `setMediaDuration(_:)` when audio duration resolves asynchronously; it updates open final lines and outro eligibility without resetting scroll state or glyph caches. Pass `nil` to revert to `document.mediaDuration`.
4. **Pre-mount buffering**: Calls to `install`, `setMediaDuration`, and `synchronize` before the native view mounts are buffered and replayed automatically upon attachment.

`LyricsController` public members (all `@MainActor`):

| Member | Signature / Type | Description |
|---|---|---|
| `document` | `LyricsDocument?` | Currently installed or buffered document (read-only) |
| `mediaDuration` | `Double?` | Active authoritative media duration in seconds (read-only) |
| `outroState` | `LyricsOutroState` | Latest outro phase and visibility state (read-only) |
| `isFollowing` | `Bool` | Whether auto-follow is currently active (read-only) |
| `load(ttml:mediaDuration:time:playing:hostTime:)` | `throws` | Synchronously decodes TTML `Data` and installs atomically |
| `install(document:mediaDuration:time:playing:hostTime:)` | `Void` | Installs a decoded `LyricsDocument` (`hostTime` defaults to `CACurrentMediaTime()`) |
| `clear(time:playing:hostTime:)` | `Void` | Clears the active document and resets the clock anchor |
| `setMediaDuration(_:)` | `Void` | Updates or clears authoritative media duration without reloading the document |
| `synchronize(time:playing:rate:seek:motion:hostTime:)` | `@discardableResult -> Double` | Synchronizes playback position and rate, returning the accepted media time |
| `followCurrentLyrics()` | `Void` | Ends manual browsing and immediately resumes auto-follow |
| `prepareWakeEntryAnimation()` | `Void` | Prepares a gentle entrance before returning a window to foreground |
| `pruneTransientCaches()` | `Void` | Trims transient glyph and blur caches (ideal on backgrounding or memory warnings) |

## Native AppKit and UIKit Integration

`LyricsView` is a `@MainActor` native view inheriting `MelismaPlatformView` (`NSView` on macOS, `UIView` on iOS/iPadOS) backed by a single transparent `CAMetalLayer`.

```swift
#if os(macOS)
import AppKit
import MelismaKit

@MainActor
final class MacLyricsViewController: NSViewController {
    let lyricsView = LyricsView(frame: .zero)
    private let controller: LyricsController

    init(controller: LyricsController) {
        self.controller = controller
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Use init(controller:)") }

    override func loadView() {
        view = lyricsView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        lyricsView.attach(controller: controller)
        lyricsView.onLineTap = { [weak self] event in
            self?.controller.synchronize(
                time: event.seekTime,
                playing: true,
                seek: true,
                motion: .cascade
            )
        }
    }

    func tearDown() {
        lyricsView.detach(controller: controller)
        lyricsView.releaseRenderingResources()
    }
}
#endif
```

```swift
#if os(iOS)
import MelismaKit
import UIKit

@MainActor
final class IOSLyricsViewController: UIViewController {
    let lyricsView = LyricsView(frame: .zero)

    override func viewDidLoad() {
        super.viewDidLoad()
        lyricsView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(lyricsView)
        NSLayoutConstraint.activate([
            lyricsView.topAnchor.constraint(equalTo: view.topAnchor),
            lyricsView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            lyricsView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            lyricsView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    func show(document: LyricsDocument, duration: Double?, time: Double, playing: Bool) {
        lyricsView.install(document: document, mediaDuration: duration, time: time, playing: playing)
    }

    func tearDown() {
        lyricsView.releaseRenderingResources()
    }
}
#endif
```

Resource-release methods on `LyricsView` are `@MainActor`-isolated; call `tearDown()` from the main thread before dismissing or removing the view rather than from `nonisolated deinit`.

Choose one driving mode per `LyricsView`—either **controller-attached** (`attach(controller:)` / `detach(controller:)`) or **direct view calls** (`load`, `install`, `clear`, `setMediaDuration`, `synchronize`). **Never mix both paths on the same `LyricsView`**, as bypassing an attached controller desynchronizes its buffered document and clock anchor.

Additional native properties and methods:

- `defersSurfaceBlendToHost`: Defaults to `false`. Only reads backdrop pixels when hosted inside `MelismaStage`; standalone `LyricsView` cannot sample views behind it (SwiftUI `LyricsPlayer` sets this to `true` and applies outer `.blendMode(...)`). Set to `true` in AppKit/UIKit if the host layer applies its own compositing filter.
- `visibleCanvasRect`: Defaults to `nil` (full `bounds`). Restricts drawable allocation when a view extends beyond a clip mask; see [Visible Canvas](#visible-canvas).
- `prefersCompactDrawable`: Defaults to `true` (8-bit dithered Display P3 drawable using half the memory); set `false` for 16-bit float output; see [Compact Drawable](#compact-drawable).
- `reduceMotionOverride`: Defaults to `nil` (follows system Reduce Motion). Override only if your host manages accessibility settings independently.
- `lowPowerModeOverride`: Defaults to `nil` (system Low Power Mode). Set a Boolean on the main actor for host-managed policies or deterministic tests.
- `groupIndex(at:)` and `seekTime(forGroup:)`: Hit-test a view point and resolve its source seek time.
- `scroll(by:hostTime:)`: Programmatically adjust manual browse offset within lyric bounds.
- `snapshotImage(scale:)`: Synchronously renders the current lyrics layer into a `CGImage` (including blur, glow, and explicit `appearance.backdropColor`; excludes `MelismaStage` artwork or host blend). Waits for pending glyph rasterization and GPU readback—do not call per frame; returns `nil` if Metal is unavailable.
- `willRenderFrame` and `render(at:)`: Hook invoked on the main thread right before scene assembly, and deterministic single-frame rendering for tests or offline capture.

## Common Scenarios

### Typography, Opaque Surfaces, and Contrast

Configure primary, secondary, and background fonts, sizes, and weights independently in `configuration.typography` (unset fields adapt to viewport width).

Over dark dynamic artwork or blurred materials, the default `isOpaqueSurface = false` pairs row opacity (`inactiveRowOpacity`) with additive `.plusLighter` compositing and light ink. On iOS, use `MelismaStage` so Plus Lighter executes in-canvas; see [Plus Lighter Looks Unchanged on iOS](STAGE.md#plus-lighter-looks-unchanged-on-ios).

Over bright dynamic artwork or light translucent surfaces, switch to `.plusDarker` with dark ink (`palette = .light`):

```swift
import MelismaKit

var config = LyricsConfiguration()
config.appearance.palette = .light
config.appearance.compositing.isOpaqueSurface = false
config.appearance.compositing.surfaceBlendMode = .plusDarker
```

Over solid opaque cards or standard light windows, enable `isOpaqueSurface = true` and `.normal` blending so row opacity stays `1` and foreground ink alphas distinguish active vs. inactive lines:

```swift
import MelismaKit

var config = LyricsConfiguration()
config.typography.fontFamily = "SF Pro Rounded"
config.typography.cjkFontFamily = "PingFang SC"
config.typography.fontSize = 36
config.typography.fontWeight = .css(600)

config.appearance.palette = .light
config.appearance.contentOpacity = 0.95
config.appearance.inactiveRowOpacity = 0.8
config.appearance.compositing.isOpaqueSurface = true
config.appearance.compositing.surfaceBlendMode = .normal
```

### Interlude Spacing After Wrapped Lines

Compact mode is enabled by default, capping the interlude slot to a single plain lyric row and pulling following lines up to eliminate excess whitespace. To preserve the full height of the preceding group while keeping following lines stationary ("Lift Previous Up"), set `compactsInterludeSlot = false`:

```swift
import MelismaKit

var config = LyricsConfiguration()
config.motion.focusesInterludeSlot = true
config.motion.compactsInterludeSlot = false
```

To leave the previous line in place and push following lines down, set `focusesInterludeSlot = false`. All three modes affect visual layout only, never timing. See [Interlude Layout](CONFIGURATION.md#interlude-layout) for the full matrix.

### Asymmetric Top and Bottom Edge Fades

By default, lyrics fade to transparent over the top `8%` (`topEdgeFadeFraction = 0.08`) and bottom `14%` (`bottomEdgeFadeFraction = 0.14`) of the viewport, each clamped to `0...0.5` and anchored to the viewport rather than scrolling content.

If your host applies an outer gradient `.mask`, set both to `0` to avoid double-fading:

```swift
var config = LyricsConfiguration()
config.effects.topEdgeFadeFraction = 0
config.effects.bottomEdgeFadeFraction = 0
```

### Interaction and State Callbacks

| SwiftUI Modifier | `LyricsView` Property | Event Details |
|---|---|---|
| `.onLineTap` | `onLineTap` | `LyricsLineTapEvent`: `groupIndex`, `sourceID`, `group`, `seekTime` (includes `seekOffset`). Read text from `event.group` instead of indexing raw `document.groups` |
| `.onLongPress` | `onLongPress` | `LyricsLongPressEvent`: same fields as tap, triggers at `0.45 s`. On iOS, setting this disables the built-in context menu to avoid gesture conflicts |
| `.onUserScroll` | `onUserScroll` | `LyricsScrollEvent`: `phase` (`.began` / `.changed` / `.ended`), `delta` (positive scrolls down toward upcoming lines), and `offset` |
| `.onOutroStateChange` | `onOutroStateChange` | `LyricsOutroState`: edge-triggered on transitions with `phase` (`LyricsPlaybackPhase`), `visibility` (`.visible` / `.fadingOut` / `.hidden` / `.revealedByUser`), and `outroRange` |
| `.onFrame` | `onFrame` | `LyricsFrame`: `timeline`, `outro`, `groups`, `interlude`, `following`, `contentOpacity`, plus telemetry (`renderMilliseconds`, `gpuMilliseconds`, `drawCalls`, `glyphCacheBytes`, `glyphCacheMisses`, `glyphAtlasBytes`, `glyphAtlasPages`, `layoutCount`). Called synchronously in the render path—keep work lightweight |

### Translations, Romanization, Ruby, and Context Menus

`configuration.content` toggles translations (`showsTranslation`), romanization (`showsRomanization`), and Ruby annotations (`showsRuby`), all defaulting to `true`. Translations match `preferredTranslationLanguage`, falling back to `Locale.preferredLanguages` and then the document's first layer; romanization defaults to the document's first layer when `preferredRomanizationLanguage == nil`.

When the document contains translations or romanizations and `LyricsView.showsRowVisibilityMenuItems` is `true` (default), the macOS right-click menu or iOS long-press menu includes toggle items automatically. Localize titles via `.rowVisibilityMenu`, customize the copy action and append host items via `.contextMenuItems`, and persist user toggles back to your configuration via `.onRowVisibilityChange`:

```swift
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
import MelismaKit
import SwiftUI

struct ContextMenuLyricsPanel: View {
    let controller: LyricsController
    @State private var configuration: LyricsConfiguration = {
        var config = LyricsConfiguration()
        config.content.showsTranslation = true
        config.content.showsRomanization = false
        config.content.showsRuby = true
        config.content.preferredTranslationLanguage = "en"
        return config
    }()

    var body: some View {
        LyricsPlayer(controller: controller, configuration: configuration)
            .rowVisibilityMenu(translationTitle: "Translation", romanizationTitle: "Romanization")
            .onRowVisibilityChange { visibility in
                configuration.content.showsTranslation = visibility.showsTranslation
                configuration.content.showsRomanization = visibility.showsRomanization
            }
            .contextMenuItems(copyTitle: "Copy Lyrics") { context in
                guard let text = context.group?.main.text else { return [] }
                #if os(macOS)
                let item = NSMenuItem(title: "Copy Plain Text", action: nil, keyEquivalent: "")
                item.representedObject = text
                return [item]
                #elseif os(iOS)
                return [UIAction(title: "Share Line", image: UIImage(systemName: "square.and.arrow.up")) { _ in
                    _ = text
                }]
                #endif
            }
    }
}
```

When invoked on empty space between rows, `LyricsMenuContext` sets `groupIndex`, `sourceID`, `group`, and `seekTime` to `nil`; the built-in Copy action hides automatically while row-visibility toggles and custom host items remain available.

### Multiple Simultaneous Lyrics Views

A single `LyricsController` drives only one `LyricsView` at a time: attaching it to a second view detaches and clears the first. For simultaneous surfaces (such as a main window plus a floating lyrics window or external display):

1. Decode the immutable `LyricsDocument` once and share it across views.
2. Allocate one `LyricsController` per simultaneously visible surface.
3. Broadcast `install` and `synchronize` calls to all active controllers.

```swift
import MelismaKit

@MainActor
final class MultiSurfaceCoordinator {
    let mainController = LyricsController()
    let floatingController = LyricsController()

    func install(_ document: LyricsDocument, duration: Double?, time: Double, playing: Bool) {
        mainController.install(document: document, mediaDuration: duration, time: time, playing: playing)
        floatingController.install(document: document, mediaDuration: duration, time: time, playing: playing)
    }

    func synchronize(time: Double, playing: Bool, rate: Double, seek: Bool = false) {
        mainController.synchronize(time: time, playing: playing, rate: rate, seek: seek)
        floatingController.synchronize(time: time, playing: playing, rate: rate, seek: seek)
    }
}
```

## Clock Synchronization, Lifecycle, and Resource Management

### Clock and Extrapolation

`time` and `mediaDuration` are in seconds; `hostTime` defaults to `CACurrentMediaTime()`. Polling at 4–30 Hz during playback (plus edge calls on play, pause, seek, and rate change) is sufficient. Small backward jitter up to `LyricsClock.backwardsJitterTolerance` (`0.35 s`) is absorbed during playback so sweep progress stays monotonic; passing `seek: true` or jumping past the tolerance snaps immediately.

### Display Link and Visibility

`LyricsView` observes window occlusion/miniaturization (macOS) and scene backgrounding (iOS), stopping `CADisplayLink` and pausing the render queue automatically. It also stops once paused animations settle.

If a view stays in the hierarchy while covered by another tab, sheet, or collapsed mini-player, set `automaticDisplayUpdates = false` to eliminate idle work, then restore `true` (and optionally call `prepareWakeEntryAnimation()`) when revealed.

On ProMotion 120 Hz iPhones, include the following key in your app's `Info.plist` so iOS does not cap `CADisplayLink` at 60 Hz:

```xml
<key>CADisableMinimumFrameDurationOnPhone</key>
<true/>
```

<a id="visible-canvas"></a>
### Visible Canvas

Hosts sometimes oversize `LyricsView` behind a clip mask so showing or hiding transport bars does not trigger text reflow. By default, clipped pixels still consume drawable memory. Setting `visibleCanvasRect` shrinks only the Metal canvas and drawable to the visible portion:

```swift
// lyricsView is 420 pt taller than its clip mask, top-aligned.
lyricsView.visibleCanvasRect = CGRect(x: 0, y: 0, width: lyricsView.bounds.width, height: visibleHeight)
```

- Type `CGRect?` in points within `LyricsView`'s own top-left-origin coordinate space on both macOS and iOS/iPadOS. Defaults to `nil` (full `bounds`). `@MainActor` only.
- Layout, scrolling, culling, overscan, edge fades, enter/exit transitions, hit testing, and `snapshotImage(scale:)` always use full `bounds`.
- Clamped to `bounds` (an empty intersection keeps a minimal canvas). It is not a visual clip mask: canvas size rounds to pixels, origins align to 32-pixel boundaries, and step padding stays active during animations—keep your host clip mask.
- Rects starting at `(0, 0)` are bit-exact with uncropped rendering; other origins may shift subpixel glyph edges by less than two 8-bit steps.
- Inactive while `MelismaStage` owns the shared canvas.

When animating a control bar, update `visibleCanvasRect` once at each end of the animation:

```swift
func setControlBar(hidden: Bool) {
    if hidden { lyricsView.visibleCanvasRect = expandedRect }      // Expand before revealing
    NSAnimationContext.runAnimationGroup { _ in
        animateMask(hidden: hidden)
    } completionHandler: {
        if !hidden { lyricsView.visibleCanvasRect = collapsedRect } // Shrink after fully covered
    }
}
```

If continuous per-frame updates are unavoidable, growth allocates in 256-pixel steps and shrinking waits `0.5 s` after motion stops to avoid per-frame drawable churn.

<a id="compact-drawable"></a>
### Compact Drawable

`prefersCompactDrawable` defaults to `true`, allocating a 4-byte-per-pixel `.bgra8Unorm` (Display P3) drawable instead of 8-byte `.rgba16Float`, halving drawable memory and combining with `visibleCanvasRect`:

```swift
lyricsView.prefersCompactDrawable = false // Opt into 16-bit float output
```

- `@MainActor` `Bool`, default `true`. Set before displaying the view where possible since toggling reallocates drawables.
- Only the final drawable is 8-bit; internal blending, row blur, and glow remain 16-bit float in GPU tile memory.
- Applies screen-locked dithering on write to prevent banding in subtle wide glows while preserving exact zero alpha on transparent pixels.
- Differs from 16-bit output by at most one 8-bit step (roughly two after display compositing); higher-than-8-bit displays see slightly smoother gradients when disabled.
- Adds one in-tile conversion pass; profile on target hardware when GPU budget is tight.
- Requires framebuffer fetch; unsupported environments (such as the iOS Simulator) automatically remain 16-bit. Does not affect `snapshotImage(scale:)` or `MelismaStage`.

### Memory and GPU Resource Reclamation

- `pruneTransientCaches()` (available on both `LyricsView` and `LyricsController`): trims the CPU glyph cache to half its budget, clears text measurement caches, and evicts offscreen row glyphs. Call on backgrounding, long pauses, or memory warnings.
- `releaseRenderingResources()` (on `LyricsView`, `@MainActor`): stops `CADisplayLink`, cancels iOS scroll deceleration, waits for the render queue to drain, and releases the blur texture pool, glow pyramid, glyph atlas, layout caches, and all layer drawables. SwiftUI `LyricsPlayer` invokes this automatically on dismantle; AppKit/UIKit hosts should call it before teardown or prolonged offscreen storage. Hide the view or disable `automaticDisplayUpdates` first—the surface clears to transparent and automatically rebuilds when shown again. Does not affect the shared layer owned by `MelismaStage`.

### Reduce Motion

SwiftUI `LyricsPlayer` forwards `@Environment(\.accessibilityReduceMotion)` into `LyricsView.reduceMotionOverride`; standalone `LyricsView` observes system Reduce Motion automatically when `reduceMotionOverride == nil`. When active:

- Disables position springs, inactive row scaling, entrance animations, and long-syllable emphasis lift/scale.
- Sets blur transition duration to `0` (instant) and disables interlude dot breathing scale.
- Replaces long-outro upward drift with an in-place cross-fade capped at `min(0.25, behavior.outro.fadeDuration)`.

Natural row changes, returning to playback and `.cascade` seeks hold the outgoing layout, fade it out, and fade in the new layout. `motion.reduceMotionFadeDuration` sets total duration (default 0.30 s, range 0–1.5 s). A new change during fade-in continues from the visible opacity. Manual scrolling, `.preview` and `.immediate` seeks respond immediately.

### Low Power Mode

`LyricsView` observes system power changes. By default it disables non-focused row blur and long-note glow and caps display updates at 60 Hz. The lower of the authored and low-power frame caps wins. These changes do not mutate the supplied configuration and lift when Low Power Mode ends. Adjust `performance.lowPowerMode` or set it to `.disabled`.

## Platform Interaction Differences

| Aspect | macOS (AppKit) | iOS / iPadOS (UIKit) |
|---|---|---|
| Base view & menu items | `NSView`, `NSMenuItem` | `UIView`, `UIMenuElement` |
| Scrolling | Overrides `scrollWheel(with:)` for trackpad phases and discrete wheel ticks | Embeds a transparent `UIScrollView` for native drag damping, deceleration, and edge bounce while keeping `CAMetalLayer` stationary; `browseResumeDelay` starts only after deceleration and bounce settle |
| Pointer hover & blur clearing | `NSTrackingArea` clears blur on hover and restores after `pointerExitDelay`; call `setPointerInteractionSuppressed(true)` when overlays cover the view | Clears blur while dragging; iPadOS trackpad/mouse hover clears blur via `UIHoverGestureRecognizer` |
| Context menu & long press | Right-click triggers `menu(for:)`; left-click long press triggers `onLongPress` without conflict | Default long press opens `UIContextMenuInteraction`; setting `onLongPress` disables the built-in menu and triggers medium haptic feedback |
| Tap press highlight | Off by default when `showsTapHighlight == nil`; optionally enable `showsHoverBackground` for hover pills | Rounded press highlight enabled by default when `showsTapHighlight == nil` |

## Troubleshooting

**Lyrics clear or replay entrance animations on every SwiftUI refresh**
Usually caused by constructing `LyricsController()` inside `body`. Store `LyricsController` in `@State` or a long-lived coordinator.

**Long instrumental outro never triggers auto-hide**
Auto-hide requires a reliable author-supplied lyric end (`document.reliableLyricEndTime != nil`), a positive `mediaDuration`, and a gap of at least `behavior.outro.minimumDuration` (default `8.0 s`). Call `setMediaDuration(_:)` once duration resolves.

**Toggling translation/romanization from the context menu resets on the next view update**
The menu mutates `LyricsView.configuration.content` directly, which gets overwritten if your host state still holds the old `LyricsConfiguration`. Observe `.onRowVisibilityChange` and write the new flags back to host state.

**Mixing controller attachment with direct `LyricsView.synchronize` calls**
Choose one driving path per view. Once `attach(controller:)` is called, route every `install`, `clear`, and `synchronize` call through that `LyricsController`.

**Blank surface and `snapshotImage` returns `nil` on headless VMs**
`LyricsView` renders exclusively with Metal and has no CPU fallback. When `MTLCreateSystemDefaultDevice()` is `nil`, the timeline, `render(at:)`, hit testing, and `onFrame` continue safely without crashing, but no pixels are produced and `snapshotImage(scale:)` returns `nil`.

**Top or bottom fade looks too tall or dark**
Your host has an outer `.mask` gradient stacked on top of the built-in `topEdgeFadeFraction = 0.08` and `bottomEdgeFadeFraction = 0.14`. Set both to `0` or remove the outer mask.

**Lyrics keep advancing after pausing playback**
Stopping periodic timer ticks does not pause `LyricsClock`, which keeps extrapolating from the last `playing: true` anchor. Send an explicit `synchronize(time: currentTime, playing: false, rate: currentRate)` when pausing.
