import XCTest
@testable import MelismaKit

final class TimingPolicyTests: XCTestCase {
    func testOldTimingOffsetsMergeOnceAndOnlyTrackOffsetIsExported() throws {
        typealias Timing = LyricsConfiguration.TimingBehavior
        let data = try JSONEncoder().encode(Timing())
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields.removeValue(forKey: "highlightAdvance")
        for (track, advance, expected) in [(0.3, 0.1, 0.2), (0, 0.2, -0.2), (21, 6, 15), (-20, 2, -20)] {
            fields["trackOffset"] = track
            fields["visualAdvance"] = advance
            let oldData = try JSONSerialization.data(withJSONObject: fields)
            let timing = try JSONDecoder().decode(Timing.self, from: oldData)
            XCTAssertEqual(timing.trackOffset, expected, accuracy: 1e-9)
            XCTAssertEqual(timing.highlightAdvance, 0)
            let exported = try JSONEncoder().encode(timing)
            let result = try XCTUnwrap(JSONSerialization.jsonObject(with: exported) as? [String: Any])
            XCTAssertNil(result["visualAdvance"])
            XCTAssertEqual(try JSONDecoder().decode(Timing.self, from: exported), timing)
        }
    }

    func testCurrentPlayerAppliesVisualOffsetLeadInNearGapAndCapsPreviousLine() {
        let first = LyricLine(
            sourceID: "first",
            range: .init(1, 3),
            words: [LyricWord(sourceID: "first-word", text: "First", range: .init(1, 3))],
            isWordTimed: true
        )
        let second = LyricLine(
            sourceID: "second",
            range: .init(3.1, 5),
            words: [LyricWord(sourceID: "second-word", text: "Second", range: .init(3.1, 5))],
            isWordTimed: true
        )
        let document = LyricsDocument(
            groups: [
                LyricGroup(main: first),
                LyricGroup(main: second)
            ],
            title: "timing",
            mediaDuration: 5,
            diagnostics: []
        )
        var configuration = LyricsConfiguration()
        configuration.behavior.timing.trackOffset = 0.1
        configuration.behavior.timing.leadIn = 0.6
        configuration.behavior.timing.nearSwitchGap = 0.16

        let prepared = TimingPolicy.prepare(document, configuration)
        XCTAssertEqual(prepared[0].range.start, 0.1, accuracy: 0.0001)
        // The near-switch line starts 600 ms early and caps the previous line
        // at the same visual boundary instead of manufacturing a new overlap.
        XCTAssertEqual(prepared[1].range.start, 2.6, accuracy: 0.0001)
        XCTAssertEqual(prepared[0].range.resolvedEnd, 2.6, accuracy: 0.0001)
        XCTAssertEqual(prepared[1].main.words[0].range.start, 2.94, accuracy: 0.0001)
    }

    func testDisabledPolicyStillAppliesExplicitVisualOffset() {
        let line = LyricLine(
            sourceID: "line",
            range: .init(2, 4),
            words: [LyricWord(sourceID: "word", text: "Line", range: .init(2, 4))]
        )
        let document = LyricsDocument(
            groups: [LyricGroup(main: line)],
            title: "timing",
            mediaDuration: 4,
            diagnostics: []
        )
        var configuration = LyricsConfiguration()
        configuration.behavior.timing.isLeadInEnabled = false
        configuration.behavior.timing.trackOffset = 0.5
        let prepared = TimingPolicy.prepare(document, configuration)
        // The explicit track correction is presentation state; the
        // `enabled` switch only disables lead-in/near-switch preprocessing.
        XCTAssertEqual(prepared[0].range, .init(2.5, 4.5))
        XCTAssertEqual(prepared[0].main.words[0].range, .init(2.5, 4.5))
    }

    func testTrackOffsetKeepsTheDocumentedTwentySecondBound() {
        let line = LyricLine(
            sourceID: "line",
            range: .init(30, 32),
            words: [LyricWord(sourceID: "word", text: "Line", range: .init(30, 32))]
        )
        let document = LyricsDocument(
            groups: [LyricGroup(main: line)],
            title: "timing",
            mediaDuration: 32,
            diagnostics: []
        )
        var configuration = LyricsConfiguration()
        configuration.behavior.timing.trackOffset = 20
        let prepared = TimingPolicy.prepare(document, configuration)
        // The first line also receives the normal one-second lead-in cap;
        // the important part is that the 20-second offset survives (a
        // legacy ±15-second clamp would produce 45 seconds here).
        XCTAssertEqual(prepared[0].range, .init(49, 52))
    }

