import XCTest
@testable import MelismaKit

/// Comprehensive 14-scenario verification matrix for long instrumental outro detection,
/// fade-out, user reveal, seek/pause/config transitions, and estimated/open-line safety.
final class OutroControllerTests: XCTestCase {
    private func makeDocument(
        lastEnd: Double? = 20.0,
        isEndEstimated: Bool = false,
        backgroundEnd: Double? = nil,
        mediaDuration: Double? = 50.0
    ) -> LyricsDocument {
        let line1 = LyricLine(
            sourceID: "L1",
            range: LyricRange(start: 2.0, end: 10.0),
            words: [LyricWord(text: "First line", range: LyricRange(start: 2.0, end: 10.0))]
        )
        let line2 = LyricLine(
            sourceID: "L2",
            range: LyricRange(start: 12.0, end: lastEnd),
            words: [LyricWord(text: "Final vocal", range: LyricRange(start: 12.0, end: lastEnd))],
            isEndEstimated: isEndEstimated
        )
        let bg: LyricLine? = backgroundEnd.map { end in
            LyricLine(
                sourceID: "BG2",
                range: LyricRange(start: 15.0, end: end),
                words: [LyricWord(text: "echo", range: LyricRange(start: 15.0, end: end))],
                isBackground: true
            )
        }
        return LyricsDocument(
            groups: [
                LyricGroup(main: line1),
                LyricGroup(main: line2, background: bg),
            ],
            title: "Outro Test",
            mediaDuration: mediaDuration
        )
    }

    @MainActor
    private func makeView() -> LyricsView {
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
        view.configuration.appearance.contentOpacity = 1.0
        view.configuration.motion.isSpringEnabled = false
        view.configuration.motion.outroExitDuration = 0.50
        view.configuration.effects.isBlurEnabled = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.behavior.outro.minimumDuration = 10.0
        view.configuration.behavior.outro.hideDelay = 0.0
        return view
    }

    /// 1. Long outro with an explicit hold: waits for `hideDelay`, exits over the fast
    /// travel spring, reports `.hidden` once the opacity curve has finished.
    @MainActor
    func testLongOutroHoldsFadesAndHides() {
        let view = makeView()
        view.configuration.behavior.outro.hideDelay = 2.0
        var reported: [LyricsOutroState] = []
        view.onOutroStateChange = { reported.append($0) }
        view.install(document: makeDocument(lastEnd: 20, mediaDuration: 50), time: 18, playing: true, hostTime: 0)

        let beforeEnd = view.render(at: 0.5) // media = 18.5
        XCTAssertEqual(beforeEnd.outro.visibility, .visible)
        XCTAssertEqual(beforeEnd.contentOpacity, 1.0, accuracy: 0.001)

        let inHold = view.render(at: 3.0) // media = 21.0 (lyricEnd 20 + 1s < hideDelay 2s)
        XCTAssertEqual(inHold.outro.phase, .outro)
        XCTAssertEqual(inHold.outro.visibility, .visible)
        XCTAssertEqual(inHold.contentOpacity, 1.0, accuracy: 0.001)

        let fadeStart = view.render(at: 4.1) // media = 22.1 (>= 22.0)
        XCTAssertEqual(fadeStart.outro.visibility, .fadingOut)

        let midFade = view.render(at: 4.4) // 0.3s into the exit travel
        XCTAssertEqual(midFade.outro.visibility, .fadingOut)
        XCTAssertLessThan(midFade.contentOpacity, 0.9)
        XCTAssertGreaterThan(midFade.contentOpacity, 0.05)

        let leftViewport = view.render(at: 4.7) // 0.6s: the travel has left the viewport
        XCTAssertEqual(leftViewport.outro.visibility, .hidden)
        XCTAssertLessThan(leftViewport.contentOpacity, 0.05)

        let hidden = view.render(at: 5.5) // well past fadeDuration
        XCTAssertEqual(hidden.outro.visibility, .hidden)
        XCTAssertEqual(hidden.contentOpacity, 0.0, accuracy: 0.001)

        // Repeated frames while hidden must NOT emit duplicate edge callbacks.
        let countBefore = reported.count
        _ = view.render(at: 6.0)
        _ = view.render(at: 7.0)
        XCTAssertEqual(reported.count, countBefore, "onOutroStateChange must be strictly edge-triggered")
    }

