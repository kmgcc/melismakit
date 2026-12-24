import Foundation
import XCTest
import MelismaFormats

final class RepairAndCleanPipelineTests: XCTestCase {
    private let parser = LyricsParser()
    private let repairer = LyricsRepairer()
    private let cleaner = LyricsCleaner()

    // MARK: - Repair: Offset & Idempotency

    func testOffsetApplicationClampingAndIdempotency() throws {
        let lrc = """
        [offset:500]
        [00:00.20]Too early
        [00:02.00]Second line
        """
        let raw = try parser.parseDocument(lrc)
        XCTAssertEqual(raw.groups[0].main.range.start, 0.2, accuracy: 0.001)

        let (repaired, report) = repairer.repair(raw)
        XCTAssertEqual(report.appliedOffsetSeconds, 0.5, accuracy: 0.0001)
        XCTAssertNil(repaired.metadata[LyricsMetadataKey.offset])
        XCTAssertEqual(repaired.groups[0].main.range.start, 0.0, accuracy: 0.001)
        XCTAssertEqual(repaired.groups[1].main.range.start, 1.5, accuracy: 0.001)
        XCTAssertGreaterThan(report.clampedTimingCount, 0)

        // Second repair pass is strictly idempotent (offset key was consumed).
        let (repairedAgain, secondReport) = repairer.repair(repaired)
        XCTAssertEqual(secondReport.appliedOffsetSeconds, 0)
        XCTAssertEqual(repairedAgain.groups[1].main.range.start, 1.5, accuracy: 0.001)
    }

    // MARK: - Repair: Malformed Bounds, Overlaps, Open Lines & isEndEstimated

    func testRepairsMalformedBoundsAndWordOverlaps() {
        let badWord1 = LyricWord(text: "A", range: LyricRange(start: .nan, end: 1.5))
        let badWord2 = LyricWord(text: "B", range: LyricRange(start: 1.2, end: 1.0)) // inverted + overlaps word1
        let line = LyricLine(
            sourceID: "L-custom",
            range: LyricRange(start: -2.0, end: 0.5),
            words: [badWord1, badWord2],
            isWordTimed: true
        )
        let doc = LyricsDocument(groups: [LyricGroup(main: line)])

        let (repaired, report) = repairer.repair(doc)
        XCTAssertGreaterThan(report.clampedTimingCount, 0)
        XCTAssertGreaterThan(report.fixedOverlapCount, 0)

        let fixedLine = repaired.groups[0].main
        XCTAssertEqual(fixedLine.sourceID, "L-custom")
        XCTAssertEqual(fixedLine.range.start, 0.0, accuracy: 0.001)
        XCTAssertEqual(fixedLine.words[0].range.end ?? -1, 1.2, accuracy: 0.001)
        XCTAssertEqual(fixedLine.words[1].range.start, 1.2, accuracy: 0.001)
        XCTAssertEqual(fixedLine.words[1].range.end ?? -1, 1.2, accuracy: 0.001)
        XCTAssertEqual(fixedLine.range.end ?? -1, 1.2, accuracy: 0.001)
    }

