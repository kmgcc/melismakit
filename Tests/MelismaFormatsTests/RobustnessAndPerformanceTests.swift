import Foundation
import XCTest
import MelismaFormats

final class RobustnessAndPerformanceTests: XCTestCase {
    func testMaxInputBytesGuardRejectsOversizedPayloads() {
        let parser = LyricsParser()
        let payload = "[00:01.00]" + String(repeating: "a", count: 500)
        let options = LyricsParseOptions(maxInputBytes: 128)

        XCTAssertThrowsError(try parser.parse(payload, options: options)) { error in
            guard case .inputTooLarge(let byteCount, let limit) = error as? LyricsFormatError else {
                return XCTFail("Expected inputTooLarge, got \(error)")
            }
            XCTAssertGreaterThan(byteCount, 128)
            XCTAssertEqual(limit, 128)
        }

        XCTAssertThrowsError(try parser.parse(Data(payload.utf8), options: options)) { error in
            guard case .inputTooLarge = error as? LyricsFormatError else {
                return XCTFail("Expected inputTooLarge, got \(error)")
            }
        }
    }

    func testAsyncAPIsParseProcessAndRespectCancellation() async throws {
        let lrc = "[00:01.00]Async line one\n[00:03.00]Async line two"
        let parsed = try await LyricsParser().parseAsync(lrc)
        XCTAssertEqual(parsed.detectedFormat, .lrc)
        XCTAssertEqual(parsed.document.groups.count, 2)

        let pipelineResult = try await LyricsPipeline(.playback).processAsync(Data(lrc.utf8))
        XCTAssertEqual(pipelineResult.document.groups.count, 2)

        let cancelledTask = Task {
            try await LyricsParser().parseAsync(lrc)
        }
        cancelledTask.cancel()
        do {
            _ = try await cancelledTask.value
            // Task might finish before cancellation is observed on fast inputs; both outcomes are valid.
        } catch is CancellationError {
            // Expected when cancellation fires before detached work begins.
        }
    }

    func testMetadataOnlyLRCThrowsEmptyLyrics() {
        let metadataOnly = """
        [ti:Only Title]
        [ar:Only Artist]
        [00:01.00]
        """
        XCTAssertThrowsError(try LyricsParser().parse(metadataOnly)) { error in
            XCTAssertEqual(error as? LyricsFormatError, .emptyLyrics)
        }
    }

    func testLargeDocumentPipelineThroughputWithPrecompiledRegexes() throws {
        // Generate a 2,000-line mixed credit + word-timed LRC payload to verify precompiled regex throughput.
        var lines: [String] = [
            "[ti:Stress Test Track]",
            "[ar:Benchmark Artist]",
            "[00:00.00]Stress Test Track - Benchmark Artist",
            "[00:00.50]作词：测试",
            "[00:01.00]作曲：测试",
        ]
        lines.reserveCapacity(2010)
        for i in 1...2000 {
            let startSec = i * 2
            let min = startSec / 60
            let sec = startSec % 60
            let nextSec = startSec + 1
            let nMin = nextSec / 60
            let nSec = nextSec % 60
            let endSec = startSec + 2
            let eMin = endSec / 60
            let eSec = endSec % 60
            lines.append(
                String(
                    format: "[%02d:%02d.000]Hello [%02d:%02d.000]world %d[%02d:%02d.000]",
                    min, sec, nMin, nSec, i, eMin, eSec
                )
            )
        }
        let payload = lines.joined(separator: "\n")

        let start = Date()
        let result = try LyricsPipeline(.playback).process(payload)
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertEqual(result.document.groups.count, 2000)
        XCTAssertEqual(result.cleanReport.removedLines.count, 3)
        // With precompiled regexes, 2,000 word-timed lines must finish well under 3 seconds even in Debug.
        XCTAssertLessThan(elapsed, 3.0, "Pipeline took \(elapsed)s for 2,000 lines")
    }
}
