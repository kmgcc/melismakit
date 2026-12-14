import XCTest
@testable import MelismaKit

final class PlaybackBindingRegressionTests: XCTestCase {
    @MainActor
    private func surface() -> LyricsView {
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 480, height: 420))
        view.automaticDisplayUpdates = false
        view.reduceMotionOverride = true
        return view
    }

    private func document(_ title: String) -> LyricsDocument {
        LyricsDocument(groups: [LyricGroup(main: LyricLine(range: .init(0, 90), text: title))])
    }

    @MainActor
    func testDeclarativeControllerRoundTripAndEmptySource() {
        let view = surface()
        let coordinator = LyricsPlayerCoordinator()
        func apply(_ source: LyricsPlayer.Source) {
            coordinator.apply(
                to: view, source: source, configuration: LyricsConfiguration(),
                reduceMotion: true, bindings: LyricsSurfaceBindings()
            )
        }
        let a = document("A")
        let source = LyricsPlayer.Source.declarative(document: a, time: 3, isPlaying: false, mediaDuration: 100)
        let b = LyricsController()
        b.install(document: document("B"), time: 5, hostTime: 0)
        b.synchronize(time: 5, playing: true, rate: 2, hostTime: 0)
        apply(source)
        apply(.controller(b))
        XCTAssertEqual(view.document, document("B"))
        XCTAssertEqual(view.render(at: 1).timeline.time, 7)
        apply(source)
        XCTAssertEqual(view.document, a)
        XCTAssertEqual(view.playbackRate, 1)
        XCTAssertEqual(view.mediaDuration, 100)
        XCTAssertEqual(view.render(at: 2).timeline.time, 3)
        b.clear()
        XCTAssertEqual(view.document, a)
        apply(.controller(LyricsController()))
        XCTAssertNil(view.document)
        XCTAssertNil(view.mediaDuration)
        XCTAssertNil(view.lastFrame)
        apply(source)
        XCTAssertEqual(view.document, a)
        apply(.declarative(document: nil, time: 0, isPlaying: false, mediaDuration: nil))
        XCTAssertNil(view.document)
        coordinator.detach(view)
    }

    @MainActor
    func testExplicitSeekAndPauseScrubRestartTheInterludeAtRequestedTime() throws {
        let doc = LyricsDocument(groups: [LyricGroup(main: LyricLine(range: .init(8, 10), text: "First"))])
        for playing in [true, false] {
            let view = surface()
            view.configuration.behavior.timing.isLeadInEnabled = false
            view.install(document: doc, playing: true, hostTime: 0)
            let progressed = try XCTUnwrap(view.render(at: 2).interlude)
            XCTAssertEqual(progressed.opacity, 1, accuracy: 0.001)
            // One explicit playing seek and one simultaneous pause + scrub.
            view.synchronize(time: 0.75, playing: playing, seek: playing, hostTime: 2.1)
            let restarted = try XCTUnwrap(view.render(at: 2.1).interlude)
            XCTAssertEqual(restarted.opacity, 0.5, accuracy: 0.001)
        }
    }

    @MainActor
    func testDeclarativePauseAndScrubInOneUpdate() {
        let view = surface()
        let coordinator = LyricsPlayerCoordinator()
        let doc = document("A")
        for (time, playing) in [(10.0, true), (60.0, false)] {
            coordinator.apply(
                to: view, source: .declarative(document: doc, time: time, isPlaying: playing, mediaDuration: nil),
                configuration: LyricsConfiguration(), reduceMotion: true, bindings: LyricsSurfaceBindings()
            )
        }
        XCTAssertEqual(view.render(at: 100).timeline.time, 60)
    }

    @MainActor
    func testControllerTransfersAndStaleDetachCannotStealPlayback() {
        let a = surface(), b = surface()
        let first = LyricsController(), second = LyricsController()
        first.install(document: document("one"))
        a.attach(controller: first)
        b.attach(controller: first)
        XCTAssertNil(a.document)
        a.detach(controller: first)
        first.install(document: document("two"))
        XCTAssertEqual(b.document, document("two"))
        b.attach(controller: second)
        XCTAssertNil(b.document)
        first.install(document: document("stale"))
        XCTAssertNil(b.document)
        second.install(document: document("new"))
        XCTAssertEqual(b.document, document("new"))
    }

    @MainActor
    func testRemountRetainsAcceptedClockAndIgnoresInvalidSamples() {
        let controller = LyricsController()
        let view = surface()
        controller.install(document: document("A"), time: 10, playing: true, hostTime: 0)
        controller.synchronize(time: .nan, playing: false, hostTime: 0.5)
        view.attach(controller: controller)
        XCTAssertEqual(view.render(at: 1).timeline.time, 11)
        controller.synchronize(time: 10.8, playing: false, hostTime: 1)
        controller.synchronize(time: 30, playing: true, hostTime: .infinity)
        controller.synchronize(time: 40, playing: true, rate: .nan, hostTime: 2)
        view.detach(controller: controller)
        view.attach(controller: controller)
        XCTAssertEqual(view.render(at: 4).timeline.time, 11)
        view.synchronize(time: 57, playing: true, hostTime: .nan)
        XCTAssertEqual(view.render(at: 5).timeline.time, 11)
    }

    @MainActor
    func testLateDurationMatchesDirectInstallForOpenLastLine() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: LyricLine(range: .init(10), text: "Open")),
            LyricGroup(main: LyricLine(range: .init(0, 8), text: "First"))
        ])
        let view = surface(), reference = surface()
        let controller = LyricsController()
        view.attach(controller: controller)
        controller.install(document: doc, time: 20, hostTime: 0)
        XCTAssertEqual(view.render(at: 0).timeline.phase, .lyricsEnded)
        controller.setMediaDuration(60)
        reference.install(document: doc, mediaDuration: 60, time: 20, hostTime: 0)
        let late = view.render(at: 1)
        XCTAssertEqual(late.timeline.phase, .active)
        XCTAssertEqual(late.timeline, reference.render(at: 1).timeline)
        XCTAssertEqual(view.diagnosticTimings, reference.diagnosticTimings)
        XCTAssertEqual(view.diagnosticTimings.last?.main.words.last?.range.end, 60)
        XCTAssertNil(view.document?.groups.first?.main.range.end)
        controller.setMediaDuration(nil)
        XCTAssertEqual(view.render(at: 2).timeline.phase, .lyricsEnded)
        XCTAssertEqual(view.diagnosticTimings.last?.main.range.end, 15)
    }

    #if os(iOS)
    @MainActor
    func testFollowSeekClearAndInstallCancelFling() throws {
        let view = surface()
        let doc = document("A")
        view.install(document: doc, hostTime: 0)
        let scroll = try XCTUnwrap(view.subviews.compactMap { $0 as? LyricsScrollView }.first)
        let actions: [() -> Void] = [
            { view.followCurrentLyrics() },
            { view.synchronize(time: 20, playing: false, seek: true, hostTime: 1) },
            { view.install(document: doc, hostTime: 1) },
            { view.clear(hostTime: 1) }
        ]
        for action in actions {
            scroll.scrollViewWillBeginDragging(scroll)
            scroll.contentOffset.y = 10
            scroll.scrollViewDidEndDragging(scroll, willDecelerate: true)
            XCTAssertTrue(scroll.ownsOffset)
            XCTAssertFalse(view.isFollowing)
            action()
            XCTAssertFalse(scroll.ownsOffset)
            scroll.scrollViewDidScroll(scroll)
            XCTAssertTrue(view.isFollowing)
        }
    }

    @MainActor
    func testUIKitOverscrollMovesMetalRowsAtBothEndsAndSurvivesRender() throws {
        let view = surface()
        let lines = (0..<24).map { i in
            LyricGroup(main: LyricLine(range: .init(Double(i), Double(i+1)), text: "Row " + String(i)))
        }
        view.install(document: LyricsDocument(groups: lines), time: 12, hostTime: 0)
        let scroll = try XCTUnwrap(view.subviews.compactMap { $0 as? LyricsScrollView }.first)
        XCTAssertTrue(scroll.bounces && scroll.alwaysBounceVertical)
        XCTAssertGreaterThan(scroll.contentOffset.y, 0)
        let end = scroll.contentSize.height - scroll.bounds.height
        XCTAssertGreaterThan(end, scroll.contentOffset.y)
        var phases: [LyricsScrollPhase] = []
        view.onUserScroll = { phases.append($0.phase) }
        for (edge, pull) in [(0.0, -38.0), (end, 38.0)] {
            phases.removeAll()
            scroll.scrollViewWillBeginDragging(scroll)
            scroll.contentOffset.y = edge
            let atEdge = view.render(at: 1).groups[12].y
            scroll.contentOffset.y = edge + pull
            let outside = view.render(at: 1.1).groups[12].y
            XCTAssertEqual(outside, atEdge - pull, accuracy: 0.1)
            scroll.scrollViewDidEndDragging(scroll, willDecelerate: true)
            scroll.contentOffset.y = edge + pull / 2
            XCTAssertEqual(view.render(at: 1.2).groups[12].y, atEdge - pull / 2, accuracy: 0.1)
            scroll.contentOffset.y = edge
            scroll.scrollViewDidEndDecelerating(scroll)
            XCTAssertEqual(view.render(at: 1.3).groups[12].y, atEdge, accuracy: 0.1)
            XCTAssertEqual(phases, [.began, .changed, .changed, .ended])
            XCTAssertFalse(scroll.ownsOffset)
        }
    }

    @MainActor
    func testSeekInReleaseCallbackCancelsNativeScrollImmediately() throws {
        let view = surface()
        view.install(document: document("One"), hostTime: 0)
        let scroll = try XCTUnwrap(view.subviews.compactMap { $0 as? LyricsScrollView }.first)
        view.onUserScroll = { [weak view] event in
            if event.phase == .ended { view?.followCurrentLyrics() }
        }
        scroll.scrollViewWillBeginDragging(scroll)
        scroll.contentOffset.y = -60
        scroll.scrollViewDidEndDragging(scroll, willDecelerate: true)
        XCTAssertFalse(scroll.ownsOffset)
        XCTAssertTrue(view.render(at: 1).following)
        XCTAssertEqual(scroll.contentOffset.y, 0)
    }
    #endif
}