    /// 15. The exit is the last row's own ending: with the default `hideDelay` of `0`
    /// it begins on the frame that row's highlight lands, and it takes the configured
    /// `motion.outroExitDuration` (0.5 s by default) to travel out.
    @MainActor
    func testExitStartsWithLastRowAndUsesConfiguredDuration() {
        let view = makeView()
        view.install(document: makeDocument(lastEnd: 20, mediaDuration: 50), time: 19.5, playing: true, hostTime: 0)

        let singing = view.render(at: 0.4) // media = 19.9
        XCTAssertEqual(singing.outro.visibility, .visible)
        XCTAssertEqual(singing.contentOpacity, 1.0, accuracy: 0.001)

        let atEnd = view.render(at: 0.55) // media = 20.05: the last row has finished
        XCTAssertEqual(atEnd.outro.phase, .outro)
        XCTAssertEqual(atEnd.outro.visibility, .fadingOut, "the exit must begin when the last row finishes")
        XCTAssertEqual(atEnd.contentOpacity, 1.0, accuracy: 0.01, "the first exit frame must not flash")

        let moving = view.render(at: 0.85) // 0.3s into the travel
        XCTAssertLessThan(moving.contentOpacity, 0.45)
        XCTAssertGreaterThan(moving.contentOpacity, 0.05, "the rows must still be visible while they move")

        let gone = view.render(at: 1.15) // 0.6s into the travel
        XCTAssertEqual(gone.outro.visibility, .hidden)
        XCTAssertLessThan(gone.contentOpacity, 0.05)
    }

    /// 16. `motion.outroExitDuration` is an independent knob: a longer value keeps the
    /// rows on screen longer, and it never depends on `outro.fadeDuration`.
    @MainActor
    func testOutroExitDurationControlsTravelSpeed() {
        let slow = makeView()
        slow.configuration.motion.outroExitDuration = 1.2
        slow.install(document: makeDocument(lastEnd: 20, mediaDuration: 50), time: 19.5, playing: true, hostTime: 0)
        _ = slow.render(at: 0.55) // start the exit
        let slowFrame = slow.render(at: 0.87) // 0.32s in
        XCTAssertEqual(slowFrame.outro.visibility, .fadingOut)
        XCTAssertGreaterThan(slowFrame.contentOpacity, 0.9, "a long exit duration must keep the rows on screen")

        let quick = makeView()
        quick.configuration.motion.outroExitDuration = 0.25
        quick.install(document: makeDocument(lastEnd: 20, mediaDuration: 50), time: 19.5, playing: true, hostTime: 0)
        _ = quick.render(at: 0.55)
        let quickFrame = quick.render(at: 0.87)
        XCTAssertLessThan(quickFrame.contentOpacity, 0.1, "a short exit duration must leave the viewport quickly")
    }

    /// 2. Short outro (< minimumDuration) never hides lyrics.
    @MainActor
    func testShortOutroBelowMinimumDurationNeverHides() {
        let view = makeView()
        view.install(document: makeDocument(lastEnd: 20, mediaDuration: 26), time: 23, playing: true, hostTime: 0)
        let frame = view.render(at: 2.0) // media = 25 (outro = 6s < 10s)
        XCTAssertEqual(frame.outro.visibility, .visible)
        XCTAssertNil(frame.outro.outroRange)
        XCTAssertEqual(frame.contentOpacity, 1.0, accuracy: 0.001)
    }

    /// 3. Unknown mediaDuration (nil) never false-triggers outro hiding.
    @MainActor
    func testUnknownMediaDurationNeverTriggersOutro() {
        let view = makeView()
        view.install(document: makeDocument(lastEnd: 20, mediaDuration: nil), time: 30, playing: true, hostTime: 0)
        let frame = view.render(at: 2.0)
        XCTAssertEqual(frame.outro.visibility, .visible)
        XCTAssertEqual(frame.contentOpacity, 1.0, accuracy: 0.001)
    }

