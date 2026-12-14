import Foundation
import MelismaFormats
import MelismaModel
import XCTest

final class LyricsConverterTests: XCTestCase {
    private let sampleLRC = """
    [ti:Test Song]
    [ar:Test Artist]
    [00:01.00]作词：测试作者
    [00:05.00]First line of lyrics
    [00:10.00]Second line of lyrics
    """

    private let sampleWordTimedYRC = """
    [0,5000](0,1000,0)Hel(1000,1000,0)lo (2000,3000,0)world
    [5500,4500](5500,1500,0)Next (7000,3000,0)line
    """

    func testDefaultConversionPreservesCreditLinesWithoutSemanticDeletion() throws {
        let result = try LyricsConverter.convert(sampleLRC, to: .ttml)

        XCTAssertEqual(result.format, .ttml)
        XCTAssertEqual(result.detectedFormat, .lrc)
        XCTAssertEqual(result.document.groups.count, 3)
        XCTAssertTrue(result.pipelineResult.cleanReport.removedLines.isEmpty)
        XCTAssertTrue(result.text.contains("作词：测试作者"))
        XCTAssertTrue(result.text.contains("First line of lyrics"))
        XCTAssertTrue(result.text.contains("Second line of lyrics"))
        // LRC's final line is open-ended; TTML export reports auto-closing it.
        XCTAssertEqual(result.diagnostics.map(\.kind), [.openLineAutoClosed])

        // Closed word-timed YRC -> TTML exports losslessly.
        let yrcToTTML = try LyricsConverter.convert(sampleWordTimedYRC, to: .ttml)
        XCTAssertEqual(yrcToTTML.detectedFormat, .yrc)
        XCTAssertTrue(yrcToTTML.isLossless)
        XCTAssertTrue(yrcToTTML.diagnostics.isEmpty)
    }

    func testPlaybackPresetAllowsExplicitCreditRemoval() throws {
        let result = try LyricsConverter.convert(
            sampleLRC,
            to: .ttml,
            configuration: .playback
        )

        XCTAssertEqual(result.pipelineResult.cleanReport.removedLines.count, 1)
        XCTAssertEqual(result.document.groups.count, 2)
        XCTAssertFalse(result.text.contains("作词：测试作者"))
    }

    func testLossyConversionReportsDiagnostics() throws {
        let result = try LyricsConverter.convert(sampleWordTimedYRC, to: .lrc)

        XCTAssertEqual(result.detectedFormat, .yrc)
        XCTAssertEqual(result.format, .lrc)
        XCTAssertFalse(result.isLossless)
        XCTAssertTrue(result.diagnostics.contains { $0.kind == .wordTiming })
        XCTAssertTrue(result.text.contains("Hello world"))
    }

    func testDataInputAndSideTrackMerge() throws {
        let primaryData = Data("[00:01.00]Hello\n[00:05.00]World\n".utf8)
        let translation = LyricsSideTrackInput(
            source: .text("[00:01.00]你好\n[00:05.00]世界\n"),
            mergeOptions: LyricsTrackMergeOptions(role: .translation, language: "zh-Hans")
        )

        let converter = LyricsConverter(
            configuration: .standard,
            exportOptions: LyricsExportOptions(prettyPrintXML: true)
        )
        let result = try converter.convert(primaryData, to: .ttml, sideTracks: [translation])

        XCTAssertEqual(result.detectedFormat, .lrc)
        XCTAssertEqual(result.pipelineResult.mergeReports.count, 1)
        XCTAssertEqual(result.document.groups.first?.main.translations.first?.text, "你好")
        XCTAssertTrue(result.text.contains("你好"))
        XCTAssertTrue(result.text.contains("\n"))
    }

    func testConvertAsyncMatchesSyncAndHonorsCancellation() async throws {
        let syncResult = try LyricsConverter.convert(sampleLRC, to: .ttml)
        let asyncStringResult = try await LyricsConverter.convertAsync(sampleLRC, to: .ttml)
        let asyncDataResult = try await LyricsConverter.convertAsync(Data(sampleLRC.utf8), to: .ttml)

        XCTAssertEqual(asyncStringResult, syncResult)
        XCTAssertEqual(asyncDataResult, syncResult)

        let cancelledTask = Task {
            try await Task.sleep(nanoseconds: 50_000_000)
            return try await LyricsConverter.convertAsync(sampleLRC, to: .ttml)
        }
        cancelledTask.cancel()
        do {
            _ = try await cancelledTask.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected.
        }
    }
}
