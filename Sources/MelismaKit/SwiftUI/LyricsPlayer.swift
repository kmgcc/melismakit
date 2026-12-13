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
    package enum Source {
        case declarative(document: LyricsDocument?, time: Double, isPlaying: Bool, mediaDuration: Double?)
        case controller(LyricsController)
    }

    private let source: Source
    private let configuration: LyricsConfiguration
    private var bindings = LyricsSurfaceBindings()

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
        copy.bindings.lineTapAction = action
        return copy
    }

    public func onLongPress(_ action: @escaping (LyricsLongPressEvent) -> Void) -> Self {
        var copy = self
        copy.bindings.longPressAction = action
        return copy
    }

    public func onUserScroll(_ action: @escaping (LyricsScrollEvent) -> Void) -> Self {
        var copy = self
        copy.bindings.userScrollAction = action
        return copy
    }

    public func onOutroStateChange(_ action: @escaping (LyricsOutroState) -> Void) -> Self {
        var copy = self
        copy.bindings.outroStateAction = action
        return copy
    }

    /// Receives the per-frame presentation snapshot (render cost, cache telemetry, row frames).
    public func onFrame(_ action: @escaping (LyricsFrame) -> Void) -> Self {
        var copy = self
        copy.bindings.frameAction = action
        return copy
    }

    /// Reports a built-in context-menu toggle of the translation / romanization rows.
    /// Mirror it into the host's `configuration.content` to keep both sides in sync.
    public func onRowVisibilityChange(_ action: @escaping (LyricsRowVisibility) -> Void) -> Self {
        var copy = self
        copy.bindings.rowVisibilityAction = action
        return copy
    }

    public func contextMenuItems(
        copyTitle: String? = nil,
        _ provider: @escaping (LyricsMenuContext) -> [MelismaPlatformMenuItem]
    ) -> Self {
        var copy = self
        copy.bindings.copyMenuTitle = copyTitle
        copy.bindings.menuProvider = provider
        return copy
    }

    /// Titles of the built-in translation / romanization row toggles in the row context menu.
    public func rowVisibilityMenu(translationTitle: String, romanizationTitle: String) -> Self {
        var copy = self
        copy.bindings.translationMenuTitle = translationTitle
        copy.bindings.romanizationMenuTitle = romanizationTitle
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
            bindings: bindings
        )
        .blendMode(surfaceBlendMode)
    }
}

// Both SwiftUI surfaces share the same event, menu and source lifecycle.
// This stays package-only so the public entry points remain fluent modifiers.
package struct LyricsSurfaceBindings {
    package init() {}

    package var lineTapAction: ((LyricsLineTapEvent) -> Void)?
    package var longPressAction: ((LyricsLongPressEvent) -> Void)?
    package var userScrollAction: ((LyricsScrollEvent) -> Void)?
    package var outroStateAction: ((LyricsOutroState) -> Void)?
    package var frameAction: ((LyricsFrame) -> Void)?
    package var rowVisibilityAction: ((LyricsRowVisibility) -> Void)?
    package var copyMenuTitle: String?
    package var translationMenuTitle: String?
    package var romanizationMenuTitle: String?
    package var menuProvider: ((LyricsMenuContext) -> [MelismaPlatformMenuItem])?
}

// MARK: - O(1) Document Identity Fast-Path

struct LyricsDocumentFastKey: Equatable {
    let bufferAddress: UInt
    let groupCount: Int
    let title: String?
    let mediaDuration: Double?
    let declaredTimingMode: LyricsTimingMode?
    let metadata: [String: [String]]
    let diagnostics: [LyricsDiagnostic]

    init(_ document: LyricsDocument) {
        let addr: UInt = document.groups.withUnsafeBufferPointer { ptr in
            ptr.baseAddress.map { UInt(bitPattern: $0) } ?? 0
        }
        self.bufferAddress = addr
        self.groupCount = document.groups.count
        self.title = document.title
        self.mediaDuration = document.mediaDuration
        self.declaredTimingMode = document.declaredTimingMode
        self.metadata = document.metadata
        self.diagnostics = document.diagnostics
    }
}

// MARK: - Platform Representable Bridge