    func testCanonicalAdjacentSampleKeepsLeadInWithoutManufacturingOverlap() {
        // The documented AMLL regression has an ordinary preceding line, then
        // L5/L6 with touching authored ranges.  L5 receives the fallback
        // one-second lead but is bounded by L4's end; L6 receives the near
        // switch lead and clips L5 at its final visual start.
        func line(_ id: String, _ start: Double, _ end: Double) -> LyricLine {
            LyricLine(
                sourceID: id,
                range: .init(start, end),
                words: [LyricWord(sourceID: id + "-word", text: id, range: .init(start, end))],
                isWordTimed: true
            )
        }
        let document = LyricsDocument(
            groups: [
                LyricGroup(main: line("L4", 30, 33.119)),
                LyricGroup(main: line("L5", 33.469, 33.877)),
                LyricGroup(main: line("L6", 33.877, 35.504))
            ],
            title: "sample",
            mediaDuration: 36,
            diagnostics: []
        )
        var configuration = LyricsConfiguration()
        configuration.behavior.timing.leadIn = 0.6
        configuration.behavior.timing.nearSwitchGap = 0.16
        configuration.behavior.timing.bridgeShortGap = 0

        let prepared = TimingPolicy.prepare(document, configuration)
        XCTAssertEqual(prepared[1].range.start, 33.119, accuracy: 0.0001)
        XCTAssertEqual(prepared[1].range.resolvedEnd, 33.277, accuracy: 0.0001)
        XCTAssertEqual(prepared[2].range.start, 33.277, accuracy: 0.0001)
        XCTAssertEqual(prepared[1].range.resolvedEnd, prepared[2].range.start, accuracy: 0.0001)
    }

    func testBackingTailFillsOnlyItsAuthoredRestWithoutGapBridging() {
        func line(_ start: Double, _ end: Double, backing: Bool = false) -> LyricLine {
            LyricLine(range: .init(start, end), words: [LyricWord(text: "Voice", range: .init(start, end))], isBackground: backing)
        }
        let doc = LyricsDocument(groups: [
            LyricGroup(main: line(0, 2), background: line(1, 3, backing: true)),
            LyricGroup(main: line(5, 6), background: line(5, 9, backing: true)),
            LyricGroup(main: line(8, 10))
        ])
        var config = LyricsConfiguration()
        config.behavior.timing.isLeadInEnabled = false
        config.behavior.timing.bridgeShortGap = 0
        let prepared = TimingPolicy.prepare(doc, config)
        XCTAssertEqual(prepared[0].range.end, 3)
        XCTAssertEqual(prepared[0].background?.range.end, 3)
        XCTAssertEqual(prepared[1].range.end, 8)
        XCTAssertEqual(prepared[1].background?.range.end, 8)
        XCTAssertEqual(doc.groups[1].background?.range.end, 9)
    }

    func testBackgroundIsSkippedWhenFindingPreviousMainForNearSwitch() {
        let main = LyricLine(
            sourceID: "main",
            range: .init(0, 3),
            words: [LyricWord(sourceID: "main-word", text: "main", range: .init(0, 3))],
            isWordTimed: true
        )
        var background = LyricLine(
            sourceID: "background",
            range: .init(0.4, 2.8),
            words: [LyricWord(sourceID: "background-word", text: "background", range: .init(0.4, 2.8))],
            isWordTimed: true,
            isBackground: true
        )
        background.isBackground = true
        let next = LyricLine(
            sourceID: "next",
            range: .init(3.1, 5),
            words: [LyricWord(sourceID: "next-word", text: "next", range: .init(3.1, 5))],
            isWordTimed: true
        )
        let document = LyricsDocument(
            groups: [
                LyricGroup(main: main, background: background),
                LyricGroup(main: next)
            ],
            title: "background",
            mediaDuration: 5,
            diagnostics: []
        )
        var configuration = LyricsConfiguration()
        configuration.behavior.timing.leadIn = 0.6
        configuration.behavior.timing.nearSwitchGap = 0.16
        configuration.behavior.timing.bridgeShortGap = 0

        let prepared = TimingPolicy.prepare(document, configuration)
        // The 0.1-second gap is measured from the preceding main end (3.0),
        // not from the attached background's authored end (2.8).
        XCTAssertEqual(prepared[1].range.start, 2.5, accuracy: 0.0001)
        XCTAssertEqual(prepared[0].range.resolvedEnd, 2.5, accuracy: 0.0001)
        XCTAssertEqual(prepared[0].background?.range.end ?? .nan, 2.5, accuracy: 0.0001)
    }