    /// 4. Open LRC final line (`end == nil`) never triggers outro hiding.
    @MainActor
    func testOpenFinalLineNeverTriggersOutro() {
        let view = makeView()
        view.install(document: makeDocument(lastEnd: nil, mediaDuration: 80), time: 40, playing: true, hostTime: 0)
        let frame = view.render(at: 2.0)
        XCTAssertEqual(frame.outro.visibility, .visible)
        XCTAssertNil(frame.outro.outroRange)
        XCTAssertEqual(frame.contentOpacity, 1.0, accuracy: 0.001)
    }

    /// 5. Repair-estimated final line (`isEndEstimated == true`) NEVER triggers outro hiding.
    @MainActor
    func testEstimatedEndTimeNeverTriggersOutro() {
        let view = makeView()
        view.install(document: makeDocument(lastEnd: 20, isEndEstimated: true, mediaDuration: 80), time: 30, playing: true, hostTime: 0)
        let frame = view.render(at: 2.0)
        XCTAssertEqual(frame.outro.visibility, .visible)
        XCTAssertNil(frame.outro.outroRange)
        XCTAssertEqual(frame.contentOpacity, 1.0, accuracy: 0.001)
    }

    /// 6. Host-supplied `setMediaDuration(_:)` takes priority over `document.mediaDuration` and does NOT reload layout.
    @MainActor
    func testHostMediaDurationTakesPriorityAndRecomputesWithoutReload() {
        let view = makeView()
        view.install(document: makeDocument(lastEnd: 20, mediaDuration: nil), time: 23, playing: true, hostTime: 0)
        let initial = view.render(at: 0)
        let layoutsBefore = initial.layoutCount
        XCTAssertEqual(initial.outro.visibility, .visible)

        // Host discovers real 60s track duration asynchronously.
        view.setMediaDuration(60.0)
        XCTAssertEqual(view.mediaDuration, 60.0)
        let fading = view.render(at: 0.1)
        XCTAssertEqual(fading.layoutCount, layoutsBefore, "setMediaDuration must not trigger text re-layout")
        XCTAssertEqual(fading.outro.visibility, .fadingOut)

        let hidden = view.render(at: 1.5)
        XCTAssertEqual(hidden.outro.visibility, .hidden)

        // Override with shorter duration (25s < 20 + 10): must recover smoothly over fade-in.
        view.setMediaDuration(25.0)
        _ = view.render(at: 2.5)
        let recovered = view.render(at: 2.8)
        XCTAssertEqual(recovered.outro.visibility, .visible)
        XCTAssertEqual(recovered.contentOpacity, 1.0, accuracy: 0.01)
    }

    /// 7. Background vocal extending past main line delays `reliableLyricEndTime`.
    @MainActor
    func testBackgroundVocalExtendsOutroStart() {
        let view = makeView()
        // Main ends at 20s, background vocal continues to 26s; mediaDuration = 50s -> outro starts at 26s.
        view.install(document: makeDocument(lastEnd: 20, backgroundEnd: 26, mediaDuration: 50), time: 23, playing: true, hostTime: 0)
        let duringBg = view.render(at: 0.5) // media = 23.5 < 26
        XCTAssertEqual(duringBg.outro.visibility, .visible)
        XCTAssertEqual(duringBg.outro.outroRange?.start ?? -1, 26.0, accuracy: 0.001)
    }

    /// 8. Visual advance / lead-in NEVER contaminates source-time outro qualification.
    @MainActor
    func testVisualAdvanceDoesNotContaminateOutroRange() {
        let view = makeView()
        view.configuration.behavior.timing.visualAdvance = 3.0
        view.configuration.behavior.timing.isLeadInEnabled = true
        view.install(document: makeDocument(lastEnd: 20, mediaDuration: 50), time: 18, playing: true, hostTime: 0)
        let frame = view.render(at: 0)
        XCTAssertEqual(frame.outro.outroRange?.start ?? -1, 20.0, accuracy: 0.001)
        XCTAssertEqual(frame.outro.outroRange?.end ?? -1, 50.0, accuracy: 0.001)
    }

