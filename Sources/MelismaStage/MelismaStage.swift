// MelismaStage — backdrop and lyrics on one Metal canvas.

import CoreGraphics
import MelismaBackground
import MelismaKit
import SwiftUI

/// SwiftUI stage that renders the animated backdrop and the lyrics into one
/// Metal canvas.
///
/// Supports two entry modes matching `LyricsPlayer`:
/// - **Declarative**: `MelismaStage(document:time:isPlaying:mediaDuration:artwork:...)`
///   for quick integration without managing a `LyricsController`.
/// - **Controller-driven**: `MelismaStage(controller:configuration:stageConfiguration:artwork:...)`
///   for zero parent SwiftUI invalidation during playback ticks and explicit seek / rate control.
///
/// The stage adds a single drawable and a single command buffer on top of the
/// regular lyrics surface: the backdrop is encoded first and the lyrics are
/// blended over it, so there is no second compositing step and no second
/// `CAMetalLayer` competing for a drawable.
@MainActor
public struct MelismaStage: View {
    private let source: LyricsPlayer.Source
    private let configuration: LyricsConfiguration
    private let stageConfiguration: MelismaStageConfiguration
    private let artwork: CGImage?
    private let audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)?

    private var bindings = LyricsSurfaceBindings()

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    /// Entry A (declarative): renders lyrics and backdrop in one canvas without
    /// managing a `LyricsController`. Uses `LyricsPlayer`'s O(1) document identity
    /// fast-path so periodic time ticks never diff the full `LyricsDocument`.
    ///
    /// In declarative mode, `isPlaying` drives both the lyric clock and the stage
    /// backdrop's play/pause state (`stageConfiguration.isPlaying`). To control
    /// the backdrop's play state independently or supply non-1x playback rates,
    /// use `MelismaStage(controller:...)`.
    public init(
        document: LyricsDocument?,
        time: Double,
        isPlaying: Bool,
        mediaDuration: Double? = nil,
        artwork: CGImage? = nil,
        configuration: LyricsConfiguration = LyricsConfiguration(),
        stageConfiguration: MelismaStageConfiguration = MelismaStageConfiguration(),
        audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? = nil
    ) {
        self.source = .declarative(
            document: document,
            time: time,
            isPlaying: isPlaying,
            mediaDuration: mediaDuration
        )
        self.configuration = configuration
        var resolvedStage = stageConfiguration
        resolvedStage.isPlaying = isPlaying
        self.stageConfiguration = resolvedStage
        self.artwork = artwork
        self.audioEnergyProvider = audioEnergyProvider
    }

    /// Entry B (controller-driven): zero SwiftUI parent view invalidation during
    /// playback when time ticks flow through `LyricsController.synchronize(...)`.
    public init(
        controller: LyricsController,
        configuration: LyricsConfiguration = LyricsConfiguration(),
        stageConfiguration: MelismaStageConfiguration = MelismaStageConfiguration(),
        artwork: CGImage? = nil,
        audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? = nil
    ) {
        self.source = .controller(controller)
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
            source: source,
            configuration: configuration,
            reduceMotion: reduceMotion,
            bindings: bindings,
            defersSurfaceBlendToHost: false
        )
        view.reduceMotionOverride = reduceMotion ? true : nil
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
