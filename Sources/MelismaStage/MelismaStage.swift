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

    private var lineTapAction: ((LyricsLineTapEvent) -> Void)?
    private var longPressAction: ((LyricsLongPressEvent) -> Void)?
    private var userScrollAction: ((LyricsScrollEvent) -> Void)?
    private var outroStateAction: ((LyricsOutroState) -> Void)?
    private var frameAction: ((LyricsFrame) -> Void)?
    private var rowVisibilityAction: ((LyricsRowVisibility) -> Void)?
    private var copyMenuTitle: String?
    private var translationMenuTitle: String?
    private var romanizationMenuTitle: String?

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

    public func onFrame(_ action: @escaping (LyricsFrame) -> Void) -> Self {
        var copy = self
        copy.frameAction = action
        return copy
    }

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
        return copy
    }

    public func rowVisibilityMenu(translationTitle: String, romanizationTitle: String) -> Self {
        var copy = self
        copy.translationMenuTitle = translationTitle
        copy.romanizationMenuTitle = romanizationTitle
        return copy
    }

    public var body: some View {
        MelismaStageRepresentable(
            controller: controller,
            configuration: configuration,
            stageConfiguration: stageConfiguration,
            artwork: artwork,
            audioEnergyProvider: audioEnergyProvider,
            reduceMotion: accessibilityReduceMotion,
            lineTapAction: lineTapAction,
            longPressAction: longPressAction,
            userScrollAction: userScrollAction,
            outroStateAction: outroStateAction,
            frameAction: frameAction,
            rowVisibilityAction: rowVisibilityAction,
            copyMenuTitle: copyMenuTitle,
            translationMenuTitle: translationMenuTitle,
            romanizationMenuTitle: romanizationMenuTitle
        )
    }
}

@MainActor
private final class MelismaStageCoordinator {
    private var attachedController: LyricsController?
    private var lastConfiguration: LyricsConfiguration?

    func apply(
        to stage: MelismaStageView,
        controller: LyricsController,
        configuration: LyricsConfiguration,
        stageConfiguration: MelismaStageConfiguration,
        artwork: CGImage?,
        audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)?,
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
        let view = stage.lyricsView
        // The stage composites the lyrics additively itself, so the surface
        // must not hand the blend back to the SwiftUI layer stack.
        view.defersSurfaceBlendToHost = false
        view.onLineTap = lineTapAction
        view.onLongPress = longPressAction
        view.onUserScroll = userScrollAction
        view.onOutroStateChange = outroStateAction
        view.onFrame = frameAction
        view.onRowVisibilityChange = rowVisibilityAction
        if let copyMenuTitle { view.copyLyricsMenuTitle = copyMenuTitle }
        if let translationMenuTitle { view.translationMenuTitle = translationMenuTitle }
        if let romanizationMenuTitle { view.romanizationMenuTitle = romanizationMenuTitle }
        view.contextMenuProvider = menuProvider
        view.reduceMotionOverride = reduceMotion ? true : nil

        if lastConfiguration != configuration {
            view.configuration = configuration
            lastConfiguration = configuration
        }

        if attachedController !== controller {
            if let attachedController {
                view.detach(controller: attachedController)
            }
            attachedController = controller
            view.attach(controller: controller)
        }

        stage.stageConfiguration = stageConfiguration
        stage.artwork = artwork
        stage.audioEnergyProvider = audioEnergyProvider
    }

    func dismantle(_ stage: MelismaStageView) {
        if let attachedController {
            stage.lyricsView.detach(controller: attachedController)
        }
        attachedController = nil
        stage.releaseRenderingResources()
    }
}

#if os(macOS)
private struct MelismaStageRepresentable: NSViewRepresentable {
    let controller: LyricsController
    let configuration: LyricsConfiguration
    let stageConfiguration: MelismaStageConfiguration
    let artwork: CGImage?
    let audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)?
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

    func makeCoordinator() -> MelismaStageCoordinator { MelismaStageCoordinator() }

    func makeNSView(context: Context) -> MelismaStageView {
        let view = MelismaStageView(frame: .zero)
        update(view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ nsView: MelismaStageView, context: Context) {
        update(nsView, coordinator: context.coordinator)
    }

    private func update(_ view: MelismaStageView, coordinator: MelismaStageCoordinator) {
        coordinator.apply(
            to: view,
            controller: controller,
            configuration: configuration,
            stageConfiguration: stageConfiguration,
            artwork: artwork,
            audioEnergyProvider: audioEnergyProvider,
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
            menuProvider: nil
        )
    }

    static func dismantleNSView(_ nsView: MelismaStageView, coordinator: MelismaStageCoordinator) {
        coordinator.dismantle(nsView)
    }
}
#elseif os(iOS)
private struct MelismaStageRepresentable: UIViewRepresentable {
    let controller: LyricsController
    let configuration: LyricsConfiguration
    let stageConfiguration: MelismaStageConfiguration
    let artwork: CGImage?
    let audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)?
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

    func makeCoordinator() -> MelismaStageCoordinator { MelismaStageCoordinator() }

    func makeUIView(context: Context) -> MelismaStageView {
        let view = MelismaStageView(frame: .zero)
        update(view, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ uiView: MelismaStageView, context: Context) {
        update(uiView, coordinator: context.coordinator)
    }

    private func update(_ view: MelismaStageView, coordinator: MelismaStageCoordinator) {
        coordinator.apply(
            to: view,
            controller: controller,
            configuration: configuration,
            stageConfiguration: stageConfiguration,
            artwork: artwork,
            audioEnergyProvider: audioEnergyProvider,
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
            menuProvider: nil
        )
    }

    static func dismantleUIView(_ uiView: MelismaStageView, coordinator: MelismaStageCoordinator) {
        coordinator.dismantle(uiView)
    }
}
#endif
