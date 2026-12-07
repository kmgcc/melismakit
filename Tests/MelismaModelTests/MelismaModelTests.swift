import XCTest
import MelismaModel

final class MelismaModelTests: XCTestCase {
    func testLyricRangeThreeStateSemantics() {
        let open = LyricRange(start: 12.0, end: nil)
        XCTAssertTrue(open.isOpen)
        XCTAssertFalse(open.isClosed)
        XCTAssertFalse(open.isZeroDuration)
        XCTAssertFalse(open.isMalformed)
        XCTAssertTrue(open.isValid)
        XCTAssertNil(open.duration)
        XCTAssertFalse(open.contains(12.0))

        let zero = LyricRange(start: 12.0, end: 12.0)
        XCTAssertFalse(zero.isOpen)
        XCTAssertTrue(zero.isClosed)
        XCTAssertTrue(zero.isZeroDuration)
        XCTAssertFalse(zero.isMalformed)
        XCTAssertEqual(zero.duration, 0)
        XCTAssertFalse(zero.contains(12.0))

        let closed = LyricRange(start: 12.0, end: 15.5)
        XCTAssertFalse(closed.isOpen)
        XCTAssertTrue(closed.isClosed)
        XCTAssertFalse(closed.isZeroDuration)
        XCTAssertEqual(closed.duration ?? -1, 3.5, accuracy: 0.0001)
        XCTAssertTrue(closed.contains(12.0))
        XCTAssertTrue(closed.contains(15.49))
        XCTAssertFalse(closed.contains(15.5))

        let inverted = LyricRange(start: 15.0, end: 12.0)
        XCTAssertTrue(inverted.isMalformed)
        XCTAssertFalse(inverted.isValid)
        XCTAssertFalse(inverted.isOpen)
        XCTAssertFalse(inverted.isClosed)
        XCTAssertNil(inverted.duration)

        XCTAssertTrue(LyricRange(start: -1, end: 2).isMalformed)
        XCTAssertTrue(LyricRange(start: .nan, end: 2).isMalformed)
        XCTAssertTrue(LyricRange(start: 1, end: .infinity).isMalformed)
    }

    func testLyricTextLayerSingleSourceOfTruth() {
        let plain = LyricTextLayer(language: "zh-Hans", text: "你好世界")
        XCTAssertEqual(plain.text, "你好世界")
        XCTAssertTrue(plain.words.isEmpty)
        XCTAssertFalse(plain.isWordTimed)

        let timed = LyricTextLayer(language: "ja-Latn", words: [
            LyricWord(text: "ka", range: LyricRange(1, 1.5)),
            LyricWord(text: "ze", range: LyricRange(1.5, 2.0)),
        ])
        XCTAssertEqual(timed.text, "kaze")
        XCTAssertEqual(timed.words.count, 2)
        XCTAssertTrue(timed.isWordTimed)
    }

    func testReliableLyricEndTimeRespectsOpenEstimatedAndBackingVocals() {
        // Normal closed document with later backing vocal
        let mainLast = LyricLine(range: LyricRange(200, 210), text: "Main end")
        let bgLast = LyricLine(range: LyricRange(205, 216), text: "Backing echo", isBackground: true)
        let closedDoc = LyricsDocument(
            groups: [LyricGroup(main: mainLast, background: bgLast)],
            mediaDuration: 260
        )
        XCTAssertEqual(closedDoc.mediaDuration, 260)
        XCTAssertEqual(closedDoc.lastKnownLyricTime, 216)
        XCTAssertEqual(closedDoc.reliableLyricEndTime, 216)

        // Open last line must NOT report a reliable end time
        let openLast = LyricLine(range: LyricRange(start: 200, end: nil), text: "Unclosed LRC line")
        let openDoc = LyricsDocument(
            groups: [
                LyricGroup(main: LyricLine(range: LyricRange(10, 20), text: "First")),
                LyricGroup(main: openLast),
            ],
            mediaDuration: 260
        )
        XCTAssertEqual(openDoc.lastKnownLyricTime, 200)
        XCTAssertNil(openDoc.reliableLyricEndTime)

        // Repair-estimated last line must NOT report a reliable end time
        let estimatedLast = LyricLine(range: LyricRange(200, 205), text: "Estimated end", isEndEstimated: true)
        let estimatedDoc = LyricsDocument(
            groups: [
                LyricGroup(main: LyricLine(range: LyricRange(10, 20), text: "First")),
                LyricGroup(main: estimatedLast),
            ],
            mediaDuration: 260
        )
        XCTAssertEqual(estimatedDoc.lastKnownLyricTime, 205)
        XCTAssertNil(estimatedDoc.reliableLyricEndTime)

        // Earlier estimated line followed by explicitly authored closed final line IS reliable
        let mixedDoc = LyricsDocument(
            groups: [
                LyricGroup(main: LyricLine(range: LyricRange(10, 20), text: "Estimated mid", isEndEstimated: true)),
                LyricGroup(main: LyricLine(range: LyricRange(200, 214), text: "Explicit close", isEndEstimated: false)),
            ],
            mediaDuration: 260
        )
        XCTAssertEqual(mixedDoc.reliableLyricEndTime, 214)
    }

    func testResolvedTitlePrecedenceAndCodableHashableRoundTrip() throws {
        let doc = LyricsDocument(
            groups: [
                LyricGroup(main: LyricLine(
                    sourceID: "L1",
                    range: LyricRange(1, 4),
                    words: [
                        LyricWord(text: "Hel", range: LyricRange(1, 2)),
                        LyricWord(text: "lo", range: LyricRange(2, 4)),
                    ],
                    translations: [LyricTextLayer(language: "zh-Hans", text: "你好")],
                    isWordTimed: true
                )),
                LyricGroup(main: LyricLine(range: LyricRange(5, 8), text: "Line timed row")),
            ],
            title: "Explicit Title",
            mediaDuration: 180,
            declaredTimingMode: .word,
            metadata: [
                LyricsMetadataKey.title: ["Metadata Title"],
                "musicName": ["AMLL Music Name"],
                "customKey": ["v1", "v2"],
            ],
            diagnostics: [
                LyricsDiagnostic(severity: .info, code: "test.info", message: "ok", groupIndex: 0)
            ]
        )

        XCTAssertEqual(doc.resolvedTitle, "Explicit Title")
        XCTAssertTrue(doc.isWordTimed)
        XCTAssertEqual(doc.effectiveTimingMode, .word)
        XCTAssertTrue(doc.groups[0].main.hasEffectiveWordTiming)
        XCTAssertFalse(doc.groups[1].main.hasEffectiveWordTiming)

        var fallbackDoc = doc
        fallbackDoc.title = nil
        XCTAssertEqual(fallbackDoc.resolvedTitle, "Metadata Title")
        fallbackDoc.metadata.removeValue(forKey: LyricsMetadataKey.title)
        XCTAssertEqual(fallbackDoc.resolvedTitle, "AMLL Music Name")

        let data = try JSONEncoder().encode(doc)
        let decoded = try JSONDecoder().decode(LyricsDocument.self, from: data)
        XCTAssertEqual(decoded, doc)
        XCTAssertEqual(decoded.hashValue, doc.hashValue)
    }
}
