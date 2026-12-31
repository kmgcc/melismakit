import CoreGraphics
import Foundation
import XCTest
@testable import MelismaKit

final class LowPowerAndReduceMotionTests: XCTestCase {
    private func makeDocument() -> LyricsDocument {
        LyricsDocument(groups: [
            LyricGroup(main: LyricLine(range: .init(0, 4), words: [
                LyricWord(text: "Soooo", range: .init(0, 4)),
            ], isWordTimed: true)),
            LyricGroup(main: LyricLine(range: .init(4, 8), words: [
                LyricWord(text: "Second", range: .init(4, 6)),
                LyricWord(text: "line", range: .init(6, 8)),
            ], isWordTimed: true)),
            LyricGroup(main: LyricLine(range: .init(8, 12), words: [
                LyricWord(text: "Third", range: .init(8, 10)),
                LyricWord(text: "line", range: .init(10, 12)),
            ], isWordTimed: true)),
        ])
    }

    func testLowPowerBehaviorDefaultsAndCodableBackwardCompatibility() throws {
        let defaults = LyricsLowPowerBehavior.automatic
        XCTAssertTrue(defaults.isEnabled)
        XCTAssertTrue(defaults.disablesBlur)
        XCTAssertTrue(defaults.disablesGlow)
        XCTAssertEqual(defaults.fpsCap, 60)
        XCTAssertFalse(LyricsLowPowerBehavior.disabled.isEnabled)

        // Legacy Performance JSON without `lowPowerMode` decodes with automatic defaults.
        let legacyPerf = #"{"cacheBudgetBytes":6291456,"overscan":100,"renderScale":1.0,"fpsCap":0}"#
        let decodedPerf = try JSONDecoder().decode(LyricsConfiguration.Performance.self, from: Data(legacyPerf.utf8))
        XCTAssertEqual(decodedPerf.lowPowerMode, .automatic)

        // Legacy Motion JSON without `reduceMotionFadeDuration` decodes with 0.30 default.
        let encodedMotion = try JSONEncoder().encode(LyricsConfiguration.Motion())
        var motionDict = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedMotion) as? [String: Any])
        motionDict.removeValue(forKey: "reduceMotionFadeDuration")
        let legacyMotionData = try JSONSerialization.data(withJSONObject: motionDict)
        let decodedMotion = try JSONDecoder().decode(LyricsConfiguration.Motion.self, from: legacyMotionData)
        XCTAssertEqual(decodedMotion.reduceMotionFadeDuration, 0.30, accuracy: 0.0001)

        // Custom Low Power config including `fpsCap == nil` round-trips cleanly.
        let custom = LyricsLowPowerBehavior(isEnabled: true, disablesBlur: false, disablesGlow: true, fpsCap: nil)
        let roundTripped = try JSONDecoder().decode(LyricsLowPowerBehavior.self, from: try JSONEncoder().encode(custom))
        XCTAssertEqual(roundTripped, custom)
        XCTAssertNil(roundTripped.fpsCap)
    }

    @MainActor
    func testLowPowerModeDisablesBlurGlowAndCapsFPSWithoutMutatingConfiguration() {
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.effects.isBlurEnabled = true
        view.configuration.effects.isGlowEnabled = true
        view.configuration.performance.fpsCap = 0
        view.install(document: makeDocument(), time: 1.8, playing: true, hostTime: 0)
        view.finishLayout(at: 0)

        // Normal power mode: blur, glow and uncapped FPS are active.
        view.render(at: 0.5)
        XCTAssertFalse(view.blurredGroupIndices.isEmpty)
        XCTAssertGreaterThan(view.shadowGlowGlyphCount, 0)
        XCTAssertEqual(view.effectiveFPSCap, 0)

        // Enter Low Power Mode: blur and glow drop, FPS caps at 60, authored config stays intact.
        view.lowPowerModeOverride = true
        view.render(at: 0.6)
        view.render(at: 1.4)
        XCTAssertTrue(view.blurredGroupIndices.isEmpty)
        XCTAssertEqual(view.shadowGlowGlyphCount, 0)
        XCTAssertEqual(view.effectiveFPSCap, 60)
        XCTAssertTrue(view.configuration.effects.isBlurEnabled)
        XCTAssertTrue(view.configuration.effects.isGlowEnabled)
        XCTAssertEqual(view.configuration.performance.fpsCap, 0)

        // Exit Low Power Mode: blur, glow and uncapped FPS restore automatically.
        view.lowPowerModeOverride = false
        view.synchronize(time: 1.8, playing: true, seek: true, hostTime: 1.5)
        view.render(at: 1.5)
        view.render(at: 2.3)
        XCTAssertFalse(view.blurredGroupIndices.isEmpty)
        XCTAssertGreaterThan(view.shadowGlowGlyphCount, 0)
        XCTAssertEqual(view.effectiveFPSCap, 0)
    }

    @MainActor
    func testLowPowerModeParametersAreIndividuallyConfigurable() {
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.lowPowerModeOverride = true
        view.install(document: makeDocument(), time: 1.8, playing: true, hostTime: 0)
        view.finishLayout(at: 0)

        // Keep blur on, disable glow, custom 30 Hz cap.
        view.configuration.performance.lowPowerMode = LyricsLowPowerBehavior(
            isEnabled: true,
            disablesBlur: false,
            disablesGlow: true,
            fpsCap: 30
        )
        view.render(at: 0.1)
        view.render(at: 0.8)
        XCTAssertFalse(view.blurredGroupIndices.isEmpty)
        XCTAssertEqual(view.shadowGlowGlyphCount, 0)
        XCTAssertEqual(view.effectiveFPSCap, 30)

        // Keep glow on, disable blur, leave FPS uncapped (`nil`).
        view.configuration.performance.lowPowerMode = LyricsLowPowerBehavior(
            isEnabled: true,
            disablesBlur: true,
            disablesGlow: false,
            fpsCap: nil
        )
        view.synchronize(time: 1.8, playing: true, seek: true, hostTime: 1.0)
        view.render(at: 1.0)
        view.render(at: 1.8)
        XCTAssertTrue(view.blurredGroupIndices.isEmpty)
        XCTAssertGreaterThan(view.shadowGlowGlyphCount, 0)
        XCTAssertEqual(view.effectiveFPSCap, 0)

        // Stricter host fpsCap wins; looser host fpsCap is clamped to lowPowerMode.fpsCap.
        view.configuration.performance.lowPowerMode = .automatic
        view.configuration.performance.fpsCap = 45
        XCTAssertEqual(view.effectiveFPSCap, 45)
        view.configuration.performance.fpsCap = 120
        XCTAssertEqual(view.effectiveFPSCap, 60)

        // `.disabled` turns off all automatic Low Power Mode adjustments.
        view.configuration.performance.lowPowerMode = .disabled
        view.configuration.performance.fpsCap = 120
        view.synchronize(time: 1.8, playing: true, seek: true, hostTime: 2.0)
        view.render(at: 2.0)
        view.render(at: 2.8)
        XCTAssertFalse(view.blurredGroupIndices.isEmpty)
        XCTAssertGreaterThan(view.shadowGlowGlyphCount, 0)
        XCTAssertEqual(view.effectiveFPSCap, 120)
    }

    @MainActor
    func testReduceMotionLineSwitchCrossDissolvesInsteadOfHardCutting() {
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
        view.reduceMotionOverride = true
        view.lowPowerModeOverride = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.appearance.contentOpacity = 0.8
        view.configuration.motion.reduceMotionFadeDuration = 0.30
        view.install(document: makeDocument(), time: 0.5, playing: true, hostTime: 0)
        view.finishLayout(at: 0)

        let baseline = view.render(at: 0.5)
        let yBefore = baseline.groups[0].y
        XCTAssertEqual(baseline.contentOpacity, 0.8, accuracy: 0.001)

        // Focus advances from line 0 to line 1 at host time 3.5 (media time 4.0).
        let transitionStart = view.render(at: 3.5)
        XCTAssertEqual(transitionStart.groups[0].y, yBefore, accuracy: 0.01, "Fade-out must hold old layout instead of hard-cutting")
        XCTAssertEqual(transitionStart.contentOpacity, 0.8, accuracy: 0.001)

        // Mid fade-out (elapsed = 0.075 < 0.15): opacity decreases while layout remains stationary.
        let midOut = view.render(at: 3.575)
        XCTAssertLessThan(midOut.contentOpacity, 0.75)
        XCTAssertGreaterThan(midOut.contentOpacity, 0.01)
        XCTAssertEqual(midOut.groups[0].y, yBefore, accuracy: 0.01)

        // Midpoint (elapsed = 0.15): opacity reaches 0 and layout snaps cleanly to the new line.
        let midpoint = view.render(at: 3.65)
        XCTAssertEqual(midpoint.contentOpacity, 0.0, accuracy: 0.001)
        let yAfter = midpoint.groups[0].y
        XCTAssertLessThan(yAfter, yBefore - 10, "Layout must snap to the new focus row at opacity 0")

        // Mid fade-in (elapsed = 0.225): opacity rises back toward 0.8 while rows stay stationary.
        let midIn = view.render(at: 3.725)
        XCTAssertGreaterThan(midIn.contentOpacity, 0.05)
        XCTAssertLessThan(midIn.contentOpacity, 0.79)
        XCTAssertEqual(midIn.groups[0].y, yAfter, accuracy: 0.01)

        // Completed (elapsed = 0.30): full content opacity restored at new position.
        let settled = view.render(at: 3.80)
        XCTAssertEqual(settled.contentOpacity, 0.8, accuracy: 0.001)
        XCTAssertEqual(settled.groups[0].y, yAfter, accuracy: 0.01)
    }

    @MainActor
    func testReduceMotionFadeDurationZeroSwitchesImmediately() {
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
        view.reduceMotionOverride = true
        view.lowPowerModeOverride = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.motion.reduceMotionFadeDuration = 0
        view.install(document: makeDocument(), time: 0.5, playing: true, hostTime: 0)
        view.finishLayout(at: 0)

        let before = view.render(at: 0.5)
        let after = view.render(at: 3.5)
        XCTAssertLessThan(after.groups[0].y, before.groups[0].y - 10)
        XCTAssertEqual(after.contentOpacity, view.configuration.appearance.contentOpacity, accuracy: 0.001)
    }

    @MainActor
    func testReduceMotionImmediateSeekSkipsFadeWhileCascadeSeekFades() {
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
        view.reduceMotionOverride = true
        view.lowPowerModeOverride = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.motion.reduceMotionFadeDuration = 0.30
        view.install(document: makeDocument(), time: 0.5, playing: true, hostTime: 0)
        view.finishLayout(at: 0)

        let startFrame = view.render(at: 0.5)

        // Immediate seek snaps without fading.
        view.synchronize(time: 4.5, playing: true, seek: true, motion: .immediate, hostTime: 1.0)
        let immediate = view.render(at: 1.0)
        XCTAssertLessThan(immediate.groups[0].y, startFrame.groups[0].y - 10)
        XCTAssertEqual(immediate.contentOpacity, 0.8, accuracy: 0.001)

        // Cascade seek (e.g. tapping a row) cross-dissolves smoothly under Reduce Motion.
        let beforeCascadeY = immediate.groups[0].y
        view.synchronize(time: 8.5, playing: true, seek: true, motion: .cascade, hostTime: 2.0)
        let cascadeStart = view.render(at: 2.0)
        XCTAssertEqual(cascadeStart.groups[0].y, beforeCascadeY, accuracy: 0.01)
        let cascadeMid = view.render(at: 2.15)
        XCTAssertEqual(cascadeMid.contentOpacity, 0.0, accuracy: 0.001)
        XCTAssertLessThan(cascadeMid.groups[0].y, beforeCascadeY - 10)
        let cascadeEnd = view.render(at: 2.30)
        XCTAssertEqual(cascadeEnd.contentOpacity, 0.8, accuracy: 0.001)
    }

    @MainActor
    func testReduceMotionRapidConsecutiveSwitchesReverseSmoothly() {
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
        view.reduceMotionOverride = true
        view.lowPowerModeOverride = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.motion.reduceMotionFadeDuration = 0.40
        view.install(document: makeDocument(), time: 0.5, playing: true, hostTime: 0)
        view.finishLayout(at: 0)

        _ = view.render(at: 0.5)
        // Line 0 -> Line 1 at t = 3.5; midpoint is 3.70.
        _ = view.render(at: 3.5)
        let mid1 = view.render(at: 3.70)
        XCTAssertEqual(mid1.contentOpacity, 0.0, accuracy: 0.001)
        let yLine1 = mid1.groups[0].y

        // Partway through fade-in at t = 3.80, jump to line 2 via cascade.
        let partialIn = view.render(at: 3.80)
        XCTAssertGreaterThan(partialIn.contentOpacity, 0.1)
        view.synchronize(time: 8.5, playing: true, seek: true, motion: .cascade, hostTime: 3.80)
        let reversed = view.render(at: 3.80)
        // Must not jump back to full opacity or hard-cut to line 2 immediately.
        XCTAssertEqual(reversed.contentOpacity, partialIn.contentOpacity, accuracy: 0.0001)
        XCTAssertEqual(reversed.groups[0].y, yLine1, accuracy: 0.01)

        // After the full dissolve completes, settles cleanly at line 2 with full opacity.
        let settled = view.render(at: 4.30)
        XCTAssertEqual(settled.contentOpacity, 0.8, accuracy: 0.001)
        XCTAssertLessThan(settled.groups[0].y, yLine1 - 10)
    }
    @MainActor
    func testReducedInterludeHoldsActualRowPositionsUntilTheMidpoint() throws {
        // The new marker takes up a slot between two rows, so holding just the old
        // origin would displace row 1 even while the outgoing layout is fully visible.
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 393, height: 700))
        view.reduceMotionOverride = true
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.behavior.timing.preservesCompletedParallelHighlight = false
        view.configuration.layout.focusAnchor = .top
        view.configuration.motion.focusesInterludeSlot = true
        view.configuration.motion.compactsInterludeSlot = false
        view.configuration.motion.reduceMotionFadeDuration = 0.30
        let document = LyricsDocument(groups: [
            LyricGroup(main: LyricLine(range: .init(0, 2), text: "A row before an instrumental break")),
            LyricGroup(main: LyricLine(range: .init(9, 12), text: "Next row")),
        ])
        view.install(document: document, time: 0.5, playing: true, hostTime: 0)
        view.finishLayout(at: 0)
        let before = view.render(at: 0.5)
        let hold = view.render(at: 4.0)
        XCTAssertNotNil(hold.interlude)
        for index in before.groups.indices {
            XCTAssertEqual(hold.groups[index].y, before.groups[index].y, accuracy: 0.001)
        }
        let switched = view.render(at: 4.15)
        XCTAssertEqual(switched.contentOpacity, 0, accuracy: 0.001)
        XCTAssertLessThan(switched.groups[0].y, before.groups[0].y - 1)
    }

    @MainActor
    func testBrowsingAndDocumentReplacementDoNotInheritAHiddenTransition() {
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 400, height: 320))
        view.reduceMotionOverride = true
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.install(document: makeDocument(), time: 0.5, playing: true, hostTime: 0)
        view.finishLayout(at: 0)
        _ = view.render(at: 3.5)
        XCTAssertLessThan(view.render(at: 3.60).contentOpacity, view.configuration.appearance.contentOpacity)
        view.scroll(by: 40, hostTime: 3.6)
        XCTAssertEqual(view.render(at: 3.6).contentOpacity, view.configuration.appearance.contentOpacity, accuracy: 0.001)
        view.install(document: makeDocument(), time: 8.5, playing: true, hostTime: 3.7)
        view.finishLayout(at: 3.7)
        XCTAssertEqual(view.render(at: 3.7).contentOpacity, view.configuration.appearance.contentOpacity, accuracy: 0.001)
    }

}
