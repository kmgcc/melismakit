import XCTest
@testable import MelismaKit
@testable import MelismaStage

final class StageTypographyAlignmentTests: XCTestCase {
    @MainActor
    func testPlaygroundRouteKeepsItsPillAndHitTargetOnTheFocusedGroup() throws {
        let doc = LyricsDocument(groups: [
            .init(main: .init(range: .init(5, 20), text: "Opening")),
            .init(main: .init(range: .init(22, 75), text: "Section two")),
            .init(main: .init(range: .init(80, 95), text: "Last"))
        ])
        let stage = MelismaStageView(frame: CGRect(x: 0, y: 0, width: 760, height: 600))
        let view = stage.lyricsView
        let coordinator = LyricsPlayerCoordinator()
        defer {
            coordinator.detach(view)
            stage.releaseRenderingResources()
        }
        view.automaticDisplayUpdates = false
        view.frame = stage.bounds
        let controller = LyricsController()
        controller.install(document: doc, time: 46, playing: false, hostTime: 0)
        var config = LyricsConfiguration()
        config.behavior.interaction.showsHoverBackground = true
        config.behavior.timing.isLeadInEnabled = false
        config.layout.focusPosition = 0.5
        var t = 1.0
        for spring in [true, false] {
            config.motion.isSpringEnabled = spring
            for anchor in LyricsFocusAnchor.allCases {
                for offset in [-120.0, 120] {
                    config.layout.focusAnchor = anchor
                    config.layout.focusOffset = offset
                    MelismaStage(controller: controller, configuration: config)
                        .apply(to: stage, coordinator: coordinator, reduceMotion: !spring)
                    controller.synchronize(time: 46, playing: false, seek: true, motion: .immediate, hostTime: t)
                    for _ in doc.groups { _ = view.render(at: t) }
                    let frame = view.render(at: t + 2)
                    let row = frame.groups[1]
                    let y = switch anchor {
                    case .top: row.y
                    case .center: row.y + row.height / 2
                    case .bottom: row.y + row.height
                    }
                    XCTAssertEqual(y, 300 - offset, accuracy: 0.01)
                    let pt = CGPoint(x: 300, y: row.y + row.height / 2)
                    XCTAssertEqual(view.groupIndex(at: pt), 1)
                    view.updatePointerLocation(pt, hostTime: t + 2)
                    _ = view.render(at: t + 2)
                    _ = view.render(at: t + 3)
                    // Some CI simulators lack a render surface, but the row
                    // and hit checks above still run without Metal.
                    if let snapshot = view.lastRenderSnapshot {
                        let pill = try XCTUnwrap(snapshot.pills.first)
                        XCTAssertEqual(pill.rect.midY, pt.y, accuracy: 0.01)
                    }
                    t += 4
                }
            }
        }
        controller.synchronize(time: 0, playing: true, seek: true, hostTime: t)
        let intro = view.render(at: t + 1)
        XCTAssertEqual(intro.timeline.interlude?.anchor, -1)
        XCTAssertGreaterThan(try XCTUnwrap(intro.interlude).opacity, 0)
    }
}
