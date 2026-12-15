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

    func testLineTimedAndWordTimedLyricsUsePreparedDisplayTiming() {
        let lineTimed = LyricGroup(main: LyricLine(range: .init(1, 3), text: "Line"))
        let wordTimed = LyricGroup(main: LyricLine(
            range: .init(4, 7),
            words: [
                LyricWord(text: "Word ", range: .init(4, 5)),
                LyricWord(text: "timed", range: .init(5, 7))
            ],
            isWordTimed: true
        ))
        let doc = LyricsDocument(groups: [lineTimed, wordTimed])
        var config = LyricsConfiguration()
        config.behavior.timing.isLeadInEnabled = false
        config.behavior.timing.bridgeShortGap = 0
        config.behavior.timing.trackOffset = 0.25
        let sheet = LyricsCueSheet(document: doc, configuration: config)
        XCTAssertEqual(sheet.groups.map(\.main.text), ["Line", "Word timed"])
        XCTAssertEqual(sheet.groups[0].main.range, .init(1.25, 3.25))
        XCTAssertEqual(sheet.groups[1].main.range, .init(4.25, 7.25))
        XCTAssertEqual(sheet.groups[1].main.words.map(\.range), [.init(4.25, 5.25), .init(5.25, 7.25)])
        XCTAssertTrue(sheet.groups[1].main.isWordTimed)
        XCTAssertEqual(sheet.sourceGroups, [lineTimed, wordTimed])
    }

    func testUnrelatedConfigurationDoesNotAffectTheSheet() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: .init(range: .init(1, 3), text: "Lead"),
                       background: .init(range: .init(2, 4), text: "Backing", isBackground: true)),
            LyricGroup(main: .init(range: .init(8), text: "Open"))
        ], mediaDuration: 20)
        var timingOnly = LyricsConfiguration()
        timingOnly.behavior.timing.trackOffset = 0.4
        var visual = timingOnly
        visual.typography.fontFamily = "Avenir"
        visual.typography.fontSize = 52
        visual.layout.horizontalPadding = 64
        visual.appearance.contentOpacity = 0.3
        visual.motion.springDuration = 1.1
        visual.effects.blurRadius = 20
        visual.content.footerText = "footer"
        visual.behavior.interaction.browseResumeDelay = nil
        visual.performance.fpsCap = 30
        XCTAssertEqual(
            LyricsCueSheet(document: doc, configuration: visual),
            LyricsCueSheet(document: doc, configuration: timingOnly)
        )
        var timingChanged = timingOnly
        timingChanged.behavior.timing.seekOffset = 2
        XCTAssertNotEqual(
            LyricsCueSheet(document: doc, configuration: timingChanged).seekTime(forGroup: 0),
            LyricsCueSheet(document: doc, configuration: timingOnly).seekTime(forGroup: 0)
        )
    }

    func testHostDurationSanitizationAndDocumentDurationFallback() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: .init(range: .init(2), text: "Open"))
        ], mediaDuration: 10)
        for invalidHost in [0.0, -5.0, Double.nan, .infinity, -.infinity] {
            let sheet = LyricsCueSheet(document: doc, mediaDuration: invalidHost)
            XCTAssertEqual(sheet.mediaDuration, 10)
            XCTAssertEqual(sheet.groups[0].main.range.end, 10)
        }
        let overridden = LyricsCueSheet(document: doc, mediaDuration: 12)
        XCTAssertEqual(overridden.mediaDuration, 12)
        XCTAssertEqual(overridden.groups[0].main.range.end, 12)
        XCTAssertEqual(overridden.seekTime(forGroup: 0), 2)
        var invalidDocument = doc
        invalidDocument.mediaDuration = .nan
        let fallback = LyricsCueSheet(document: invalidDocument)
        XCTAssertNil(fallback.mediaDuration)
        XCTAssertEqual(fallback.groups[0].main.range.end, 7)
        XCTAssertNil(fallback.sourceGroups[0].main.range.end)
    }

    func testMissingDuplicateAndDuplicateStartTimestampsKeepDisplayAndSourceAligned() {
        let open = LyricGroup(main: .init(sourceID: "same", range: .init(5), text: "Open"))
        let first = LyricGroup(main: .init(sourceID: "same", range: .init(5.5, 7), text: "First"))
        let second = LyricGroup(main: .init(sourceID: "same", range: .init(5.5, 6.5), text: "Second"))
        let doc = LyricsDocument(groups: [open, first, second])
        var config = LyricsConfiguration()
        config.behavior.timing.isLeadInEnabled = false
        config.behavior.timing.bridgeShortGap = 0
        let sheet = LyricsCueSheet(document: doc, configuration: config)
        XCTAssertEqual(doc.groups, [open, first, second])
        XCTAssertEqual(sheet.sourceGroups, [open, first, second])
        XCTAssertEqual(sheet.groups.map(\.main.text), ["Open", "First", "Second"])
        XCTAssertNil(sheet.sourceGroups[0].main.range.end)
        XCTAssertEqual(sheet.groups[0].main.range.end, 5.5)
        XCTAssertEqual(sheet.seekTime(forGroup: 1), 5.5)
        XCTAssertEqual(sheet.seekTime(forGroup: 2), 5.5)
    }

    func testMalformedEndsAndNegativeStartsAreSanitizedWithoutCorruptingSources() {
        let nanEnd = LyricGroup(main: LyricLine(range: .init(3, .nan), text: "NaN end"))
        let infiniteWordEnd = LyricGroup(main: LyricLine(
            range: .init(4, 6),
            words: [LyricWord(text: "Word", range: .init(4, .infinity))],
            isWordTimed: true
        ))
        let negative = LyricGroup(main: LyricLine(range: .init(-2, 1), text: "Negative"))
        let doc = LyricsDocument(groups: [nanEnd, infiniteWordEnd, negative])
        var config = LyricsConfiguration()
        config.behavior.timing.isLeadInEnabled = false
        config.behavior.timing.bridgeShortGap = 0
        let sheet = LyricsCueSheet(document: doc, configuration: config)
        XCTAssertEqual(sheet.sourceGroups.map(\.main.text), ["Negative", "NaN end", "Word"])
        XCTAssertEqual(sheet.groups.count, 3)
        XCTAssertTrue(sheet.groups.allSatisfy { $0.main.range.isClosed })
        XCTAssertEqual(sheet.sourceGroups[0].main.range, .init(-2, 1))
        XCTAssertTrue(sheet.sourceGroups[1].main.range.end?.isNaN == true)
        XCTAssertEqual(sheet.sourceGroups[2].main.words[0].range.end, .infinity)
        XCTAssertEqual(sheet.seekTime(forGroup: 0), 0)
        XCTAssertEqual(sheet.seekTime(forGroup: 1), 3)
        XCTAssertEqual(sheet.seekTime(forGroup: 2), 4)
        XCTAssertNil(sheet.seekTime(forGroup: -1))
        XCTAssertNil(sheet.seekTime(forGroup: 3))
    }

    func testBackgroundYieldingCanHoldGroupForFullBackingDuration() {
        let doc = LyricsDocument(groups: [
            LyricGroup(
                main: .init(range: .init(6, 8), text: "Lead"),
                background: .init(range: .init(7, 10), text: "Backing", isBackground: true)
            ),
            LyricGroup(main: .init(range: .init(8.5, 16), text: "Long"))
        ])
        var config = LyricsConfiguration()
        config.behavior.timing.isLeadInEnabled = false
        config.behavior.timing.bridgeShortGap = 0
        let yielding = LyricsCueSheet(document: doc, configuration: config)
        XCTAssertEqual(yielding.groups[0].main.range.end, 8.5)
        XCTAssertEqual(yielding.groups[0].background?.range.end, 8.5)
        XCTAssertEqual(yielding.sourceGroups[0].background?.range, .init(7, 10))
        config.behavior.timing.backgroundYieldsToNextLine = false
        let held = LyricsCueSheet(document: doc, configuration: config)
        XCTAssertEqual(held.groups[0].main.range.end, 10)
        XCTAssertEqual(held.groups[0].background?.range.end, 10)
        XCTAssertEqual(held.groups[1].main.range.start, 8.5)
    }

    func testSeekOffsetIsClampedAndIgnoresVisualLeadIn() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: .init(range: .init(100, 110), text: "Target"))
        ])
        var config = LyricsConfiguration()
        config.behavior.timing.trackOffset = 100
        config.behavior.timing.seekOffset = -100
        let sheet = LyricsCueSheet(document: doc, configuration: config)
        XCTAssertEqual(sheet.groups[0].main.range.start, 119, accuracy: 1e-9)
        XCTAssertEqual(sheet.seekTime(forGroup: 0), 80)
        config.behavior.timing.trackOffset = 0
        config.behavior.timing.seekOffset = 100
        let forwarded = LyricsCueSheet(document: doc, configuration: config)
        XCTAssertEqual(forwarded.groups[0].main.range.start, 99, accuracy: 1e-9)
        XCTAssertEqual(forwarded.seekTime(forGroup: 0), 120)
    }

    func testOutroMinimumDurationBoundaryAndHostPrecedence() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: .init(range: .init(1, 10), text: "Last"))
        ], mediaDuration: 18)
        XCTAssertEqual(LyricsCueSheet(document: doc).outroRange, .init(10, 18))
        XCTAssertNil(LyricsCueSheet(document: doc, mediaDuration: 17.999).outroRange)
        var config = LyricsConfiguration()
        config.behavior.outro.minimumDuration = 7
        XCTAssertEqual(LyricsCueSheet(document: doc, configuration: config, mediaDuration: 17).outroRange, .init(10, 17))
        config.behavior.outro.minimumDuration = .nan
        XCTAssertNil(LyricsCueSheet(document: doc, configuration: config, mediaDuration: 17).outroRange)
        XCTAssertEqual(LyricsCueSheet(document: doc, mediaDuration: 20).outroRange, .init(10, 20))
        XCTAssertEqual(LyricsCueSheet(document: doc, mediaDuration: 0).outroRange, .init(10, 18))
        var withoutDuration = doc
        withoutDuration.mediaDuration = nil
        let unknown = LyricsCueSheet(document: withoutDuration)
        XCTAssertNil(unknown.mediaDuration)
        XCTAssertNil(unknown.outroRange)
    }

    func testCueSheetIsSendableAndPreparableOffMainActor() async {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: .init(range: .init(1, 3), text: "First")),
            LyricGroup(main: .init(range: .init(4, 6), text: "Second"))
        ], mediaDuration: 30)
        let configuration = LyricsConfiguration()
        let sheet = await Task.detached(priority: .userInitiated) {
            LyricsCueSheet(document: doc, configuration: configuration, mediaDuration: nil)
        }.value
        XCTAssertEqual(sheet.mediaDuration, 30)
        XCTAssertEqual(sheet.groups.count, 2)
        let _: any Sendable = sheet
        let seeks = await withTaskGroup(of: (Int, Double?).self) { group in
            for index in sheet.groups.indices {
                group.addTask {
                    (index, sheet.seekTime(forGroup: index))
                }
            }
            var results: [(Int, Double?)] = []
            for await result in group {
                results.append(result)
            }
            return results.sorted { $0.0 < $1.0 }
        }
        XCTAssertEqual(seeks.map(\.0), [0, 1])
        XCTAssertEqual(seeks.compactMap(\.1), [1, 4])
    }

    @MainActor
    func testSheetMatchesViewAcrossConfigurationsAndMalformedInputs() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: .init(sourceID: "dup", range: .init(15, 17), text: "Next")),
            LyricGroup(
                main: .init(sourceID: "dup", range: .init(6, 8), text: "First"),
                background: .init(sourceID: "bg", range: .init(7, 9.5), text: "Backing", isBackground: true)
            ),
            LyricGroup(main: .init(range: .init(.infinity, 2), text: "Broken")),
            LyricGroup(main: .init(range: .init(20), text: "Open"))
        ], mediaDuration: 30)
        var adaptive = LyricsConfiguration()
        adaptive.behavior.timing.trackOffset = 0.25
        var conservative = LyricsConfiguration()
        conservative.behavior.timing.advanceStrategy = .conservative
        conservative.behavior.timing.backgroundYieldsToNextLine = false
        conservative.behavior.timing.seekOffset = -0.5
        var withoutLeadIn = LyricsConfiguration()
        withoutLeadIn.behavior.timing.isLeadInEnabled = false
        withoutLeadIn.behavior.timing.bridgeShortGap = 0
        withoutLeadIn.behavior.timing.trackOffset = -0.3
        for config in [adaptive, conservative, withoutLeadIn] {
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
            for (offset, interlude) in sheet.interludes.enumerated() {
                let midpoint = (interlude.range.start + (interlude.range.end ?? interlude.range.start)) / 2
                let host = Double(offset + 1)
                view.synchronize(time: midpoint, playing: false, seek: true, hostTime: host)
                let frame = view.render(at: host)
                XCTAssertEqual(frame.timeline.interlude?.range, interlude.range)
                XCTAssertEqual(frame.timeline.interlude?.anchor, interlude.anchor)
            }
        }
    }
}