    /// 9. Manual scroll during `.hidden` smoothly reveals (`.revealedByUser`), then re-hides after browse ends.
    @MainActor
    func testManualBrowseRevealsAndRehidesInOutro() {
        let view = makeView()
        view.configuration.behavior.interaction.browseResumeDelay = 2.0
        view.install(document: makeDocument(lastEnd: 20, mediaDuration: 60), time: 30, playing: true, hostTime: 0)
        let hidden = view.render(at: 0) // seek directly into hidden outro
        XCTAssertEqual(hidden.outro.visibility, .hidden)
        XCTAssertEqual(hidden.contentOpacity, 0.0, accuracy: 0.001)

        // User scrolls during hidden outro -> immediately reveals.
        view.scroll(by: -40, hostTime: 1.0)
        let revealed = view.render(at: 1.4)
        XCTAssertEqual(revealed.outro.visibility, .revealedByUser)
        XCTAssertEqual(revealed.contentOpacity, 1.0, accuracy: 0.05)

        // Explicit follow resumes following and re-hides because media is still past fadeStart.
        view.followCurrentLyrics()
        _ = view.render(at: 1.5)
        let rehidden = view.render(at: 3.0)
        XCTAssertEqual(rehidden.outro.visibility, .hidden)
        XCTAssertEqual(rehidden.contentOpacity, 0.0, accuracy: 0.001)
    }

    /// 10. Seek back before `fadeStart` recovers immediately; seek directly past `fadeEnd` hides with zero flash.
    @MainActor
    func testSeekBackRecoversAndSeekIntoOutroHidesWithoutFlash() {
        let view = makeView()
        view.install(document: makeDocument(lastEnd: 20, mediaDuration: 60), time: 35, playing: true, hostTime: 0)
        let directHidden = view.render(at: 0)
        XCTAssertEqual(directHidden.outro.visibility, .hidden)
        XCTAssertEqual(directHidden.contentOpacity, 0.0, accuracy: 0.001)

        view.synchronize(time: 10, playing: true, seek: true, hostTime: 1.0)
        _ = view.render(at: 1.0)
        let recovered = view.render(at: 1.4)
        XCTAssertEqual(recovered.outro.visibility, .visible)
        XCTAssertEqual(recovered.contentOpacity, 1.0, accuracy: 0.001)

        view.synchronize(time: 40, playing: true, seek: true, hostTime: 2.0)
        let reHidden = view.render(at: 2.0)
        XCTAssertEqual(reHidden.outro.visibility, .hidden)
        XCTAssertEqual(reHidden.contentOpacity, 0.0, accuracy: 0.001)
    }

    /// 11. Live toggling `behavior.outro.autoHide = false` smoothly restores visibility without reloading.
    @MainActor
    func testLiveDisablingAutoHideRestoresVisibility() {
        let view = makeView()
        view.install(document: makeDocument(lastEnd: 20, mediaDuration: 60), time: 35, playing: true, hostTime: 0)
        XCTAssertEqual(view.render(at: 0).outro.visibility, .hidden)

        view.configuration.behavior.outro.autoHide = false
        _ = view.render(at: 0.1)
        let restored = view.render(at: 0.6)
        XCTAssertEqual(restored.outro.visibility, .visible)
        XCTAssertEqual(restored.contentOpacity, 1.0, accuracy: 0.001)
    }

    /// 12. Track replacement (`install`) and `clear()` completely reset outro state.
    @MainActor
    func testTrackChangeAndClearResetOutroState() {
        let view = makeView()
        view.install(document: makeDocument(lastEnd: 20, mediaDuration: 60), time: 35, playing: true, hostTime: 0)
        XCTAssertEqual(view.render(at: 0).outro.visibility, .hidden)

        // Switch to a new track at t = 0: must be visible immediately.
        view.install(document: makeDocument(lastEnd: 20, mediaDuration: 60), time: 0, playing: true, hostTime: 1.0)
        let fresh = view.render(at: 1.0)
        XCTAssertEqual(fresh.outro.visibility, .visible)
        XCTAssertEqual(fresh.contentOpacity, 1.0, accuracy: 0.001)

        view.clear(time: 0, playing: false, hostTime: 2.0)
        XCTAssertEqual(view.outroState.phase, .empty)
        XCTAssertEqual(view.outroState.visibility, .visible)
    }
}
