import XCTest
@testable import MelismaKit

final class LyricsCueSheetTests: XCTestCase {
    func testPreparedAndSourceIndicesMatchEvenWithDuplicateIDs() throws {
        let first = LyricGroup(main: LyricLine(sourceID: "x", range: .init(1, 3), text: "First"))
        let next = LyricGroup(main: LyricLine(sourceID: "x", range: .init(3.1, 5), words: [
            LyricWord(text: "Two ", range: .init(3.1, 4)),
            LyricWord(text: "words", range: .init(4, 5))
        ], isWordTimed: true))
        let doc = LyricsDocument(groups: [next, first])
        var config = LyricsConfiguration()
        config.behavior.timing.trackOffset = 0.1
        config.behavior.timing.seekOffset = -0.25
        let sheet = LyricsCueSheet(document: doc, configuration: config)
        XCTAssertEqual(sheet.sourceGroups, [first, next])
        XCTAssertEqual(doc.groups, [next, first])
        XCTAssertEqual(sheet.groups.map(\.main.text), ["First", "Two words"])
        XCTAssertEqual(sheet.groups[1].main.range.start, 2.6, accuracy: 1e-9)
        XCTAssertEqual(sheet.groups[0].main.range.end, sheet.groups[1].main.range.start)
        XCTAssertEqual(sheet.groups[1].main.words[0].range.start, 2.94, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(sheet.seekTime(forGroup: 1)), 2.85, accuracy: 1e-9)
        XCTAssertNil(sheet.seekTime(forGroup: -1))
        XCTAssertNil(sheet.seekTime(forGroup: 2))
    }

