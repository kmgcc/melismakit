// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import MelismaModel
import QuartzCore
import SwiftUI

/// Declarative SwiftUI lyrics surface backed directly by `LyricsView`.
///
/// Supports two entry modes:
/// - **Simple declarative**: `LyricsPlayer(document:time:isPlaying:mediaDuration:configuration:)`
///   for quick integration with O(1) document identity fast-path.
/// - **Zero-parent-redraw controller**: `LyricsPlayer(controller:configuration:)`
///   where playback ticks flow directly through `LyricsController.synchronize(...)`.
@MainActor
public struct LyricsPlayer: View {
    enum Source {
        case declarative(document: LyricsDocument?, time: Double, isPlaying: Bool, mediaDuration: Double?)
        case controller(LyricsController)
    }

    private let source: Source
    private let configuration: LyricsConfiguration
    private var lineTapAction: ((LyricsLineTapEvent) -> Void)?
    private var longPressAction: ((LyricsLongPressEvent) -> Void)?
    private var userScrollAction: ((LyricsScrollEvent) -> Void)?
    private var outroStateAction: ((LyricsOutroState) -> Void)?
    private var frameAction: ((LyricsFrame) -> Void)?
    private var rowVisibilityAction: ((LyricsRowVisibility) -> Void)?
    private var copyMenuTitle: String?
    private var translationMenuTitle: String?
    private var romanizationMenuTitle: String?
    private var menuProvider: ((LyricsMenuContext) -> [MelismaPlatformMenuItem])?

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    /// Entry A (declarative): ideal for concise integration; uses an O(1) storage
    /// identity fast-path so periodic time ticks never diff the full `LyricsDocument`.
    public init(
        document: LyricsDocument?,
        time: Double,
        isPlaying: Bool,
        mediaDuration: Double? = nil,
        configuration: LyricsConfiguration = LyricsConfiguration()
    ) {
        self.source = .declarative(document: document, time: time, isPlaying: isPlaying, mediaDuration: mediaDuration)
        self.configuration = configuration
    }

    /// Entry B (controller-driven): zero SwiftUI parent view invalidation during playback.
    public init(
        controller: LyricsController,
        configuration: LyricsConfiguration = LyricsConfiguration()
    ) {
        self.source = .controller(controller)
        self.configuration = configuration
    }

    public func onLineTap(_ action: @escaping (LyricsLineTapEvent) -> Void) -> Self {
        var copy = self
        copy.lineTapAction = action
        return copy
    }

    public func onLongPress(_ action: @escaping (LyricsLongPressEvent) -> Void) -> Self {
        var copy = self
        copy.longPressAction = action
        return copy
    }

    public func onUserScroll(_ action: @escaping (LyricsScrollEvent) -> Void) -> Self {
        var copy = self
        copy.userScrollAction = action
        return copy
    }

    public func onOutroStateChange(_ action: @escaping (LyricsOutroState) -> Void) -> Self {
        var copy = self
        copy.outroStateAction = action
        return copy
    }

    /// Receives the per-frame presentation snapshot (render cost, cache telemetry, row frames).
    public func onFrame(_ action: @escaping (LyricsFrame) -> Void) -> Self {
        var copy = self
        copy.frameAction = action
        return copy
    }

    /// Reports a built-in context-menu toggle of the translation / romanization rows.
    /// Mirror it into the host's `configuration.content` to keep both sides in sync.
    public func onRowVisibilityChange(_ action: @escaping (LyricsRowVisibility) -> Void) -> Self {
        var copy = self
        copy.rowVisibilityAction = action
        return copy
    }

    public func contextMenuItems(
        copyTitle: String? = nil,
        _ provider: @escaping (LyricsMenuContext) -> [MelismaPlatformMenuItem]
    ) -> Self {
        var copy = self
        copy.copyMenuTitle = copyTitle
        copy.menuProvider = provider
        return copy
    }

    /// Titles of the built-in translation / romanization row toggles in the row context menu.
    public func rowVisibilityMenu(translationTitle: String, romanizationTitle: String) -> Self {
        var copy = self
        copy.translationMenuTitle = translationTitle
        copy.romanizationMenuTitle = romanizationTitle
        return copy
    }

    private var surfaceBlendMode: BlendMode {
        guard !configuration.appearance.compositing.channelBlend.isExplicit else {
            return .normal
        }
        switch configuration.appearance.compositing.surfaceBlendMode {
        case .normal: return .normal
        case .plusLighter: return .plusLighter
        case .plusDarker: return .plusDarker
        case .screen: return .screen
        case .overlay: return .overlay
        case .lighten: return .lighten
        case .darken: return .darken
        case .multiply: return .multiply
        case .colorDodge: return .colorDodge
        case .saturation: return .saturation
        }
    }

