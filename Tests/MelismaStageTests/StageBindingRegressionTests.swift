import XCTest
import MelismaKit
@testable import MelismaStage

final class StageBindingRegressionTests: XCTestCase {
    @MainActor
    func testStageMenuProviderIsForwardedAndRemovedAcrossSourceChanges() {
        let coordinator = LyricsPlayerCoordinator()
        let stage = MelismaStageView(frame: .zero)
        defer {
            coordinator.detach(stage.lyricsView)
            stage.releaseRenderingResources()
        }
        stage.lyricsView.automaticDisplayUpdates = false
        let controller = LyricsController()
        controller.install(document: LyricsDocument(groups: []))
        var received: LyricsMenuContext?
        let context = LyricsMenuContext(groupIndex: 2, sourceID: "third")
        MelismaStage(controller: controller)
            .contextMenuItems(copyTitle: "Copy this line") { received = $0; return [] }
            .apply(to: stage, coordinator: coordinator, reduceMotion: true)
        XCTAssertFalse(stage.lyricsView.defersSurfaceBlendToHost)
        XCTAssertEqual(stage.lyricsView.copyLyricsMenuTitle, "Copy this line")
        _ = stage.lyricsView.contextMenuProvider?(context)
        XCTAssertEqual(received, context)
        XCTAssertNotNil(stage.lyricsView.document)

        MelismaStage(controller: LyricsController())
            .apply(to: stage, coordinator: coordinator, reduceMotion: true)
        XCTAssertNil(stage.lyricsView.document)
        XCTAssertNil(stage.lyricsView.contextMenuProvider)
        XCTAssertEqual(stage.lyricsView.copyLyricsMenuTitle, "Copy lyrics")
    }

    @MainActor
    func testDeclarativeStageSyncsDocumentTimeBackdropPlayStateAndEvents() {
        let coordinator = LyricsPlayerCoordinator()
        let stage = MelismaStageView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        defer {
            coordinator.detach(stage.lyricsView)
            stage.releaseRenderingResources()
        }
        stage.lyricsView.automaticDisplayUpdates = false

        let doc = LyricsDocument(groups: [
            LyricGroup(main: LyricLine(range: LyricRange(0, 5), text: "Line one")),
            LyricGroup(main: LyricLine(range: LyricRange(5, 10), text: "Line two")),
        ])
        var tappedTime: Double?

        MelismaStage(
            document: doc,
            time: 2.5,
            isPlaying: true,
            mediaDuration: 120
        )
        .onLineTap { tappedTime = $0.seekTime }
        .apply(to: stage, coordinator: coordinator, reduceMotion: true)

        XCTAssertEqual(stage.lyricsView.document, doc)
        XCTAssertTrue(stage.isPlaying)
        XCTAssertNotNil(stage.lyricsView.onLineTap)

        // Declarative isPlaying drives both lyric playback and backdrop play/pause state.
        MelismaStage(
            document: doc,
            time: 6.0,
            isPlaying: false,
            mediaDuration: 120
        )
        .onLineTap { tappedTime = $0.seekTime }
        .apply(to: stage, coordinator: coordinator, reduceMotion: true)

        XCTAssertFalse(stage.isPlaying)
        XCTAssertEqual(stage.lyricsView.document, doc)

        // Clearing document to nil clears the lyrics surface without crashing.
        MelismaStage(
            document: nil,
            time: 0,
            isPlaying: false
        )
        .apply(to: stage, coordinator: coordinator, reduceMotion: true)

        XCTAssertNil(stage.lyricsView.document)
        XCTAssertNil(stage.lyricsView.onLineTap)
        XCTAssertNil(tappedTime)
    }

    @MainActor
    func testStaticStageSkipsAudioProviderWhileLyricsContinueRendering() {
        let stage = MelismaStageView(frame: .zero)
        defer { stage.releaseRenderingResources() }
        stage.lyricsView.automaticDisplayUpdates = false
        var calls = 0
        stage.reduceMotionOverride = true
        stage.audioEnergyProvider = { calls += 1; return .zero }
        for _ in 0..<60 { stage.lyricsView.willRenderFrame?() }
        XCTAssertEqual(calls, 0)
        stage.stageConfiguration.backdrop.reduceMotionBehavior = .ignore
        stage.lyricsView.willRenderFrame?()
        XCTAssertEqual(calls, 1)
        stage.reduceMotionOverride = false
        stage.stageConfiguration.backdrop.reduceMotionBehavior = .forceReduced
        stage.lyricsView.willRenderFrame?()
        XCTAssertEqual(calls, 1)
    }

    @MainActor
    func testStageForwardsReduceMotionToLyricsAndBackdrop() {
        let coordinator = LyricsPlayerCoordinator()
        let stage = MelismaStageView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        defer {
            coordinator.detach(stage.lyricsView)
            stage.releaseRenderingResources()
        }
        stage.lyricsView.automaticDisplayUpdates = false

        let doc = LyricsDocument(groups: [
            LyricGroup(main: LyricLine(range: LyricRange(0, 5), text: "Line one")),
        ])
        MelismaStage(document: doc, time: 0, isPlaying: true)
            .apply(to: stage, coordinator: coordinator, reduceMotion: true)
        XCTAssertEqual(stage.reduceMotionOverride, true)
        XCTAssertEqual(stage.lyricsView.reduceMotionOverride, true)

        stage.reduceMotionOverride = false
        XCTAssertEqual(stage.lyricsView.reduceMotionOverride, false)
    }
}