    func testOpenLineAndWordBoundsUseNextCueThenEffectiveDurationOrFallback() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: LyricLine(range: .init(1), words: [
                LyricWord(text: "First", range: .init(1)), LyricWord(text: " second", range: .init(2))
            ])),
            LyricGroup(main: LyricLine(range: .init(4), text: "Last"))
        ], mediaDuration: 12)
        var config = LyricsConfiguration()
        config.behavior.timing.isLeadInEnabled = false
        let sheet = LyricsCueSheet(document: doc, configuration: config, mediaDuration: 18)
        XCTAssertEqual(sheet.groups[0].main.words.map(\.range), [.init(1, 2), .init(2, 4)])
        XCTAssertEqual(sheet.groups[0].main.range.end, 4)
        XCTAssertEqual(sheet.groups[1].main.range.end, 18)
        XCTAssertEqual(sheet.groups[1].main.words.first?.range.end, 18)
        XCTAssertNil(sheet.sourceGroups[1].main.range.end)
        XCTAssertNil(sheet.outroRange)
        let fallback = LyricsCueSheet(document: doc, mediaDuration: .infinity)
        XCTAssertEqual(fallback.mediaDuration, 12)
        XCTAssertEqual(fallback.groups.last?.main.range.end, 12)
        let unknown = LyricsCueSheet(document: .init(groups: doc.groups))
        XCTAssertNil(unknown.mediaDuration)
        XCTAssertEqual(unknown.groups.last?.main.range.end, 9)
    }

    func testMalformedSourceDoesNotProduceANonfiniteSeek() {
        let empty = LyricsCueSheet(document: .init(groups: []))
        XCTAssertTrue(empty.groups.isEmpty && empty.sourceGroups.isEmpty && empty.interludes.isEmpty)
        XCTAssertNil(empty.seekTime(forGroup: 0))
        for start in [Double.infinity, -.infinity, .nan] {
            let line = LyricLine(range: .init(start, .infinity), text: "Malformed")
            let sheet = LyricsCueSheet(document: .init(groups: [.init(main: line)]), mediaDuration: 20)
            XCTAssertTrue(sheet.groups[0].main.range.isClosed)
            XCTAssertFalse(sheet.sourceGroups[0].main.range.start.isFinite)
            XCTAssertNil(sheet.seekTime(forGroup: 0))
            XCTAssertNil(sheet.outroRange)
        }
    }

    func testBackingYieldGapBridgeAndOverlappingVocalsShareTheNativeMarkers() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: .init(range: .init(6, 8), text: "Lead"),
                       background: .init(range: .init(7, 10), text: "Backing", isBackground: true)),
            LyricGroup(main: .init(range: .init(8.5, 16), text: "Long")),
            LyricGroup(main: .init(range: .init(8.5, 10), text: "Parallel", isDuet: true)),
            LyricGroup(main: .init(range: .init(22, 24), text: "Return"))
        ])
        var config = LyricsConfiguration()
        config.behavior.timing.isLeadInEnabled = false
        let sheet = LyricsCueSheet(document: doc, configuration: config)
        XCTAssertEqual(sheet.groups.map(\.main.text), ["Lead", "Long", "Parallel", "Return"])
        XCTAssertEqual(sheet.groups[0].background?.range.end, 8.5)
        XCTAssertEqual(sheet.sourceGroups[0].background?.range.end, 10)
        XCTAssertEqual(sheet.interludes, [
            LyricInterlude(range: .init(0, 5.75), anchor: -1),
            LyricInterlude(range: .init(16, 21.75), anchor: 2)
        ])
        config.behavior.timing.advanceStrategy = .conservative
        let conservative = LyricsCueSheet(document: doc, configuration: config)
        XCTAssertEqual(conservative.interludes.last?.range, .init(16, 22))
        let plain = LyricsDocument(groups: doc.groups.map { LyricGroup(main: $0.main) })
        XCTAssertEqual(LyricsCueSheet(document: plain, configuration: config).groups[0].main.range.end, 8.5)
        config.behavior.timing.bridgeShortGap = 0
        XCTAssertEqual(LyricsCueSheet(document: plain, configuration: config).groups[0].main.range.end, 8)
    }

    func testOutroUsesReliableSourceEndNotVisualShiftOrInferredDuration() {
        var doc = LyricsDocument(groups: [
            LyricGroup(main: .init(range: .init(1, 4), text: "Lead"),
                       background: .init(range: .init(3, 6), text: "Tail", isBackground: true))
        ], mediaDuration: 14)
        var config = LyricsConfiguration()
        config.behavior.timing.trackOffset = 2
        XCTAssertEqual(LyricsCueSheet(document: doc, configuration: config).outroRange, .init(6, 14))
        XCTAssertNil(LyricsCueSheet(document: doc, mediaDuration: 13).outroRange)
        config.behavior.outro.autoHide = false
        XCTAssertNil(LyricsCueSheet(document: doc, configuration: config).outroRange)
        doc.groups[0].background?.isEndEstimated = true
        XCTAssertNil(LyricsCueSheet(document: doc).outroRange)
    }

    @MainActor
    func testLateDurationRebuildsOnlyTheDisplayCopyAndInvalidSeeksStayUnavailable() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: .init(range: .init(.infinity, 2), text: "Invalid start")),
            LyricGroup(main: .init(range: .init(6), text: "Open end"))
        ])
        let view = LyricsView(frame: .zero)
        view.automaticDisplayUpdates = false
        view.install(document: doc)
        XCTAssertNil(view.seekTime(forGroup: 0))
        XCTAssertEqual(view.diagnosticTimings, LyricsCueSheet(document: doc).groups)
        view.setMediaDuration(28)
        let sheet = LyricsCueSheet(document: doc, mediaDuration: 28)
        XCTAssertEqual(view.diagnosticTimings, sheet.groups)
        XCTAssertEqual(sheet.groups.last?.main.range.end, 28)
        XCTAssertNil(sheet.sourceGroups.last?.main.range.end)
    }

    @MainActor
    func testSheetMatchesViewAcrossBackwardSeeksInterludeAndOutro() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: .init(range: .init(15, 17), text: "Next")),
            LyricGroup(main: .init(range: .init(6, 8), text: "First"),
                       background: .init(range: .init(7, 9), text: "Backing", isBackground: true))
        ])
        var config = LyricsConfiguration()
        config.behavior.timing.trackOffset = 0.5
        config.behavior.timing.seekOffset = -0.25
        let sheet = LyricsCueSheet(document: doc, configuration: config, mediaDuration: 30)
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 480, height: 420))
        view.automaticDisplayUpdates = false
        view.reduceMotionOverride = true
        view.configuration = config
        view.install(document: doc, mediaDuration: 30, hostTime: 0)
        XCTAssertEqual(sheet.groups, view.diagnosticTimings)
        for index in sheet.groups.indices {
            XCTAssertEqual(sheet.seekTime(forGroup: index), view.seekTime(forGroup: index))
        }
        let samples: [(Double, LyricsPlaybackPhase)] = [
            (20, .outro), (11, .interlude), (8.5, .active), (2, .intro), (15.5, .active), (30, .mediaEnded)
        ]
        for (i, sample) in samples.enumerated() {
            let (time, phase) = sample
            let host = Double(i + 1)
            view.synchronize(time: time, playing: false, seek: true, hostTime: host)
            let frame = view.render(at: host)
            XCTAssertEqual(frame.timeline.phase, phase)
            XCTAssertEqual(frame.timeline.playing, Set(sheet.groups.indices.filter { sheet.groups[$0].main.range.contains(time) }))
            XCTAssertEqual(frame.timeline.interlude, sheet.interludes.first { $0.range.contains(time) })
            XCTAssertEqual(frame.outro.outroRange, sheet.outroRange)
        }
    }
}
