import Foundation
import XCTest
import MelismaFormats

final class ConversionRefinementTests: XCTestCase {
    private func process(
        _ text: String,
        sideTracks: [LyricsSideTrackInput] = [],
        _ adjust: (inout LyricsPipelineConfiguration) -> Void = { _ in }
    ) throws -> LyricsPipelineResult {
        var configuration = LyricsPipelineConfiguration.playback
        adjust(&configuration)
        return try LyricsPipeline(configuration).process(text, sideTracks: sideTracks)
    }

    private func ttml(_ document: LyricsDocument) throws -> String {
        try LyricsExporter().export(document, as: .ttml).text
    }

    /// Twelve plain lyric lines, one per second from 0:10, so later lines count as mid-song.
    private let verse = (0..<12).map { "[00:\(10 + $0).00]平凡歌词第\($0)句" }.joined(separator: "\n")

    // MARK: - 1. Sustained tails

    func testAuthoredTailsIntoTheNextLineAreKeptByDefault() throws {
        let sources = [
            "[1000,4000](1000,1000,0)Hold (2000,3000,0)on\n[3000,2000](3000,2000,0)Next",
            "[1000,4000]Hold (1000,1000)on(2000,3000)\n[3000,2000]Next(3000,2000)",
            "[4]Hold (1000,1000)on(2000,3000)\n[4]Next(3000,2000)",
            "[00:01.000]<00:01.000>Hold <00:02.000>on<00:05.000>\n[00:03.000]<00:03.000>Next<00:05.000>",
        ]
        for source in sources {
            for configuration in [LyricsPipelineConfiguration.standard, .playback] {
                let result = try LyricsPipeline(configuration).process(source)
                XCTAssertEqual(result.document.groups[0].main.words.last?.range, LyricRange(2, 5), source)
                XCTAssertEqual(result.document.groups[0].main.range.end, 5, source)
                XCTAssertEqual(result.repairReport.fixedOverlapCount, 0, source)
                XCTAssertEqual(try TTMLDecoder().decode(ttml(result.document)).groups[0].main.range.end, 5, source)
            }
            let clipped = try process(source) { $0.repair.clipAuthoredTails = true }
            XCTAssertEqual(clipped.document.groups[0].main.words.last?.range, LyricRange(2, 3), source)
            XCTAssertEqual(clipped.repairReport.fixedOverlapCount, 1, source)
        }
    }

    func testOverlapRepairStillFixesWordsWithinALineAndEstimatedEnds() throws {
        let within = try process("[1000,3000](1000,1500,0)One (2000,2000,0)two")
        XCTAssertEqual(within.document.groups[0].main.words[0].range, LyricRange(1, 2))
        XCTAssertEqual(within.repairReport.fixedOverlapCount, 1)

        func line(_ start: Double, _ end: Double, estimated: Bool) -> LyricGroup {
            let range = LyricRange(start, end)
            return LyricGroup(main: LyricLine(
                range: range, words: [LyricWord(text: "La", range: range)], isWordTimed: true, isEndEstimated: estimated
            ))
        }
        let document = LyricsDocument(groups: [line(1, 6, estimated: true), line(3, 8, estimated: false), line(5, 9, estimated: false)])
        let repaired = LyricsRepairer().repair(document)
        XCTAssertEqual(repaired.document.groups.map(\.main.range.end), [3, 8, 9])
        XCTAssertEqual(repaired.report.fixedOverlapCount, 1)
    }

