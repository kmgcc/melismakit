import XCTest
@testable import MelismaKit

final class FocusGuideRegressionTests: XCTestCase {
    private func anchorY(_ group: LyricsGroupFrame, _ anchor: LyricsFocusAnchor) -> Double {
        switch anchor {
        case .top: return group.y
        case .center: return group.y + group.height / 2
        case .bottom: return group.y + group.height
        }
    }

    func testGuideUsesResolvedPositionAndOffsetWithoutClipping() {
        var c = LyricsConfiguration()
        c.layout.focusPosition = .nan
        c.layout.focusOffset = .infinity
        XCTAssertEqual(c.resolvedFocusLineY(for: 600), 128, accuracy: 0.001)
        c.layout.focusPosition = -1
        c.layout.focusOffset = 120
        XCTAssertEqual(c.resolvedFocusLineY(for: 600), -120)
        c.layout.focusPosition = 2
        c.layout.focusOffset = -120
        XCTAssertEqual(c.resolvedFocusLineY(for: 600), 720)
        XCTAssertEqual(c.resolvedFocusLineY(for: .nan), 120)
    }

    @MainActor
    func testPausedOpeningKeepsFirstGroupOnGuideAcrossAnchorsAndOffsets() throws {
        let first = LyricLine(range: .init(8, 14), text: "First synthetic row",
                              translations: [.init(text: "A second line of text")])
        let backing = LyricLine(range: .init(9, 13), text: "Backing", isBackground: true)
        let doc = LyricsDocument(groups: [
            .init(main: first, background: backing),
            .init(main: .init(range: .init(20, 26), text: "Next"))
        ])
        for (width, height, font) in [(760.0, 600.0, 35.0), (300.0, 450.0, 48.0)] {
            let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: width, height: height))
            defer { view.releaseRenderingResources() }
            view.configuration.behavior.timing.isLeadInEnabled = false
            view.configuration.content.showsTranslation = true
            view.configuration.typography.fontSize = font
            view.configuration.layout.focusPosition = 0.32
            // Use the live view entry point with the clock stopped, as in the Playground.
            view.install(document: doc, time: 0, playing: false, hostTime: 0)
            var host = 0.0
            for springs in [false, true] {
                view.configuration.motion.isSpringEnabled = springs
                for anchor in LyricsFocusAnchor.allCases {
                    for offset in [120.0, 0, -63] {
                        view.configuration.layout.focusAnchor = anchor
                        view.configuration.layout.focusOffset = offset
                        host += 4
                        view.finishLayout(at: host)
                        // Frame samples are deterministic; wall time never advances media here.
                        let frame = view.render(at: host + 3)
                        XCTAssertEqual(frame.timeline.time, 0)
                        XCTAssertEqual(frame.timeline.interlude?.anchor, -1)
                        XCTAssertEqual(try XCTUnwrap(frame.interlude).opacity, 0)
                        let row = try XCTUnwrap(frame.groups.first)
                        XCTAssertEqual(anchorY(row, anchor), height * 0.32 - offset, accuracy: 0.1,
                                       "\(anchor), \(offset) pt, \(width) pt, springs=\(springs)")
                    }
                }
            }
        }
    }

    @MainActor
    func testIntroPlaybackVisiblePauseAndSeekBackOnlyReserveTheIntendedSlot() throws {
        let doc = LyricsDocument(groups: [
            .init(main: .init(range: .init(8, 12), text: "First")),
            .init(main: .init(range: .init(20, 24), text: "Next"))
        ])
        for anchor in LyricsFocusAnchor.allCases {
            let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 600))
            defer { view.releaseRenderingResources() }
            view.configuration.behavior.timing.isLeadInEnabled = false
            view.configuration.motion.isSpringEnabled = false
            view.reduceMotionOverride = true
            view.configuration.layout.focusAnchor = anchor
            view.configuration.layout.focusOffset = 120
            let axis = 600.0 * 0.32 - 120
            view.install(document: doc, time: 0, playing: false, hostTime: 0)
            XCTAssertEqual(anchorY(try XCTUnwrap(view.render(at: 1).groups.first), anchor), axis, accuracy: 0.01)

            view.synchronize(time: 0, playing: true, hostTime: 1)
            let playing = view.render(at: 3) // Two seconds into the intro, the marker is visible.
            XCTAssertGreaterThan(try XCTUnwrap(playing.interlude).opacity, 0)
            let untilPaused = try XCTUnwrap(playing.groups.first)
            XCTAssertGreaterThan(anchorY(untilPaused, anchor), axis + 1)
            view.synchronize(time: 2, playing: false, hostTime: 3)
            let hold = view.render(at: 4)
            XCTAssertEqual(try XCTUnwrap(hold.interlude).y, try XCTUnwrap(playing.interlude).y, accuracy: 0.01)
            XCTAssertEqual(try XCTUnwrap(hold.groups.first).y, untilPaused.y, accuracy: 0.01)

            view.synchronize(time: 9, playing: true, seek: true, hostTime: 5)
            let active = view.render(at: 5)
            XCTAssertNil(active.interlude)
            XCTAssertEqual(anchorY(try XCTUnwrap(active.groups.first), anchor), axis, accuracy: 0.01)

            view.synchronize(time: 14, playing: false, seek: true, hostTime: 6)
            let midSong = view.render(at: 6)
            XCTAssertEqual(try XCTUnwrap(midSong.interlude).anchor, 0)
            XCTAssertGreaterThan(try XCTUnwrap(midSong.interlude).opacity, 0)
            view.synchronize(time: 0.25, playing: false, seek: true, hostTime: 7)
            let back = view.render(at: 7)
            XCTAssertEqual(back.timeline.interlude?.anchor, -1)
            XCTAssertEqual(try XCTUnwrap(back.interlude).opacity, 0)
            XCTAssertEqual(anchorY(try XCTUnwrap(back.groups.first), anchor), axis, accuracy: 0.01)
        }
    }
}