    func testCloseOpenLinesMarksEstimatedEndAndPreservesAuthoredReliableEnd() throws {
        // 1. Open LRC lines without mediaDuration: intermediate line closed (isEndEstimated = true),
        //    final line stays open (`end == nil`), and reliableLyricEndTime is nil.
        let openLRC = """
        [00:01.00]First line
        [00:04.00]Final open line
        """
        let openDoc = try parser.parseDocument(openLRC)
        let (repairedOpen, reportOpen) = repairer.repair(openDoc)
        XCTAssertEqual(reportOpen.closedOpenLineCount, 1)
        XCTAssertEqual(repairedOpen.groups[0].main.range, LyricRange(start: 1.0, end: 4.0))
        XCTAssertTrue(repairedOpen.groups[0].main.isEndEstimated)
        XCTAssertTrue(repairedOpen.groups[1].main.range.isOpen)
        XCTAssertNil(repairedOpen.reliableLyricEndTime)

        // 2. When fallbackLastLineDuration is explicitly set, final line closes with isEndEstimated = true,
        //    so reliableLyricEndTime STILL returns nil (preventing false long-outro auto-hide!).
        var fallbackOpts = LyricsRepairOptions.standard
        fallbackOpts.fallbackLastLineDuration = 4.0
        let (repairedFallback, reportFallback) = repairer.repair(openDoc, options: fallbackOpts)
        XCTAssertEqual(reportFallback.closedOpenLineCount, 2)
        XCTAssertEqual(repairedFallback.groups[1].main.range, LyricRange(start: 4.0, end: 8.0))
        XCTAssertTrue(repairedFallback.groups[1].main.isEndEstimated)
        XCTAssertNil(repairedFallback.reliableLyricEndTime)

        // 3. When mediaDuration is present, final open line closes to mediaDuration with isEndEstimated = true,
        //    so reliableLyricEndTime STILL returns nil.
        var docWithMediaDur = openDoc
        docWithMediaDur.mediaDuration = 240.0
        let (repairedMedia, _) = repairer.repair(docWithMediaDur)
        XCTAssertEqual(repairedMedia.groups[1].main.range, LyricRange(start: 4.0, end: 240.0))
        XCTAssertTrue(repairedMedia.groups[1].main.isEndEstimated)
        XCTAssertNil(repairedMedia.reliableLyricEndTime)

        // 4. Authored closed final line keeps isEndEstimated == false and provides reliableLyricEndTime.
        let authoredClosedLRC = """
        [00:01.00]First line
        [00:04.00]Authored closed final[00:07.50]
        """
        let authoredDoc = try parser.parseDocument(authoredClosedLRC)
        let (repairedAuthored, _) = repairer.repair(authoredDoc)
        XCTAssertTrue(repairedAuthored.groups[0].main.isEndEstimated)
        XCTAssertFalse(repairedAuthored.groups[1].main.isEndEstimated)
        XCTAssertEqual(repairedAuthored.reliableLyricEndTime ?? -1, 7.5, accuracy: 0.001)
    }

    func testCloseOpenLinesNeverMutatesExplicitZeroDurationPunctuation() throws {
        let lrc = "[00:36.00]thing[00:36.710]?[00:36.710]\n[00:40.00]Next[00:42.00]"
        let raw = try parser.parseDocument(lrc)
        let (repaired, _) = repairer.repair(raw)

        let punctuation = repaired.groups[0].main.words[1]
        XCTAssertEqual(punctuation.text, "?")
        XCTAssertTrue(punctuation.range.isZeroDuration)
        XCTAssertEqual(punctuation.range, LyricRange(start: 36.71, end: 36.71))
    }

    func testNormalizeWhitespaceTransfersLeadingSpacesAndDropsEmptyLines() {
        let line = LyricLine(
            range: LyricRange(start: 1.0, end: 2.5),
            words: [
                LyricWord(text: "  Hello", range: LyricRange(start: 1.0, end: 1.5)),
                LyricWord(text: " World", range: LyricRange(start: 1.5, end: 2.0)),
                LyricWord(text: " End  ", range: LyricRange(start: 2.0, end: 2.5)),
            ],
            isWordTimed: true
        )
        let emptyLine = LyricLine(range: LyricRange(start: 3.0, end: 4.0), text: "   ")
        let doc = LyricsDocument(groups: [LyricGroup(main: line), LyricGroup(main: emptyLine)])

        let (repaired, report) = repairer.repair(doc)
        XCTAssertEqual(report.droppedEmptyLineCount, 1)
        XCTAssertEqual(repaired.groups.count, 1)
        XCTAssertEqual(repaired.groups[0].main.words.map(\.text), ["Hello ", "World ", "End"])
        XCTAssertEqual(repaired.groups[0].main.text, "Hello World End")
    }

    func testAttachBackgroundLinesMergesFirstAndPreservesSecondStandalone() throws {
        let yrc = """
        [1000,1000](1000,500,0)Hello (1500,500,0)world
        [1200,800](1200,400,0)(Ooh (1600,400,0)yeah)
        [1800,500](1800,500,0)(Second echo)
        """
        let raw = try parser.parseDocument(yrc)
        let (repaired, report) = repairer.repair(raw)

        XCTAssertEqual(report.attachedBackgroundCount, 1)
        XCTAssertEqual(repaired.groups.count, 2)
        XCTAssertEqual(repaired.groups[0].main.text, "Hello world")
        XCTAssertEqual(repaired.groups[0].background?.text, "Ooh yeah")
        // Overlap repair must NOT clip main line's "world" against its accompanying background at 1.2s!
        XCTAssertEqual(repaired.groups[0].main.words.last?.range.end ?? 0, 2.0, accuracy: 0.001)
        XCTAssertTrue(repaired.groups[1].main.isBackground)
        XCTAssertEqual(repaired.groups[1].main.text, "Second echo")
    }