    func testWordsStartingTogetherOrOutOfOrderKeepTheirAuthoredLength() throws {
        let sources = [
            "[1000,3000](1000,500,0)Feel (2000,1500,0)empty (2000,500,0)now",
            "[1000,3000](1000,500,0)Feel (2000,1500,0)empty(1800,500,0)(taste)",
        ]
        for source in sources {
            for clipAuthoredTails in [false, true] {
                let result = try process(source) { $0.repair.clipAuthoredTails = clipAuthoredTails }
                let word = result.document.groups[0].main.words.first { $0.text.hasPrefix("empty") }
                XCTAssertEqual(word?.range, LyricRange(2, 3.5), source)
                XCTAssertEqual(result.repairReport.fixedOverlapCount, 0, source)
                XCTAssertTrue(try ttml(result.document).contains(#"<span begin="00:02.000" end="00:03.500">empty"#), source)
            }
        }

        // A partial overlap next to simultaneous words is still clipped.
        let mixed = try process("[1000,3000](1000,1500,0)Feel (2000,1500,0)empty (2000,500,0)now")
        XCTAssertEqual(mixed.document.groups[0].main.words.first?.range, LyricRange(1, 2))
        XCTAssertEqual(mixed.repairReport.fixedOverlapCount, 1)

        // The word ending last need not be the last word; line and word bounds stay consistent.
        let tail = sources[0] + "\n[3000,1000](3000,1000,0)Next"
        XCTAssertEqual(try process(tail).document.groups[0].main.range.end, 4)
        let clipped = try process(tail) { $0.repair.clipAuthoredTails = true }.document.groups[0].main
        XCTAssertEqual(clipped.words.first { $0.text.hasPrefix("empty") }?.range, LyricRange(2, 3))
        XCTAssertEqual(clipped.range.end, 3)
    }

    // MARK: - 2. Single-word lines

    func testSingleWordLinesSweepInWordTimedLRC() throws {
        let result = try process("""
        [00:01.00]Hello [00:01.50]world[00:02.00]
        [00:03.00]Yeah[00:04.00]
        [00:05.00]Closed below
        [00:06.00]
        [00:07.00]Open
        """)
        XCTAssertEqual(result.document.groups.map(\.main.isWordTimed), [true, true, true, false])
        XCTAssertTrue(try ttml(result.document).contains(#"<span begin="00:03.000" end="00:04.000">Yeah</span>"#))
        XCTAssertFalse(try ttml(result.document).contains(">Open</span>"))
    }

    func testLineTimedLRCWithEndTagsStaysLineTimed() throws {
        let lineTimed = "[00:01.00]Hello world[00:02.00]\n[00:03.00]Yeah[00:04.00]"
        XCTAssertEqual(try process(lineTimed).document.groups.map(\.main.isWordTimed), [false, false])

        // One stray word-timed line does not make a line-timed song sweep.
        let stray = lineTimed + "\n[00:05.00]And now this[00:06.00]\n[00:07.00]Just [00:07.50]one[00:08.00]"
        XCTAssertEqual(try process(stray).document.groups.map(\.main.isWordTimed), [false, false, false, true])
    }

    func testClosedTranslationsInWordTimedLRCStillFold() throws {
        let result = try process("""
        [00:01.00]Hello [00:01.50]world[00:02.00]
        [00:01.00]你好世界[00:02.00]
        [00:03.00]Yeah[00:04.00]
        [00:03.00]耶[00:04.00]
        """)
        XCTAssertEqual(result.document.groups.map(\.main.isWordTimed), [true, true])
        XCTAssertEqual(result.document.groups.map { $0.main.translations.map(\.text) }, [["你好世界"], ["耶"]])
    }

    func testSingleWordBracketBackgroundKeepsWordTimingUnlessItsEndIsEstimated() throws {
        func background(_ text: String) throws -> LyricLine {
            try XCTUnwrap(process(text) { $0.clean.inferBracketBackground = true }.document.groups[0].background)
        }
        let closed = try background("[00:01.00]Hello [00:01.50]world [00:02.00](echo)[00:03.00]")
        XCTAssertTrue(closed.isWordTimed)
        XCTAssertEqual(closed.range, LyricRange(2, 3))

        XCTAssertFalse(try background("[00:01.00]Hello [00:01.50]world [00:02.00](echo)").isWordTimed)

        // Only the last word's end is unknown here.
        let middle = try background("[00:01.00]Hello [00:02.00](echo) [00:03.00]world")
        XCTAssertTrue(middle.isWordTimed)
        XCTAssertFalse(middle.isEndEstimated)

        XCTAssertFalse(try background("[00:01.00]Hello world (echo)[00:03.00]").isWordTimed)
    }

    // MARK: - 3. Unreadable side tracks

    func testUnreadableSideTrackIsSkippedAndReported() throws {
        let tracks = [
            LyricsSideTrackInput(source: .text("没有时间轴的译文"), mergeOptions: .init(role: .translation)),
            LyricsSideTrackInput(source: .text("[00:01.00]halo"), mergeOptions: .init(role: .romanization)),
            LyricsSideTrackInput(source: .data(Data()), mergeOptions: .init(role: .translation)),
        ]
        let result = try process("[00:01.00]Hello\n[00:03.00]World", sideTracks: tracks)
        XCTAssertEqual(result.document.groups.map(\.main.text), ["Hello", "World"])
        XCTAssertEqual(result.document.groups[0].main.romanizations.map(\.text), ["halo"])
        XCTAssertEqual(result.skippedSideTracks, [
            LyricsSkippedSideTrack(index: 0, role: .translation, error: .missingTimeline),
            LyricsSkippedSideTrack(index: 2, role: .translation, error: .emptyInput),
        ])
        XCTAssertEqual(result.mergeReports.map(\.matchedCount), [0, 1, 0])

        // The primary track still has to be readable.
        XCTAssertThrowsError(try process("没有时间轴", sideTracks: tracks)) {
            XCTAssertEqual($0 as? LyricsFormatError, .missingTimeline)
        }
    }

    // MARK: - 4. Vocal-part labels

    func testVocalPartLabelsSurviveBetweenLyricLines() throws {
        let result = try process("""
        [00:01.00]作词：张三
        [00:02.00]主唱：李四
        \(verse)
        [00:30.00]主唱：我们一起走
        [00:31.00]歌手甲：向前走
        [00:32.00]和声：啦啦啦
        [00:33.00]最后一句
        [00:40.00]和声：王五
        """)
        XCTAssertEqual(result.cleanReport.removedLines.map(\.text), ["作词：张三", "主唱：李四", "和声：王五"])
        XCTAssertEqual(result.document.groups.count, 16)
    }

    func testVocalPartLabelsEarlyInAShortSongSurvive() throws {
        let result = try process("[00:01.00]第一句\n[00:03.00]和声：啦啦啦\n[00:05.00]第三句")
        XCTAssertEqual(result.document.groups.count, 3)
    }

    func testOtherCreditsAndMixedCreditBlocksAreStillRemovedMidSong() throws {
        let result = try process("""
        \(verse)
        [00:30.00]吉他：张三
        [00:31.00]继续歌唱
        [00:32.00]和声编写：李四
        [00:33.00]继续歌唱
        [00:34.00]主唱：王五
        [00:35.00]和声：王五
        [00:36.00]录音师：赵六
        [00:37.00]继续歌唱
        [00:38.00]和声：张三 作词：李四
        [00:39.00]最后一句
        """)
        XCTAssertEqual(result.cleanReport.removedLines.map(\.text),
                       ["吉他：张三", "和声编写：李四", "主唱：王五", "和声：王五", "录音师：赵六", "和声：张三 作词：李四"])
    }

    // MARK: - 5. Corrupt timestamps

    func testCorruptTimestampDropsOnlyItsOwnLine() throws {
        let source = "[00:01.00]One\n[00:03.00]Two\n[9000000000000000:00.00]Bad\n[00:05.00]Three"
        for configuration in [LyricsPipelineConfiguration.standard, .playback] {
            let result = try LyricsPipeline(configuration).process(source)
            XCTAssertEqual(result.document.groups.map(\.main.text), ["One", "Two", "Three"])
            XCTAssertEqual(result.repairReport.droppedImplausibleLineCount, 1)
            let decoded = try TTMLDecoder().decode(ttml(result.document))
            XCTAssertEqual(decoded.groups.map(\.main.range.start), [1, 3, 5])
            XCTAssertLessThan(try XCTUnwrap(decoded.groups[2].main.range.end), 15)
        }

        // Without repair the line stays, and the export still has to be readable.
        let raw = try LyricsPipeline(.raw).process(source).document
        let decoded = try TTMLDecoder().decode(ttml(raw))
        XCTAssertEqual(decoded.groups.count, 4)
        XCTAssertEqual(decoded.groups[0].main.range, LyricRange(1, 3))
    }

    func testCorruptEndsAndWordsAreTreatedAsMissing() throws {
        let line = try process("[00:01.00]One[9000000000000000:00.00]\n[00:04.00]Two").document.groups[0].main
        XCTAssertEqual(line.range, LyricRange(1, 4))
        XCTAssertTrue(line.isEndEstimated)

        let words = try process("[00:01.00]One [9000000000000000:00.00]two [00:03.00]three[00:04.00]").document.groups[0].main
        XCTAssertEqual(words.range, LyricRange(1, 4))
        XCTAssertTrue(words.words.allSatisfy { $0.range.isClosed && $0.range.start >= 1 && ($0.range.end ?? .infinity) <= 4 })
    }

    func testDocumentWithOnlyCorruptTimestampsStaysReadable() throws {
        let result = try process("[9000000000000000:00.00]A\n[9000000000000001:00.00]B")
        XCTAssertEqual(result.document.groups.count, 2)
        XCTAssertEqual(try TTMLDecoder().decode(ttml(result.document)).groups.count, 2)
    }

    func testEveryExtremeTimeCombinationExportsReadableTTML() throws {
        let times = [0, 1_500, 360_000_001, 9_000_000_000_000_000, Int.max]
        func tag(_ ms: Int) -> String { "\(ms / 60_000):\(String(format: "%02d.%03d", ms % 60_000 / 1000, ms % 1000))" }
        for a in times { for b in times { for c in times {
            let sources = [
                "[1000,1000](1000,1000,0)One\n[\(a),\(b)](\(c),\(b),0)Two(\(a),\(c),0)more\n[4000,1000](4000,1000,0)Three",
                "[1000,1000]One(1000,1000)\n[\(a),\(b)]Two (\(c),\(b))more(\(b),\(a))\n[4000,1000]Three(4000,1000)",
                "[1000,2000]One\n[\(a),\(b)]Two\n[\(c),\(a)](Three)\n[4000,5000]Four",
                "[00:01.00]One\n[\(tag(a))]Two [\(tag(b))]more[\(tag(c))]\n[\(tag(b))]Yeah[\(tag(c))]\n[00:04.00]Three",
                "[00:01.00]One\n[\(tag(a))]<\(tag(b))>Two <\(tag(c))>more\n[00:04.00]Three",
            ]
            for source in sources {
                for configuration in [LyricsPipelineConfiguration.raw, .standard, .playback] {
                    let document = try LyricsPipeline(configuration).process(source).document
                    let decoded = try TTMLDecoder().decode(ttml(document))
                    XCTAssertTrue(decoded.groups.contains { $0.main.text == "One" && $0.main.range.start == 1 }, source)
                }
            }
        } } }
    }

    func testCorruptOffsetIsIgnored() throws {
        let result = try process("[offset:-900000000000000000]\n[00:01.00]One\n[00:03.00]Two")
        XCTAssertEqual(result.document.groups.map(\.main.range.start), [1, 3])
    }

    // MARK: - 6. Instrumental placeholder

    func testContentSeparatesLyricsPlaceholderAndEmpty() throws {
        let lyrics = try process("[00:01.00]Hello")
        XCTAssertEqual(lyrics.content, .lyrics(lyrics.document))
        XCTAssertEqual(try process("[00:00.00]纯音乐，请欣赏").content, .instrumentalPlaceholder)
        XCTAssertEqual(try process("[00:00.00]作词：张三").content, .empty)

        let kept = try process("[00:00.00]纯音乐，请欣赏") { $0.clean.dropInstrumentalPlaceholder = false }
        XCTAssertEqual(kept.document.groups.count, 1)
        XCTAssertEqual(kept.content, .instrumentalPlaceholder)

        let converted = try LyricsConverter.convert("[00:00.00]纯音乐，请欣赏", to: .ttml, configuration: .playback)
        XCTAssertEqual(converted.content, .instrumentalPlaceholder)
    }

    // MARK: - 7. Final line length and triples

    func testFinalLineAndWordLengthFollowTheText() throws {
        func finalEnd(_ text: String) throws -> Double {
            try XCTUnwrap(TTMLDecoder().decode(ttml(process("[00:01.00]前一句\n[00:03.00]\(text)").document)).groups[1].main.range.end)
        }
        XCTAssertEqual(try finalEnd("走"), 5.5, accuracy: 0.001)
        XCTAssertEqual(try finalEnd("阖上眼我就是 自由灵魂"), 3 + 10 * 0.35 + 1.2, accuracy: 0.001)
        XCTAssertEqual(try finalEnd(String(repeating: "唱", count: 60)), 11, accuracy: 0.001)

        func finalWord(_ text: String, minimum: Double = 0.5) throws -> LyricRange? {
            try process(text) { $0.repair.fallbackLastWordDuration = minimum }.document.groups[0].main.words.last?.range
        }
        XCTAssertEqual(try finalWord("[00:01.00]One [00:02.00]day"), LyricRange(2, 2.5))
        XCTAssertEqual(try XCTUnwrap(finalWord("[00:01.00]One [00:02.00]unbelievable")?.end), 2 + 5 * 0.35, accuracy: 0.001)
        XCTAssertEqual(try finalWord("[00:01.00]One [00:02.00]day", minimum: 2), LyricRange(2, 4))
        // An estimate never runs into the next line.
        XCTAssertEqual(try finalWord("[00:01.00]One [00:02.00]unbelievable\n[00:02.80]Next"), LyricRange(2, 2.8))
    }

    private func triples(_ lines: [[String]]) -> String {
        lines.enumerated().flatMap { index, rows in rows.map { "[00:\(10 + index * 4).00]\($0)" } }.joined(separator: "\n")
    }

    func testFoldsOriginalRomanizationTranslationInEitherOrder() throws {
        let rows = [
            ["桜が咲く頃に", "sakura ga saku koro ni", "樱花盛开的时候"],
            ["君を待っている", "kimi wo matte iru", "我在等待着你"],
            ["ずっとここで", "zutto koko de", "一直在这里"],
            ["Baby I love you", "Baby I love you", "宝贝我爱你"],
        ]
        for order in [[0, 1, 2], [0, 2, 1]] {
            let source = triples(rows.map { row in order.map { row[$0] } }) + "\n[00:50.00]終わり\n[00:50.00]结束"
            let result = try process(source) { $0.clean.pairedBilingualTranslationLanguage = "zh-Hans" }
            XCTAssertEqual(result.document.groups.map(\.main.text), rows.map { $0[0] } + ["終わり"])
            XCTAssertEqual(result.document.groups.map { $0.main.translations.map(\.text) }, rows.map { [$0[2]] } + [["结束"]])
            XCTAssertEqual(result.document.groups.map { $0.main.romanizations.map(\.text) },
                           rows.prefix(3).map { [$0[1]] } + [[], []])
            XCTAssertEqual(result.document.groups[0].main.translations[0].language, "zh-Hans")
            XCTAssertEqual(result.cleanReport.foldedRomanizationLineCount, 4)
            XCTAssertEqual(result.cleanReport.foldedBilingualLineCount, 5)
        }
    }

    func testFoldsKoreanAndEnglishTranslationTriples() throws {
        let result = try process(triples([
            ["너를 사랑해", "neoreul saranghae", "I love you with all my heart"],
            ["기다리고 있어", "gidarigo isseo", "Still waiting right where we first met"],
            ["돌아와 줘", "dorawa jwo", "Won't you come back"],
        ]))
        XCTAssertEqual(result.document.groups.count, 3)
        XCTAssertEqual(result.document.groups[1].main.romanizations.map(\.text), ["gidarigo isseo"])
        XCTAssertEqual(result.document.groups[1].main.translations.map(\.text), ["Still waiting right where we first met"])
    }

    func testFoldsWordTimedRomanization() throws {
        let result = try process("""
        [00:10.00]桜[00:11.00]が[00:12.00]
        [00:10.00]sakura [00:11.00]ga[00:12.00]
        [00:10.00]樱花
        [00:14.00]君[00:15.00]を[00:16.00]
        [00:14.00]kimi [00:15.00]wo[00:16.00]
        [00:14.00]将你
        """)
        XCTAssertEqual(result.document.groups.count, 2)
        XCTAssertEqual(result.document.groups[0].main.romanizations.first?.words.map(\.range.start), [10, 11])
        XCTAssertEqual(result.document.groups[1].main.translations.map(\.text), ["将你"])
    }

    func testOrdinarySimultaneousLinesAreNotTriples() throws {
        let cases: [[[String]]] = [
            // Three voices in one language, or in several.
            [["我往前走", "你向后退", "他在原地"], ["风在吹着", "雨在下着", "雪在飘着"]],
            [["我爱你", "I want the world", "我也爱你"], ["别离开", "Stand by my heart", "不会离开"]],
            // Repeated and interchangeable ad-libs.
            [["我爱你", "la la la", "别离开"], ["往前走", "la la la", "不回头"]],
            [["我爱你", "la la la", "na na na"], ["往前走", "ha ha ha", "wo o wo"]],
            // Latin originals have no romanization.
            [["Hold on", "la la la", "坚持住"], ["Let go", "na na na", "放开手"]],
            // A single triple is not a pattern.
            [["桜が咲く", "sakura ga saku", "樱花盛开"], ["君を待つ"]],
        ]
        for rows in cases {
            let result = try process(triples(rows))
            XCTAssertEqual(result.document.groups.count, rows.flatMap { $0 }.count, "\(rows)")
            XCTAssertEqual(result.cleanReport.foldedRomanizationLineCount, 0)
        }
    }

    // MARK: - 8. Platform notices

    func testPlatformNoticesAreRemovedAnywhere() throws {
        let notices = [
            "本歌词由文曲AI生成", "以上翻译由 AI 大模型提供，仅供参考", "AI生成歌词", "歌词仅供参考",
            "10亿现金激励，千亿流量扶持！", "Lyrics generated by AI", "仅供学习交流使用",
            "本歌曲来自〖网易音乐人〗", "本歌曲来自【某某计划】", "该作品来自网易云音乐人", "以上歌词来自QQ音乐",
            "合作：someone＠example.com", "商务合作: some.one@mail.example.com",
        ]
        for notice in notices {
            for source in ["[00:00.00]\(notice)\n\(verse)", "\(verse)\n[00:30.00]\(notice)\n[00:40.00]最后一句", "\(verse)\n[00:40.00]\(notice)"] {
                let result = try process(source)
                XCTAssertEqual(result.cleanReport.removedLines.map(\.text), [notice])
                XCTAssertEqual(result.cleanReport.removedLines.first?.reason, .creditLine)
            }
            let kept = try process("[00:00.00]\(notice)\n\(verse)") { $0.clean.stripCreditLines = false }
            XCTAssertTrue(kept.cleanReport.removedLines.isEmpty)
        }
        XCTAssertEqual(try process("[00:00.00]本歌词由文曲AI生成\n[00:01.00]仅供参考\n[00:02.00]纯音乐，请欣赏").content, .instrumentalPlaceholder)
    }

    func testSourceNoticeDoesNotShieldTheClosingCredits() throws {
        let result = try process("""
        [02:54.690]面朝大海春暖花开[03:28.920]
        [03:28.920]和音：福禄寿/汪拾米[03:36.920]
        [03:36.920]本歌曲来自〖网易音乐人〗[03:37.920]
        [03:37.920]10亿现金激励，千亿流量扶持！[03:38.920]
        [03:38.920]合作：st399＠vip.163.com[03:44.920]
        """)
        XCTAssertEqual(result.document.groups.map(\.main.text), ["面朝大海春暖花开"])
        XCTAssertEqual(result.cleanReport.removedLines.count, 4)
    }

    func testLyricsResemblingNoticesAreKept() throws {
        let lyrics = [
            "我的爱仅供参考", "仅供参考", "给我一亿个理由", "你说歌词太伤人", "We wait again in the rain",
            "机器人也会流泪", "车流量太大的街口", "AI", "Lyrics in my head",
            "我来自远方", "这首歌来自我的心", "本歌曲来自心底的呐喊", "这音乐来自【远方】", "你来自网易音乐人", "来自〖故乡〗的风",
            "写信到 someone＠example.com 告诉我", "他说：见我＠老地方",
        ]
        let source = verse + "\n" + lyrics.enumerated().map { "[00:\(30 + $0).00]\($1)" }.joined(separator: "\n") + "\n[00:50.00]最后一句"
        XCTAssertEqual(try process(source).cleanReport.removedLines.map(\.text), [])
    }

    func testCustomNoticesApplyToLyricsAndTranslations() throws {
        let source = "\(verse)\n[00:30.00]欢迎加入 某某 歌友会！\n[00:31.00]QQ群 123456\n[00:40.00]最后一句"
        XCTAssertEqual(try process(source).cleanReport.removedLines.count, 0)

        let side = LyricsSideTrackInput(source: .text("[00:10.00]Line\n[00:11.00]某某歌友会"), mergeOptions: .init(role: .translation))
        let result = try process(source, sideTracks: [side]) {
            $0.clean.creditRules.additionalNoticePhrases = ["某某歌友会"]
            $0.clean.creditRules.additionalNoticePatterns = [#"QQ群\s*\d+"#, "(unclosed"]
        }
        XCTAssertEqual(result.cleanReport.removedLines.count, 2)
        XCTAssertEqual(result.mergeReports[0].skippedCommentOrCreditCount, 1)

        let off = try process("\(verse)\n[00:30.00]本歌词由AI生成\n[00:40.00]最后一句") {
            $0.clean.creditRules.removePlatformNotices = false
        }
        XCTAssertEqual(off.cleanReport.removedLines.count, 0)
    }

    // MARK: - 9. Credit keywords

    func testAdditionalAndExcludedCreditKeywords() throws {
        let source = """
        [00:01.00]编舞：张三
        \(verse)
        [00:30.00]编舞指导：李四
        [00:31.00]继续歌唱
        [00:32.00]吉他：王五
        [00:33.00]最后一句
        [00:40.00]和声：啦啦啦
        [00:41.00]和声编写：赵六
        """
        XCTAssertEqual(try process(source).cleanReport.removedLines.map(\.text), ["吉他：王五", "和声：啦啦啦", "和声编写：赵六"])

        let result = try process(source) {
            $0.clean.creditRules.additionalKeywords = ["编 舞"]
            $0.clean.creditRules.excludedKeywords = ["和声", "吉他："]
        }
        XCTAssertEqual(result.cleanReport.removedLines.map(\.text), ["编舞：张三", "编舞指导：李四", "和声编写：赵六"])
    }

    func testExcludingWatermarkKeywords() throws {
        let source = "[00:01.00]Meet me @ the Studio\n\(verse)"
        XCTAssertEqual(try process(source).cleanReport.removedLines.count, 1)
        let result = try process(source) { $0.clean.creditRules.excludedKeywords = ["@", "studio"] }
        XCTAssertEqual(result.cleanReport.removedLines.count, 0)
    }

    // MARK: - Compatibility

    func testReportsEncodedByEarlierVersionsStillDecode() throws {
        func removing<T: Codable>(_ key: String, from value: T) throws -> T {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
            XCTAssertNotNil(object.removeValue(forKey: key))
            return try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: object))
        }
        let clean = LyricsCleanReport(isInstrumentalPlaceholder: true, foldedBilingualLineCount: 2)
        XCTAssertEqual(try removing("foldedRomanizationLineCount", from: clean), clean)
        let repair = LyricsRepairReport(appliedOffsetSeconds: 0.5, fixedOverlapCount: 3)
        XCTAssertEqual(try removing("droppedImplausibleLineCount", from: repair), repair)
    }
}
