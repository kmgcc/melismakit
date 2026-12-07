import Foundation
import XCTest
import MelismaFormats

final class TrackMergerTests: XCTestCase {
    private let parser = LyricsParser()
    private let merger = LyricsTrackMerger()

    func testFiveTierToleranceScoringAndEarlyPostInterludeFallback() throws {
        let original = """
        [01:26.700]Rush [01:27.990]over[01:28.650], [01:28.650]rush [01:29.820]over [01:30.240]me[01:31.530]
        [01:31.560]Cause [01:32.160]I [01:32.520]will [01:32.970]miss [01:33.480]you[01:35.400]
        [01:38.790]Cause [01:39.570]I [01:39.930]will [01:40.350]miss [01:40.830]you[01:42.690]
        [02:03.450]Hold [02:04.560]on[02:05.880]
        [02:08.280]Cause [02:09.150]I [02:09.840]will [02:09.930]miss [02:10.410]you[02:14.610]
        """
        let translation = """
        [01:26.572]就请奔向我吧 奔我而来
        [01:32.071]因为我会对你思念成疾
        [01:39.316]因为我难以将你忘怀
        [01:57.821]坚守此刻
        [02:01.071]因为我会对你深深思念
        """

        let sideTrack = LyricsSideTrackInput(
            source: .text(translation),
            mergeOptions: LyricsTrackMergeOptions(role: .translation, language: "zh-Hans")
        )
        let result = try LyricsPipeline(.playback).process(original, sideTracks: [sideTrack])
        XCTAssertEqual(result.mergeReports.first?.matchedCount, 5)
        XCTAssertEqual(result.mergeReports.first?.unmatchedSourceCount, 0)
        XCTAssertEqual(result.document.groups[3].main.translations.first?.text, "坚守此刻")
        XCTAssertEqual(result.document.groups[4].main.translations.first?.text, "因为我会对你深深思念")
    }

    func testSkipsCommentAndCreditLinesAndAppliesIndependentSideOffset() throws {
        let primary = try parser.parseDocument("""
        [00:10.00]First line[00:13.00]
        [00:15.00]Second line[00:18.00]
        """)
        let side = try parser.parseDocument("""
        [offset:1000]
        [00:01.00]作词：翻译作者
        [00:05.00]// 注释行
        [00:11.00]第一行译文
        [00:16.00]第二行译文
        [00:50.00]无法匹配的行
        """)

        let (merged, report) = merger.merge(
            side,
            into: primary,
            options: LyricsTrackMergeOptions(role: .translation, language: "zh")
        )
        XCTAssertEqual(report.skippedCommentOrCreditCount, 2)
        XCTAssertEqual(report.matchedCount, 2)
        XCTAssertEqual(report.unmatchedSourceCount, 1)
        XCTAssertEqual(merged.groups[0].main.translations.first?.text, "第一行译文")
        XCTAssertEqual(merged.groups[1].main.translations.first?.text, "第二行译文")
    }

    func testSplitsTrailingParentheticalTranslationOntoBackgroundVocals() throws {
        var config = LyricsPipelineConfiguration.playback
        config.clean.inferBracketBackground = true

        let orig = "[00:10.00]When [00:10.50]I [00:11.00]feel [00:11.50]lost [00:12.00](echo)[00:13.00]"
        let trans = "[00:10.00]当我感到迷茫 (回声)"

        let side = LyricsSideTrackInput(
            source: .text(trans),
            mergeOptions: LyricsTrackMergeOptions(role: .translation, language: "zh-Hans")
        )
        let result = try LyricsPipeline(config).process(orig, sideTracks: [side])

        XCTAssertEqual(result.document.groups[0].main.translations.first?.text, "当我感到迷茫")
        XCTAssertEqual(result.document.groups[0].background?.translations.first?.text, "回声")
    }

    func testCrossFormatMergeYRCPrimaryWithLRCTranslationAndRomanization() throws {
        let yrc = """
        [1000,2000](1000,1000,0)桜(2000,1000,0)色
        [4000,2000](4000,1000,0)舞う(5000,1000,0)ころ
        """
        let transLRC = """
        [00:01.00]樱花色
        [00:04.00]飞舞之时
        """
        let romanLRC = """
        [00:01.01]sakura iro
        [00:04.00]mau koro
        """

        let result = try LyricsPipeline(.playback).process(
            yrc,
            sideTracks: [
                LyricsSideTrackInput(
                    source: .text(transLRC),
                    mergeOptions: LyricsTrackMergeOptions(role: .translation, language: "zh-Hans")
                ),
                LyricsSideTrackInput(
                    source: .text(romanLRC),
                    mergeOptions: LyricsTrackMergeOptions(role: .romanization, language: "ja-Latn")
                ),
            ]
        )

        XCTAssertEqual(result.detectedFormat, .yrc)
        XCTAssertEqual(result.mergeReports.count, 2)
        XCTAssertEqual(result.mergeReports[0].matchedCount, 2)
        XCTAssertEqual(result.mergeReports[1].matchedCount, 2)
        XCTAssertEqual(result.document.groups[0].main.translations.first?.text, "樱花色")
        XCTAssertEqual(result.document.groups[0].main.romanizations.first?.text, "sakura iro")
        XCTAssertEqual(result.document.groups[1].main.romanizations.first?.language, "ja-Latn")
    }
}
