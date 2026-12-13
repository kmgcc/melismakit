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
}