@MainActor
package final class LyricsPlayerCoordinator {
    package init() {}

    var attachedController: LyricsController?
    var lastConfiguration: LyricsConfiguration?
    var lastFastKey: LyricsDocumentFastKey?
    var lastDocument: LyricsDocument?
    var hasAppliedDocument = false
    var lastMediaDuration: Double?
    var lastTime: Double?
    var lastPlaying: Bool?

    package func apply(
        to view: LyricsView,
        source: LyricsPlayer.Source,
        configuration: LyricsConfiguration,
        reduceMotion: Bool,
        bindings: LyricsSurfaceBindings,
        defersSurfaceBlendToHost: Bool = true
    ) {
        view.defersSurfaceBlendToHost = defersSurfaceBlendToHost
        view.onLineTap = bindings.lineTapAction
        view.onLongPress = bindings.longPressAction
        view.onUserScroll = bindings.userScrollAction
        view.onOutroStateChange = bindings.outroStateAction
        view.onFrame = bindings.frameAction
        view.onRowVisibilityChange = bindings.rowVisibilityAction
        view.copyLyricsMenuTitle = bindings.copyMenuTitle ?? "Copy lyrics"
        view.translationMenuTitle = bindings.translationMenuTitle ?? "Translation"
        view.romanizationMenuTitle = bindings.romanizationMenuTitle ?? "Romanization"
        view.contextMenuProvider = bindings.menuProvider
        view.reduceMotionOverride = reduceMotion ? true : nil

        if lastConfiguration != configuration {
            view.configuration = configuration
            lastConfiguration = configuration
        }

        switch source {
        case .controller(let controller):
            if attachedController !== controller {
                detach(view)
                attachedController = controller
                controller.attach(view)
            }
        case .declarative(let document, let time, let isPlaying, let mediaDuration):
            if let old = attachedController {
                old.detach(view)
                attachedController = nil
                view.playbackRate = 1
            }
            let docChanged: Bool
            if let document {
                let key = LyricsDocumentFastKey(document)
                if hasAppliedDocument, let lastFastKey, key == lastFastKey {
                    docChanged = false
                } else if hasAppliedDocument, lastDocument == document {
                    // Retain the exact storage whose address the fast key uses.
                    self.lastDocument = document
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

    package func detach(_ view: LyricsView) {
        attachedController?.detach(view)
        attachedController = nil
        hasAppliedDocument = false
        lastFastKey = nil
        lastDocument = nil
        lastMediaDuration = nil
        lastTime = nil
        lastPlaying = nil
        lastConfiguration = nil
    }
}

@MainActor
private struct LyricsPlayerRepresentable {
    let source: LyricsPlayer.Source
    let configuration: LyricsConfiguration
    let reduceMotion: Bool
    let bindings: LyricsSurfaceBindings

    func makeCoordinator() -> LyricsPlayerCoordinator { LyricsPlayerCoordinator() }

    private func update(_ view: LyricsView, coordinator: LyricsPlayerCoordinator) {
        coordinator.apply(
            to: view,
            source: source,
            configuration: configuration,
            reduceMotion: reduceMotion,
            bindings: bindings
        )
    }
}

#if os(macOS)
extension LyricsPlayerRepresentable: NSViewRepresentable {
    func makeNSView(context: Context) -> LyricsView {
        let view = LyricsView(frame: .zero)
        update(view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ view: LyricsView, context: Context) {
        update(view, coordinator: context.coordinator)
    }

    static func dismantleNSView(_ view: LyricsView, coordinator: LyricsPlayerCoordinator) {
        coordinator.detach(view)
        view.releaseRenderingResources()
    }
}
#elseif os(iOS)
extension LyricsPlayerRepresentable: UIViewRepresentable {
    func makeUIView(context: Context) -> LyricsView {
        let view = LyricsView(frame: .zero)
        update(view, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ view: LyricsView, context: Context) {
        update(view, coordinator: context.coordinator)
    }

    static func dismantleUIView(_ view: LyricsView, coordinator: LyricsPlayerCoordinator) {
        coordinator.detach(view)
        view.releaseRenderingResources()
    }
}
#endif