    // MARK: - Clean: Bilingual Folding

    func testBilingualFoldingFoldsPairsAndSkipsOccasionalOrTripleTimestamps() throws {
        let bilingual = """
        [00:01.00]Hello world
        [00:01.00]你好世界
        [00:04.00]Second line
        [00:04.00]第二行
        [00:08.00]Outro
        """
        let res = try LyricsPipeline(.playback).process(bilingual)
        XCTAssertEqual(res.cleanReport.foldedBilingualLineCount, 2)
        XCTAssertEqual(res.document.groups.count, 3)
        XCTAssertEqual(res.document.groups[0].main.translations.first?.text, "你好世界")
        XCTAssertEqual(res.document.groups[0].main.translations.first?.language, "")
        XCTAssertEqual(res.document.groups[1].main.translations.first?.text, "第二行")

        // Occasional shared timestamp (< 50%) is left untouched.
        let occasional = "[00:01.00]A\n[00:01.00]B\n[00:02.00]C\n[00:03.00]D\n[00:04.00]E"
        let resOcc = try LyricsPipeline(.playback).process(occasional)
        XCTAssertEqual(resOcc.cleanReport.foldedBilingualLineCount, 0)
        XCTAssertEqual(resOcc.document.groups.count, 5)

        // Three lines sharing one timestamp must NOT trigger bilingual folding.
        let triple = "[00:01.00]A\n[00:01.00]B\n[00:01.00]C\n[00:04.00]D\n[00:04.00]E"
        let resTriple = try LyricsPipeline(.playback).process(triple)
        XCTAssertEqual(resTriple.cleanReport.foldedBilingualLineCount, 0)
        XCTAssertEqual(resTriple.document.groups.count, 5)
    }

    // MARK: - Clean: Credits, Watermarks & Regression Guardrails

