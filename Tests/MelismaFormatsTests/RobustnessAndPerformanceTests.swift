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

        // Self-cancel before invoking each API: this must not pass by racing its completion.
        let operations: [@Sendable () async throws -> Void] = [
            { _ = try await LyricsParser().parseAsync(lrc) },
            { _ = try await LyricsParser().parseAsync(Data(lrc.utf8)) },
            { _ = try await LyricsPipeline().processAsync(lrc) },
            { _ = try await LyricsPipeline().processAsync(Data(lrc.utf8)) },
        ]
        for operation in operations {
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                try await operation()
            }
            do {
                try await task.value
                XCTFail("A cancelled caller must not receive a successful result")
            } catch is CancellationError {}
        }
    }

    func testLargeFiniteTimesDoNotOverflow() throws {
        let yrc = "[\(Int.max),2000](\(Int.max),2000,0)Last"
        let parsed = try LyricsPipeline().process(yrc)
        XCTAssertEqual(parsed.document.groups.first?.main.text, "Last")
        XCTAssertFalse(try LyricsExporter().export(parsed.document, as: .lrcA2).isLossless)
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

    func testDeterministicFuzzInputsNeverCrashAndPreservePipelineInvariants() {
        struct SplitMix64 {
            var state: UInt64
            mutating func next() -> UInt64 {
                state &+= 0x9e3779b97f4a7c15
                var z = state
                z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
                z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
                return z ^ (z >> 31)
            }
            mutating func nextInt(_ upperBound: Int) -> Int {
                Int(next() % UInt64(upperBound))
            }
        }

        let tokenPool: [String] = [
            "[00:01.00]", "[99999999999:59.999]", "[-01:02.34]", "[00:00.000]",
            "<00:01.200>", "<00:00.000>", "(100,200,0)", "(9999999999,50)",
            "[1000,2000]", "[0,0]", "[offset:-9999999]", "[ti:Title]",
            "[Lyricify Quick Export]", "[lyrics: format@lrc]", "<QrcInfos>",
            "<tt xmlns=\"http://www.w3.org/ns/ttml\"><body><p begin=\"0s\" end=\"1s\">",
            "</p></body></tt>", "<!DOCTYPE tt>", "(", ")", "（", "）",
            "hello", "世界", "밤하늘", "العربية", "👩\u{200D}🎤", "e\u{0301}",
            "\u{FEFF}", "\r\n", "\n", "\0", "//comment", "作词：Test",
            String(repeating: "(", count: 32), String(repeating: "[", count: 32),
        ]

        var rng = SplitMix64(state: 0x4D65_6C69_736D_6101)
        let pipeline = LyricsPipeline(.playback)
        let exporter = LyricsExporter()
        var parsedCount = 0

        // 1. Random raw binary payloads (including BOM prefixes and invalid UTF-8).
        let prefixes: [[UInt8]] = [[], [0xEF, 0xBB, 0xBF], [0xFF, 0xFE], [0xFE, 0xFF]]
        for i in 0..<120 {
            var bytes = prefixes[i % prefixes.count]
            let count = rng.nextInt(256)
            bytes.reserveCapacity(bytes.count + count)
            for _ in 0..<count {
                bytes.append(UInt8(truncatingIfNeeded: rng.next()))
            }
            let data = Data(bytes)
            _ = LyricsTextDecoder.decode(data)
            if let result = try? pipeline.process(data) {
                parsedCount += 1
                verifyPipelineInvariants(result.document, exporter: exporter)
            }
        }

        // 2. Grammar-adjacent adversarial token soups across all 8 formats.
        for _ in 0..<240 {
            let lineCount = 1 + rng.nextInt(12)
            var lines: [String] = []
            lines.reserveCapacity(lineCount)
            for _ in 0..<lineCount {
                let parts = 1 + rng.nextInt(8)
                var line = ""
                for _ in 0..<parts {
                    line += tokenPool[rng.nextInt(tokenPool.count)]
                }
                lines.append(line)
            }
            let payload = lines.joined(separator: "\n")
            _ = LyricsFormatDetector.detect(in: payload)
            _ = LyricsFormatDetector.containsTimeTags(payload)
            if let result = try? pipeline.process(payload) {
                parsedCount += 1
                verifyPipelineInvariants(result.document, exporter: exporter)
            }
        }

        XCTAssertGreaterThan(parsedCount, 0, "Fuzz corpus should exercise successful pipeline paths too")
    }

    private func verifyPipelineInvariants(_ document: LyricsDocument, exporter: LyricsExporter) {
        var previousStart: Double = -.infinity
        for group in document.groups {
            let main = group.main
            XCTAssertTrue(main.range.start.isFinite && main.range.start >= 0)
            if let end = main.range.end {
                XCTAssertTrue(end.isFinite && end >= main.range.start)
            }
            XCTAssertGreaterThanOrEqual(main.range.start, previousStart)
            previousStart = main.range.start

            for word in main.words {
                XCTAssertTrue(word.range.start.isFinite && word.range.start >= 0)
                if let end = word.range.end {
                    XCTAssertTrue(end.isFinite && end >= word.range.start)
                }
            }
            if let bg = group.background {
                XCTAssertTrue(bg.range.start.isFinite && bg.range.start >= 0)
                if let end = bg.range.end {
                    XCTAssertTrue(end.isFinite && end >= bg.range.start)
                }
            }
        }

        // Exporting any repaired/cleaned document must never crash.
        for format in LyricsExportFormat.allCases {
            _ = try? exporter.export(document, as: format)
        }
    }
}
