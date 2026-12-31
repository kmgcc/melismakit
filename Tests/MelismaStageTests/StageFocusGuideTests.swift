import XCTest
import MelismaKit
@testable import MelismaStage

final class StageFocusGuideTests: XCTestCase {
    @MainActor
    func testPlaygroundControllerBackedStageUsesLogicalViewportAtPausedIntro() throws {
        let bounds = CGRect(x: 0, y: 0, width: 760, height: 600)
        let stage = MelismaStageView(frame: bounds)
        let coordinator = LyricsPlayerCoordinator()
        defer {
            coordinator.detach(stage.lyricsView)
            stage.releaseRenderingResources()
        }
        stage.lyricsView.automaticDisplayUpdates = false
        #if os(macOS)
        stage.needsLayout = true
        stage.layoutSubtreeIfNeeded()
        #else
        stage.setNeedsLayout()
        stage.layoutIfNeeded()
        #endif
        let controller = LyricsController()
        controller.install(document: LyricsDocument(groups: [
            .init(main: .init(range: .init(9, 15), text: "Opening row"))
        ]))
        var config = LyricsConfiguration()
        config.behavior.timing.isLeadInEnabled = false
        config.layout.focusOffset = 120
        for anchor in LyricsFocusAnchor.allCases {
            config.layout.focusAnchor = anchor
            MelismaStage(controller: controller, configuration: config)
                .apply(to: stage, coordinator: coordinator, reduceMotion: true)
            let frame = stage.lyricsView.render(at: 1)
            XCTAssertEqual(frame.timeline.interlude?.anchor, -1)
            XCTAssertEqual(stage.lyricsView.bounds.size, bounds.size)
            let row = try XCTUnwrap(frame.groups.first)
            let y = switch anchor {
            case .top: row.y
            case .center: row.y + row.height / 2
            case .bottom: row.y + row.height
            }
            XCTAssertEqual(y, config.resolvedFocusLineY(for: bounds.height), accuracy: 0.01)
        }
    }
}