    func testCreditStrippingLeadingTrailingAndASTTTMLCleaning() throws {
        let lrc = """
        [ti:天空天空]
        [ar:刘思鉴]
        [00:00.000]天[00:01.322]空[00:01.825]天[00:01.862]空 [00:01.885]- [00:01.920]刘[00:01.943]思[00:01.991]鉴[00:02.026]
        [00:02.030]词 [00:02.054]Lyrics：[00:02.089]刘[00:02.112]思[00:02.152]鉴[00:02.187]
        [00:02.191]曲 [00:02.215]Composer：[00:02.262]刘[00:02.275]思[00:02.322]鉴[00:02.345]
        [00:02.774]钢[00:02.821]弦[00:02.845]吉[00:02.881]他 [00:02.904]Steel [00:02.939]Guitar：[00:02.986]John [00:02.998]Liu[00:03.046]
        [00:03.500]LyricsBy: Test Author
        [00:13.862]天[00:14.163]空[00:14.591]天[00:15.032]空[00:15.325]你[00:15.619]在[00:15.938]哪[00:16.619]
        [03:40.00]厂牌：独立发行
        [03:42.00]插画：设计师
        [03:45.00]（原唱：某某）
        """
        let res = try LyricsPipeline(.playback).process(lrc)
        XCTAssertEqual(res.document.groups.count, 1)
        XCTAssertEqual(res.document.groups[0].main.text, "天空天空你在哪")
        XCTAssertTrue(res.cleanReport.removedLines.contains { $0.reason == .introTitleHeader })
        XCTAssertEqual(res.cleanReport.removedLines.count, 8)

        // AST cleaning of an already-decoded TTML document without touching XML via regex.
        let ttml = #"""
        <tt xmlns="http://www.w3.org/ns/ttml">
            <body>
                <div>
                    <p begin="00:00.000" end="00:02.000">Animal Soul - AURORA</p>
                    <p begin="00:02.000" end="00:04.000">民谣吉他：张三</p>
                    <p begin="00:10.000" end="00:14.000">Real lyric line</p>
                    <p begin="03:00.000" end="03:05.000">版权所有：某某唱片</p>
                </div>
            </body>
        </tt>
        """#
        let decoded = try TTMLDecoder().decode(ttml)
        let cleaned = try LyricsPipeline(.playback).process(decoded)
        XCTAssertEqual(cleaned.document.groups.map(\.main.text), ["Real lyric line"])
    }

    func testCreditGuardrailsPreserveAsteriskWordsAndHyphenatedAdlibs() throws {
        let asteriskLRC = """
        [00:32.330]But [00:32.480]if [00:32.600]I [00:32.750]could [00:32.930]ask [00:33.320]you [00:33.440]one [00:33.890]thing[00:34.580], [00:34.580]one [00:35.720]thing[00:36.710]?[00:36.710]
        [00:36.710]"[00:37.100]Why [00:37.280]can't [00:37.580]we [00:37.760]*[00:37.830]*[00:37.900]*[00:37.970]*[00:38.040]*[00:38.110]*[00:38.180]* [00:38.300]get [00:38.630]along[00:40.220]?[00:40.220]"[00:40.250]
        [00:40.640]Forget [00:41.360]everything [00:41.990]we [00:42.230]did [00:42.500]wrong[00:43.880]
        """
        let asteriskRes = try LyricsPipeline(.playback).process(asteriskLRC)
        XCTAssertEqual(asteriskRes.document.groups.count, 3)
        XCTAssertTrue(asteriskRes.document.groups[1].main.text.contains("Why"))
        XCTAssertTrue(asteriskRes.document.groups[1].main.text.contains("get"))

        let adlibLRC = """
        [00:02.190]Noo[00:02.310]-[00:02.340]nah[00:02.670]-[00:02.730]nah[00:04.740]
        [00:06.360]Yeah[00:07.260]-[00:07.320]yeah[00:08.850]
        [00:15.810]My [00:16.080]mama [00:16.500]called[00:17.760]
        """
        let adlibRes = try LyricsPipeline(.playback).process(adlibLRC)
        XCTAssertEqual(adlibRes.document.groups.count, 3)
        XCTAssertEqual(adlibRes.document.groups[0].main.text, "Noo-nah-nah")
        XCTAssertEqual(adlibRes.document.groups[1].main.text, "Yeah-yeah")
    }

    // MARK: - Clean: Instrumental Placeholder Detection

    func testInstrumentalPlaceholderDetectionDoesNotThrowAndRespectsDropSwitch() throws {
        let placeholder = "[00:00.00]纯音乐，请欣赏"

        let dropped = try LyricsPipeline(.playback).process(placeholder)
        XCTAssertTrue(dropped.cleanReport.isInstrumentalPlaceholder)
        XCTAssertTrue(dropped.document.isEmpty)
        XCTAssertEqual(dropped.cleanReport.removedLines.first?.reason, .instrumentalPlaceholder)

        var keepConfig = LyricsPipelineConfiguration.playback
        keepConfig.clean.dropInstrumentalPlaceholder = false
        let kept = try LyricsPipeline(keepConfig).process(placeholder)
        XCTAssertTrue(kept.cleanReport.isInstrumentalPlaceholder)
        XCTAssertEqual(kept.document.groups.count, 1)

        // Regular song mentioning "纯音乐" must NOT trigger placeholder detection.
        let realSong = """
        [00:01.00]这是一首很棒的歌
        [00:05.00]有人说它像纯音乐
        [00:10.00]其实我们一直在唱
        """
        let realRes = try LyricsPipeline(.playback).process(realSong)
        XCTAssertFalse(realRes.cleanReport.isInstrumentalPlaceholder)
        XCTAssertEqual(realRes.document.groups.count, 3)
    }

    // MARK: - Clean: Interlude Truncation

    func testInterludeTruncationOnlyAffectsOpenLinesAndMarksEstimated() throws {
        let lrc = """
        [00:35.08]没想过 这么累人
        [00:38.62]想的不一样就被定罪了
        [01:19.44]阖上眼我就是 自由灵魂
        [01:40.85]没想过 这么累人
        """
        let res = try LyricsPipeline(.playback).process(lrc)
        XCTAssertEqual(res.cleanReport.truncatedInterludeLineCount, 2)

        // Line 0 -> Line 1 (3.54s gap) bridges smoothly to 38.62.
        XCTAssertEqual(res.document.groups[0].main.range.end ?? -1, 38.62, accuracy: 0.001)
        // Line 2 before 21.41s interlude is truncated far short of 100.85s and marked isEndEstimated = true.
        let line2 = res.document.groups[2].main
        XCTAssertNotNil(line2.range.end)
        XCTAssertLessThan(line2.range.end ?? 999, 100.85)
        XCTAssertTrue(line2.isEndEstimated)

        // Authored closed line spanning a long duration must NEVER be truncated.
        let authoredLongLRC = """
        [01:19.44]阖上眼我就是 自由灵魂[01:40.85]
        [01:40.85]没想过 这么累人[01:45.00]
        """
        let authoredRes = try LyricsPipeline(.playback).process(authoredLongLRC)
        XCTAssertEqual(authoredRes.cleanReport.truncatedInterludeLineCount, 0)
        XCTAssertEqual(authoredRes.document.groups[0].main.range.end ?? -1, 100.85, accuracy: 0.001)
        XCTAssertFalse(authoredRes.document.groups[0].main.isEndEstimated)
        XCTAssertEqual(authoredRes.document.reliableLyricEndTime ?? -1, 105.0, accuracy: 0.001)
    }

    // MARK: - Clean: Role Inference (Speaker Duet & Brackets)

    func testSpeakerAndBracketRoleInferenceWithGuardrails() throws {
        var config = LyricsPipelineConfiguration.playback
        config.clean.inferSpeakerDuet = true
        config.clean.inferBracketBackground = true
        config.clean.inferBracketDuet = true

        // Multi-speaker standalone + inline + chorus reset.
        let duetLRC = """
        [00:10.00]Jay：
        [00:11.00]假装我们还在一块
        [00:15.00]我真的演不出来
        [00:20.00]aMEI：
        [00:21.00]画面里不需要旁白
        [00:25.00]合：
        [00:26.00]但爱的状态
        [00:30.00]GuestA：第三位歌手
        [00:34.00]GuestB：第四位歌手
        """
        let duetRes = try LyricsPipeline(config).process(duetLRC)
        let duetFlags = duetRes.document.groups.map(\.main.isDuet)
        XCTAssertEqual(duetFlags, [false, false, true, false, false, true])
        XCTAssertEqual(
            duetRes.cleanReport.removedLines.filter { $0.reason == .standaloneSpeakerLabel }.count,
            3
        )

        // Credit labels must NEVER trigger duet even when stripCreditLines == false.
        var noStripConfig = config
        noStripConfig.clean.stripCreditLines = false
        let creditLRC = """
        [00:01.00]作词：Aurora Aksnes
        [00:02.00]鼓：陈柏州
        [00:03.00]Programmer：魏百谦
        [00:04.00]Drums : Leon Ndugu Chancler
        [00:10.00]他说：天气真好
        [00:15.00]她问：你要去哪
        """
        let creditRes = try LyricsPipeline(noStripConfig).process(creditLRC)
        XCTAssertFalse(creditRes.document.hasDuet)

        // Bracket background & duet with single-CJK, non-vocal note, and Japanese quote guardrails.
        let bracketLRC = """
        [00:10.00]When [00:10.50]I [00:11.00]feel [00:11.50]lost [00:12.00](taste) [00:12.80]I [00:13.20]feel [00:13.60]empty[00:14.20]
        [00:15.00](Well, I run the office)[00:18.00]
        [00:20.00]青色(涩)的誓言[00:23.00]
        [00:24.00]「誰かを好きになることなんて」[00:27.00]
        [00:28.00](间奏)[00:30.00]
        """
        let bracketRes = try LyricsPipeline(config).process(bracketLRC)
        XCTAssertEqual(bracketRes.document.groups[0].background?.text, "taste")
        XCTAssertTrue(bracketRes.document.groups[1].main.isDuet)
        XCTAssertEqual(bracketRes.document.groups[1].main.text, "Well, I run the office")
        XCTAssertNil(bracketRes.document.groups[2].background)
        XCTAssertEqual(bracketRes.document.groups[2].main.text, "青色(涩)的誓言")
        XCTAssertFalse(bracketRes.document.groups[3].main.isDuet)
        XCTAssertFalse(bracketRes.document.groups[4].main.isDuet)
    }

    // MARK: - Clean: Round Brackets Split Across Two Lines

    private var splitBracketConfiguration: LyricsPipelineConfiguration {
        var config = LyricsPipelineConfiguration.playback
        config.clean.inferBracketBackground = true
        return config
    }

    func testSplitBracketLinesJoinIntoOneBackgroundUnderPrecedingLine() throws {
        let lrc = """
        [00:10.00]Paper lanterns on the water
        [00:13.00](Drifting, drifting
        [00:16.00]Drifting, drifting）
        [00:19.00]Nobody calls them home
        """
        let result = try LyricsPipeline(splitBracketConfiguration).process(lrc)
        let groups = result.document.groups
        XCTAssertEqual(groups.map(\.main.text), ["Paper lanterns on the water", "Nobody calls them home"])
        let background = try XCTUnwrap(groups[0].background)
        XCTAssertTrue(background.isBackground)
        XCTAssertEqual(background.text, "Drifting, drifting Drifting, drifting")
        XCTAssertEqual(background.range, LyricRange(start: 13, end: 19))
        XCTAssertEqual(groups[0].main.range, LyricRange(start: 10, end: 19))
        XCTAssertEqual(result.cleanReport.inferredBackgroundLineCount, 1)
        // Joining two line-timed lines must not turn the song into a word-timed one.
        XCTAssertEqual(result.document.effectiveTimingMode, .line)

        let untouched = try LyricsPipeline(.playback).process(lrc)
        XCTAssertEqual(untouched.document.groups.count, 4)
        XCTAssertEqual(untouched.document.groups[1].main.text, "(Drifting, drifting")
    }

    func testSplitBracketKeepsWordTimingFromBothLines() throws {
        let yrc = """
        [1000,2000](1000,1000,0)Lead (2000,1000,0)line
        [3000,2000](3000,1000,0)(Soft (4000,1000,0)echo
        [5000,2000](5000,1000,0)fading (6000,1000,0)out)
        [7000,1000](7000,1000,0)Next
        """
        let document = try LyricsPipeline(splitBracketConfiguration).process(yrc).document
        XCTAssertEqual(document.groups.count, 2)
        let background = try XCTUnwrap(document.groups[0].background)
        XCTAssertTrue(background.isWordTimed)
        XCTAssertEqual(background.words.map(\.text), ["Soft ", "echo ", "fading ", "out"])
        XCTAssertEqual(background.words.map(\.range.start), [3, 4, 5, 6])
    }

    func testSplitBracketOpeningMidLineKeepsLeadText() throws {
        let yrc = """
        [1000,3000](1000,1000,0)Hold (2000,1000,0)on (3000,1000,0)(hold
        [4000,2000](4000,1000,0)on (5000,1000,0)tight)
        """
        let document = try LyricsPipeline(splitBracketConfiguration).process(yrc).document
        XCTAssertEqual(document.groups.count, 1)
        XCTAssertEqual(document.groups[0].main.text, "Hold on")
        XCTAssertEqual(document.groups[0].background?.text, "hold on tight")
        XCTAssertEqual(document.groups[0].background?.range, LyricRange(start: 3, end: 6))
    }

    func testSplitBracketJoinsTranslationsWithoutShiftingLaterLines() throws {
        let lrc = """
        [00:10.00]Paper lanterns
        [00:13.00](Drifting away
        [00:16.00]Drifting home)
        [00:19.00]Nobody calls
        """
        for (opening, closing) in [("（漂远", "漂回家）"), ("漂远", "漂回家")] {
            let side = LyricsSideTrackInput(
                source: .text("[00:10.00]纸灯笼\n[00:13.00]\(opening)\n[00:16.00]\(closing)\n[00:19.00]无人呼唤"),
                mergeOptions: LyricsTrackMergeOptions(role: .translation, language: "zh-Hans")
            )
            let result = try LyricsPipeline(splitBracketConfiguration).process(lrc, sideTracks: [side])
            let groups = result.document.groups
            XCTAssertEqual(result.mergeReports[0].matchedCount, 4)
            XCTAssertEqual(groups.map { $0.main.translations.map(\.text) }, [["纸灯笼"], ["无人呼唤"]])
            XCTAssertEqual(groups[0].background?.translations.map(\.text), ["漂远 漂回家"])
        }
    }

    func testSplitBracketAtSongEndGetsAnEstimatedEnd() throws {
        let document = try LyricsPipeline(splitBracketConfiguration)
            .process("[00:10.00]Lead\n[00:13.00](Fading\n[00:16.00]out)").document
        let background = try XCTUnwrap(document.groups[0].background)
        XCTAssertEqual(background.range, LyricRange(start: 13, end: 21))
        XCTAssertTrue(background.isEndEstimated)
        XCTAssertNil(document.reliableLyricEndTime)
    }

    func testSplitBracketWithoutFreeLeadLineBecomesStandaloneBackground() throws {
        let lrc = """
        [00:01.00](Ooh
        [00:03.00]ooh)
        [00:05.00]Lead (echo)
        [00:08.00](Aah
        [00:10.00]aah)
        [00:12.00]Next
        """
        let groups = try LyricsPipeline(splitBracketConfiguration).process(lrc).document.groups
        XCTAssertEqual(groups.map(\.main.text), ["Ooh ooh", "Lead", "Aah aah", "Next"])
        XCTAssertEqual(groups.map(\.main.isBackground), [true, false, true, false])
        XCTAssertEqual(groups[1].background?.text, "echo")
    }

    func testSplitBracketGuardrailsLeaveUnrelatedLinesAlone() throws {
        let cases = [
            // No closing bracket on the next line, or more text after it.
            "[00:10.00]Lead\n[00:13.00](Open\n[00:16.00]Never closed\n[00:19.00]Next",
            "[00:10.00]Lead\n[00:13.00](Open\n[00:16.00]closed) and more\n[00:19.00]Next",
            // The closing bracket is two lines away.
            "[00:10.00]Lead\n[00:13.00](One\n[00:16.00]two\n[00:19.00]three)\n[00:22.00]Next",
            // Emoticons.
            "[00:10.00]Sad :(\n[00:13.00]Happy :)\n[00:16.00]Next",
        ]
        for lrc in cases {
            let result = try LyricsPipeline(splitBracketConfiguration).process(lrc)
            let plain = try LyricsPipeline(.playback).process(lrc)
            XCTAssertEqual(result.document, plain.document, lrc)
        }

        // A lead line must not stay lit through an interlude to reach its background.
        let afterInterlude = """
        [1000,2000](1000,2000,0)Lead
        [9000,1000](9000,1000,0)(Ooh
        [10000,1000](10000,1000,0)ooh)
        """
        let groups = try LyricsPipeline(splitBracketConfiguration).process(afterInterlude).document.groups
        XCTAssertEqual(groups.map(\.main.text), ["Lead", "(Ooh", "ooh)"])
    }

    // MARK: - Pipeline Presets Matrix

    func testPipelinePresetsRawStandardPlaybackMatrix() throws {
        let sample = """
        [offset:500]
        [00:01.00]作词：测试作者
        [00:03.00]Hello world
        [00:03.00]你好世界
        [00:06.00]Second line
        [00:06.00]第二行
        [00:30.00]After interlude
        """

        let raw = try LyricsPipeline(.raw).process(sample)
        XCTAssertEqual(raw.repairReport.appliedOffsetSeconds, 0)
        XCTAssertEqual(raw.cleanReport.foldedBilingualLineCount, 0)
        XCTAssertEqual(raw.document.groups.count, 6)
        XCTAssertTrue(raw.document.groups[0].main.range.isOpen)

        let standard = try LyricsPipeline(.standard).process(sample)
        XCTAssertEqual(standard.repairReport.appliedOffsetSeconds, 0.5, accuracy: 0.001)
        XCTAssertEqual(standard.cleanReport.foldedBilingualLineCount, 0)
        XCTAssertEqual(standard.cleanReport.removedLines.count, 0)
        XCTAssertEqual(standard.document.groups.count, 6)

        let playback = try LyricsPipeline(.playback).process(sample)
        XCTAssertEqual(playback.repairReport.appliedOffsetSeconds, 0.5, accuracy: 0.001)
        XCTAssertEqual(playback.cleanReport.foldedBilingualLineCount, 2)
        XCTAssertEqual(playback.cleanReport.removedLines.count, 1)
        XCTAssertEqual(playback.cleanReport.truncatedInterludeLineCount, 1)
        XCTAssertEqual(playback.document.groups.count, 3)
        XCTAssertEqual(playback.document.groups[0].main.text, "Hello world")
        XCTAssertEqual(playback.document.groups[0].main.translations.first?.text, "你好世界")
        XCTAssertLessThan(playback.document.groups[1].main.range.end ?? 999, 29.5)
    }

    func testPlaybackPreservesAuthoredSimultaneousVoices() throws {
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
          <body><div>
            <p ttm:agent="v1" begin="10s" end="13s">A1</p>
            <p ttm:agent="v2" begin="10s" end="14s">B1</p>
            <p ttm:agent="v1" begin="20s" end="23s">A2</p>
            <p ttm:agent="v2" begin="20s" end="24s">B2</p>
          </div></body>
        </tt>
        """
        let result = try LyricsPipeline().process(xml)
        XCTAssertEqual(result.cleanReport.foldedBilingualLineCount, 0)
        XCTAssertEqual(result.document.groups.map(\.main.text), ["A1", "B1", "A2", "B2"])
        XCTAssertEqual(result.document.groups.map(\.main.isDuet), [false, true, false, true])

        let prefixed = "[00:10]A: Hello\n[00:10]B: Hi\n[00:20]A: Again\n[00:20]B: Echo"
        XCTAssertEqual(try LyricsPipeline().process(prefixed).document.groups.count, 4)
    }

    func testFoldingProtectsExistingLayersBackgroundAndTimedSecondary() throws {
        let groups = (1...2).flatMap { i -> [LyricGroup] in
            let range = LyricRange(Double(i), Double(i + 1))
            return [LyricGroup(main: LyricLine(range: range, text: "Hello")),
                    LyricGroup(main: LyricLine(range: range, text: "Echo"))]
        }
        for change in 0...4 {
            var input = groups
            for i in [1, 3] {
                switch change {
                case 0: input[i].main.isDuet = true
                case 1: input[i].main.translations = [LyricTextLayer(text: "Existing")]
                case 2: input[i].background = input[i].main
                case 3: input[i].main.isWordTimed = true
                default: input[i].main.romanizations = [LyricTextLayer(text: "Existing")]
                }
            }
            let result = try LyricsPipeline().process(LyricsDocument(groups: input))
            XCTAssertEqual(result.document.groups.count, 4)
            XCTAssertEqual(result.cleanReport.foldedBilingualLineCount, 0)
        }
    }

    func testOverlapRepairLooksAheadOnlyWithinSameVoice() throws {
        func group(_ label: String, _ start: Double, _ end: Double, duet: Bool = false) -> LyricGroup {
            let range = LyricRange(start, end)
            return LyricGroup(main: LyricLine(
                range: range, words: [LyricWord(text: "Singing", range: range)],
                isWordTimed: true, isDuet: duet, agent: label
            ))
        }
        let doc = LyricsDocument(groups: [
            group("solo", 3, 6), group("guest", 4, 9), group("solo", 5, 8, duet: true),
            group("guest", 7, 8), group("solo", 9, 10),
        ])
        let untouched = try LyricsPipeline().process(doc)
        XCTAssertEqual(untouched.document, try LyricsPipeline(.init(repair: .init(fixOverlaps: false))).process(doc).document)
        XCTAssertEqual(untouched.repairReport.fixedOverlapCount, 0)

        var configuration = LyricsPipelineConfiguration.playback
        configuration.repair.clipAuthoredTails = true
        let result = try LyricsPipeline(configuration).process(doc)
        XCTAssertEqual(result.document.groups.map(\.main.range.end), [6, 7, 8, 8, 10])
        XCTAssertEqual(result.document.groups.map { $0.main.words.first?.range.end }, [6, 7, 8, 8, 10])
        XCTAssertEqual(result.repairReport.fixedOverlapCount, 1)
    }
}