    public var body: some View {
        LyricsPlayerRepresentable(
            source: source,
            configuration: configuration,
            reduceMotion: accessibilityReduceMotion,
            lineTapAction: lineTapAction,
            longPressAction: longPressAction,
            userScrollAction: userScrollAction,
            outroStateAction: outroStateAction,
            frameAction: frameAction,
            rowVisibilityAction: rowVisibilityAction,
            copyMenuTitle: copyMenuTitle,
            translationMenuTitle: translationMenuTitle,
            romanizationMenuTitle: romanizationMenuTitle,
            menuProvider: menuProvider
        )
        .blendMode(surfaceBlendMode)
    }
}

// MARK: - O(1) Document Identity Fast-Path

struct LyricsDocumentFastKey: Equatable {
    let bufferAddress: UInt
    let groupCount: Int
    let title: String?
    let mediaDuration: Double?

    init(_ document: LyricsDocument) {
        let addr: UInt = document.groups.withUnsafeBufferPointer { ptr in
            ptr.baseAddress.map { UInt(bitPattern: $0) } ?? 0
        }
        self.bufferAddress = addr
        self.groupCount = document.groups.count
        self.title = document.title
        self.mediaDuration = document.mediaDuration
    }
}

// MARK: - Platform Representable Bridge

@MainActor
private final class LyricsPlayerCoordinator {
    var attachedController: LyricsController?
    var lastConfiguration: LyricsConfiguration?
    var lastFastKey: LyricsDocumentFastKey?
    var lastDocument: LyricsDocument?
    var hasAppliedDocument = false
    var lastMediaDuration: Double?
    var lastTime: Double?
    var lastPlaying: Bool?

    func apply(
        to view: LyricsView,
        source: LyricsPlayer.Source,
        configuration: LyricsConfiguration,
        reduceMotion: Bool,
        lineTapAction: ((LyricsLineTapEvent) -> Void)?,
        longPressAction: ((LyricsLongPressEvent) -> Void)?,
        userScrollAction: ((LyricsScrollEvent) -> Void)?,
        outroStateAction: ((LyricsOutroState) -> Void)?,
        frameAction: ((LyricsFrame) -> Void)?,
        rowVisibilityAction: ((LyricsRowVisibility) -> Void)?,
        copyMenuTitle: String?,
        translationMenuTitle: String?,
        romanizationMenuTitle: String?,
        menuProvider: ((LyricsMenuContext) -> [MelismaPlatformMenuItem])?
    ) {
        view.defersSurfaceBlendToHost = true
        view.onLineTap = lineTapAction
        view.onLongPress = longPressAction
        view.onUserScroll = userScrollAction
        view.onOutroStateChange = outroStateAction
        view.onFrame = frameAction
        view.onRowVisibilityChange = rowVisibilityAction
        if let copyMenuTitle {
            view.copyLyricsMenuTitle = copyMenuTitle
        }
        if let translationMenuTitle {
            view.translationMenuTitle = translationMenuTitle
        }
        if let romanizationMenuTitle {
            view.romanizationMenuTitle = romanizationMenuTitle
        }
        view.contextMenuProvider = menuProvider
        view.reduceMotionOverride = reduceMotion ? true : nil

        if lastConfiguration != configuration {
            view.configuration = configuration
            lastConfiguration = configuration
        }

        switch source {
        case .controller(let controller):
            if attachedController !== controller {
                attachedController?.detach(view)
                attachedController = controller
                controller.attach(view)
            }
        case .declarative(let document, let time, let isPlaying, let mediaDuration):
            if let old = attachedController {
                old.detach(view)
                attachedController = nil
            }
            let docChanged: Bool
            if let document {
                let key = LyricsDocumentFastKey(document)
                if hasAppliedDocument, let lastFastKey, key == lastFastKey {
                    docChanged = false
                } else if hasAppliedDocument, lastDocument == document {
                    self.lastFastKey = key
                    docChanged = false
                } else {
                    self.lastFastKey = key
                    self.lastDocument = document
                    docChanged = true
                }
            } else {
                docChanged = !hasAppliedDocument || lastDocument != nil
                self.lastFastKey = nil
                self.lastDocument = nil
            }

            if docChanged {
                hasAppliedDocument = true
                lastMediaDuration = mediaDuration
                lastTime = time
                lastPlaying = isPlaying
                if let document {
                    view.install(document: document, mediaDuration: mediaDuration, time: time, playing: isPlaying)
                } else {
                    view.clear(time: time, playing: isPlaying)
                }
            } else {
                if lastMediaDuration != mediaDuration {
                    lastMediaDuration = mediaDuration
                    view.setMediaDuration(mediaDuration)
                }
                if lastTime != time || lastPlaying != isPlaying {
                    lastTime = time
                    lastPlaying = isPlaying
                    view.synchronize(time: time, playing: isPlaying)
                }
            }
        }
    }

    func dismantle(_ view: LyricsView) {
        attachedController?.detach(view)
        attachedController = nil
        view.releaseRenderingResources()
    }
}

