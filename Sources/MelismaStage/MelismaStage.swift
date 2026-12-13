// MelismaStage — backdrop and lyrics on one Metal canvas.

import CoreGraphics
import MelismaBackground
import MelismaKit
import SwiftUI

/// SwiftUI stage that renders the animated backdrop and the lyrics into one
/// Metal canvas.
///
/// The stage adds a single drawable and a single command buffer on top of the
/// regular lyrics surface: the backdrop is encoded first and the lyrics are
/// blended over it, so there is no second compositing step and no second
/// `CAMetalLayer` competing for a drawable.
@MainActor
public struct MelismaStage: View {
    private let controller: LyricsController
    private let configuration: LyricsConfiguration
    private let stageConfiguration: MelismaStageConfiguration
    private let artwork: CGImage?
    private let audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)?

    private var bindings = LyricsSurfaceBindings()

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    public init(
        controller: LyricsController,
        configuration: LyricsConfiguration = LyricsConfiguration(),
        stageConfiguration: MelismaStageConfiguration = MelismaStageConfiguration(),
        artwork: CGImage? = nil,
        audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? = nil
    ) {
        self.controller = controller
        self.configuration = configuration
        self.stageConfiguration = stageConfiguration
        self.artwork = artwork
        self.audioEnergyProvider = audioEnergyProvider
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

    public func onFrame(_ action: @escaping (LyricsFrame) -> Void) -> Self {
        var copy = self
        copy.bindings.frameAction = action
        return copy
    }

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

    public func rowVisibilityMenu(translationTitle: String, romanizationTitle: String) -> Self {
        var copy = self
        copy.bindings.translationMenuTitle = translationTitle
        copy.bindings.romanizationMenuTitle = romanizationTitle
        return copy
    }

    public var body: some View {
        MelismaStageRepresentable(
            stage: self,
            reduceMotion: accessibilityReduceMotion
        )
    }

    func apply(to view: MelismaStageView, coordinator: LyricsPlayerCoordinator, reduceMotion: Bool) {
        // The backdrop and lyrics are composited in one pass, not by SwiftUI.
        coordinator.apply(
            to: view.lyricsView,
            source: .controller(controller),
            configuration: configuration,
            reduceMotion: reduceMotion,
            bindings: bindings,
            defersSurfaceBlendToHost: false
        )
        view.stageConfiguration = stageConfiguration
        view.artwork = artwork
        view.audioEnergyProvider = audioEnergyProvider
    }
}

@MainActor
private struct MelismaStageRepresentable {
    let stage: MelismaStage
    let reduceMotion: Bool

    func makeCoordinator() -> LyricsPlayerCoordinator { LyricsPlayerCoordinator() }
}

#if os(macOS)
extension MelismaStageRepresentable: NSViewRepresentable {
    func makeNSView(context: Context) -> MelismaStageView {
        let view = MelismaStageView(frame: .zero)
        stage.apply(to: view, coordinator: context.coordinator, reduceMotion: reduceMotion)
        return view
    }

    func updateNSView(_ view: MelismaStageView, context: Context) {
        stage.apply(to: view, coordinator: context.coordinator, reduceMotion: reduceMotion)
    }

    static func dismantleNSView(_ view: MelismaStageView, coordinator: LyricsPlayerCoordinator) {
        coordinator.detach(view.lyricsView)
        view.releaseRenderingResources()
    }
}
#elseif os(iOS)
extension MelismaStageRepresentable: UIViewRepresentable {
    func makeUIView(context: Context) -> MelismaStageView {
        let view = MelismaStageView(frame: .zero)
        stage.apply(to: view, coordinator: context.coordinator, reduceMotion: reduceMotion)
        return view
    }

    func updateUIView(_ view: MelismaStageView, context: Context) {
        stage.apply(to: view, coordinator: context.coordinator, reduceMotion: reduceMotion)
    }

    static func dismantleUIView(_ view: MelismaStageView, coordinator: LyricsPlayerCoordinator) {
        coordinator.detach(view.lyricsView)
        view.releaseRenderingResources()
    }
}
#endif