    func testEarlyWordLeadUsesMillisecondFloorInNativeSeconds() {
        let first = LyricLine(
            sourceID: "first",
            range: .init(0, 0.8),
            words: [LyricWord(sourceID: "first-word", text: "first", range: .init(0, 0.8))],
            isWordTimed: true
        )
        let second = LyricLine(
            sourceID: "second",
            range: .init(1, 1.4),
            words: [
                LyricWord(sourceID: "second-a", text: "a", range: .init(1, 1.05)),
                LyricWord(sourceID: "second-b", text: "b", range: .init(1.05, 1.4))
            ],
            isWordTimed: true
        )
        let document = LyricsDocument(
            groups: [LyricGroup(main: first), LyricGroup(main: second)],
            title: "subsecond-front-words",
            mediaDuration: 2,
            diagnostics: []
        )
        var configuration = LyricsConfiguration()
        configuration.behavior.timing.leadIn = 0.6
        configuration.behavior.timing.nearSwitchGap = 0.16
        configuration.behavior.timing.bridgeShortGap = 0

        let prepared = TimingPolicy.prepare(document, configuration)
        let words = prepared[1].main.words

        // The 180 ms lead is distributed across the authored 400 ms front
        // segment.  A one-second floor would incorrectly produce 879 ms here
        // instead of the AMLL-equivalent 892.5 ms boundary.
        XCTAssertEqual(words[0].range.start, 0.82, accuracy: 0.0001)
        XCTAssertEqual(words[0].range.resolvedEnd, 0.8925, accuracy: 0.0001)
        XCTAssertEqual(words[1].range.start, 0.8925, accuracy: 0.0001)
        XCTAssertEqual(words[1].range.resolvedEnd, 1.4, accuracy: 0.0001)
    }

    func testBridgeShortGapClosesBriefInterLinePausesWithoutTouchingWordsOrLongGaps() {
        let line0 = LyricLine(
            sourceID: "l0",
            range: .init(1.0, 3.2),
            words: [LyricWord(sourceID: "w0", text: "First", range: .init(1.0, 3.2))],
            isWordTimed: true
        )
        // 0.8s gap -> should be bridged (<= 2.0s)
        let line1 = LyricLine(
            sourceID: "l1",
            range: .init(4.0, 6.5),
            words: [LyricWord(sourceID: "w1", text: "Second", range: .init(4.0, 6.5))],
            isWordTimed: true
        )
        // 3.0s gap -> should NOT be bridged (> 2.0s)
        let line2 = LyricLine(
            sourceID: "l2",
            range: .init(9.5, 11.0),
            words: [LyricWord(sourceID: "w2", text: "Third", range: .init(9.5, 11.0))],
            isWordTimed: true
        )
        // 5.0s interlude gap -> must remain open even if maxGap > 4.0
        let line3 = LyricLine(
            sourceID: "l3",
            range: .init(16.0, 18.0),
            words: [LyricWord(sourceID: "w3", text: "Fourth", range: .init(16.0, 18.0))],
            isWordTimed: true
        )
        let document = LyricsDocument(
            groups: [line0, line1, line2, line3].map { LyricGroup(main: $0) },
            title: "bridge-short-gap",
            mediaDuration: 20,
            diagnostics: []
        )
        var configuration = LyricsConfiguration()
        configuration.behavior.timing.isLeadInEnabled = false
        configuration.behavior.timing.bridgeShortGap = 2.0

        let prepared = TimingPolicy.prepare(document, configuration)
        XCTAssertEqual(prepared[0].main.range.resolvedEnd, 4.0, accuracy: 0.0001)
        // Word range stays untouched so karaoke highlight timing is unchanged.
        XCTAssertEqual(prepared[0].main.words[0].range.resolvedEnd, 3.2, accuracy: 0.0001)
        // Long pause (> 2.0s) and interlude (>= 4.0s) remain untouched.
        XCTAssertEqual(prepared[1].main.range.resolvedEnd, 6.5, accuracy: 0.0001)
        XCTAssertEqual(prepared[2].main.range.resolvedEnd, 11.0, accuracy: 0.0001)
        // Seamless single-frame handoff across the bridged gap.
        var timeline = LyricsTimeline(
            bounds: prepared.map(\.range),
            advanceStrategy: configuration.behavior.timing.advanceStrategy,
            preserveParallelHighlight: false
        )
        let duringGap = timeline.update(3.6)
        XCTAssertEqual(duringGap.playing, [0])
        XCTAssertEqual(duringGap.focus, 0)
        let atNextStart = timeline.update(4.0)
        XCTAssertEqual(atNextStart.playing, [1])
        XCTAssertEqual(atNextStart.focus, 1)
        // Interlude between line2 (11.0) and line3 (16.0) is preserved.
        XCTAssertFalse(timeline.interludes.isEmpty)
    }
}