#if os(macOS)
private struct LyricsPlayerRepresentable: NSViewRepresentable {
    let source: LyricsPlayer.Source
    let configuration: LyricsConfiguration
    let reduceMotion: Bool
    let lineTapAction: ((LyricsLineTapEvent) -> Void)?
    let longPressAction: ((LyricsLongPressEvent) -> Void)?
    let userScrollAction: ((LyricsScrollEvent) -> Void)?
    let outroStateAction: ((LyricsOutroState) -> Void)?
    let frameAction: ((LyricsFrame) -> Void)?
    let rowVisibilityAction: ((LyricsRowVisibility) -> Void)?
    let copyMenuTitle: String?
    let translationMenuTitle: String?
    let romanizationMenuTitle: String?
    let menuProvider: ((LyricsMenuContext) -> [MelismaPlatformMenuItem])?

    func makeCoordinator() -> LyricsPlayerCoordinator { LyricsPlayerCoordinator() }

    func makeNSView(context: Context) -> LyricsView {
        let view = LyricsView(frame: .zero)
        context.coordinator.apply(
            to: view,
            source: source,
            configuration: configuration,
            reduceMotion: reduceMotion,
            lineTapAction: lineTapAction,
            longPressAction: longPressAction,
            userScrollAction: userScrollAction,
            outroStateAction: outroStateAction,
            frameAction: frameAction,
            rowVisibilityAction: rowVisibilityAction,
            copyMenuTitle: copyMenuTitle,
            translationMenuTitle: translationMenuTitle,
            romanizationMenuTitle: romanizationMenuTitle,
            menuProvider: menuProvider
        )
        return view
    }

    func updateNSView(_ nsView: LyricsView, context: Context) {
        context.coordinator.apply(
            to: nsView,
            source: source,
            configuration: configuration,
            reduceMotion: reduceMotion,
            lineTapAction: lineTapAction,
            longPressAction: longPressAction,
            userScrollAction: userScrollAction,
            outroStateAction: outroStateAction,
            frameAction: frameAction,
            rowVisibilityAction: rowVisibilityAction,
            copyMenuTitle: copyMenuTitle,
            translationMenuTitle: translationMenuTitle,
            romanizationMenuTitle: romanizationMenuTitle,
            menuProvider: menuProvider
        )
    }

    static func dismantleNSView(_ nsView: LyricsView, coordinator: LyricsPlayerCoordinator) {
        coordinator.dismantle(nsView)
    }
}
#elseif os(iOS)
private struct LyricsPlayerRepresentable: UIViewRepresentable {
    let source: LyricsPlayer.Source
    let configuration: LyricsConfiguration
    let reduceMotion: Bool
    let lineTapAction: ((LyricsLineTapEvent) -> Void)?
    let longPressAction: ((LyricsLongPressEvent) -> Void)?
    let userScrollAction: ((LyricsScrollEvent) -> Void)?
    let outroStateAction: ((LyricsOutroState) -> Void)?
    let frameAction: ((LyricsFrame) -> Void)?
    let rowVisibilityAction: ((LyricsRowVisibility) -> Void)?
    let copyMenuTitle: String?
    let translationMenuTitle: String?
    let romanizationMenuTitle: String?
    let menuProvider: ((LyricsMenuContext) -> [MelismaPlatformMenuItem])?

    func makeCoordinator() -> LyricsPlayerCoordinator { LyricsPlayerCoordinator() }

    func makeUIView(context: Context) -> LyricsView {
        let view = LyricsView(frame: .zero)
        context.coordinator.apply(
            to: view,
            source: source,
            configuration: configuration,
            reduceMotion: reduceMotion,
            lineTapAction: lineTapAction,
            longPressAction: longPressAction,
            userScrollAction: userScrollAction,
            outroStateAction: outroStateAction,
            frameAction: frameAction,
            rowVisibilityAction: rowVisibilityAction,
            copyMenuTitle: copyMenuTitle,
            translationMenuTitle: translationMenuTitle,
            romanizationMenuTitle: romanizationMenuTitle,
            menuProvider: menuProvider
        )
        return view
    }

    func updateUIView(_ uiView: LyricsView, context: Context) {
        context.coordinator.apply(
            to: uiView,
            source: source,
            configuration: configuration,
            reduceMotion: reduceMotion,
            lineTapAction: lineTapAction,
            longPressAction: longPressAction,
            userScrollAction: userScrollAction,
            outroStateAction: outroStateAction,
            frameAction: frameAction,
            rowVisibilityAction: rowVisibilityAction,
            copyMenuTitle: copyMenuTitle,
            translationMenuTitle: translationMenuTitle,
            romanizationMenuTitle: romanizationMenuTitle,
            menuProvider: menuProvider
        )
    }

    static func dismantleUIView(_ uiView: LyricsView, coordinator: LyricsPlayerCoordinator) {
        coordinator.dismantle(uiView)
    }
}
#endif
