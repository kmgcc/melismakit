import Foundation
import XCTest
import MelismaFormats

/// These are existing 1.x client switches without a default. Extending either enum would
/// fail the consumer at compile time, even if all runtime parsing tests remained green.
final class ImportCompatibilityTests: XCTestCase {
    private func formatName(_ value: LyricsFormat) -> String {
        switch value {
        case .ttml: return "ttml"
        case .lrc: return "lrc"
        case .lrcA2: return "lrcA2"
        case .yrc: return "yrc"
        case .qrc: return "qrc"
        case .lys: return "lys"
        case .lyl: return "lyl"
        case .lqe: return "lqe"
        }
    }

    private func errorCategory(_ value: LyricsFormatError) -> String {
        switch value {
        case .emptyInput, .inputTooLarge, .unreadableEncoding: return "bytes"
        case .missingTimeline, .unrecognizedFormat, .emptyLyrics, .ttmlDecoding: return "parse"
        case .unsupportedExportFormat: return "export"
        }
    }

    func testOriginalEnumContractsAndDetectionOrderAreUnchanged() {
        XCTAssertEqual(LyricsFormat.allCases.map(formatName), ["ttml", "lrc", "lrcA2", "yrc", "qrc", "lys", "lyl", "lqe"])
        XCTAssertEqual(errorCategory(.unrecognizedFormat), "parse")
        XCTAssertEqual(LyricsFormatDetector.detectionOrder, [.ttml, .lqe, .yrc, .qrc, .lys, .lyl, .lrcA2, .lrc])
        let tagged = "[2500,450]<0,200,0>sample"
        XCTAssertEqual(LyricsFormatDetector.detect(in: tagged), .lyl)
        XCTAssertEqual(LyricsFormatDetector.detectInputFormat(in: tagged), .krc)
        XCTAssertNil(LyricsFormatDetector.detect(in: "WEBVTT"))
        XCTAssertEqual(LyricsFormatDetector.detectInputFormat(in: "WEBVTT"), .webVTT)
        for format in LyricsFormat.allCases {
            let profile = LyricsInputFormat(format)
            XCTAssertEqual(profile.legacyFormat, format)
            XCTAssertEqual(profile.identifier, format.rawValue)
            XCTAssertEqual(profile.supportsWordTiming, format.supportsWordTiming)
            // The additive input profile knows an extra filename; the 1.x enum must not change.
            XCTAssertEqual(profile.fileExtensions, format.fileExtensions + (format == .lrcA2 ? ["alrc"] : []))
        }
    }

    func testImportKeepsPreciseProvenanceThroughRepairAndConversion() throws {
        let source = "1\n00:00:01,200 --> 00:00:02,500\nExample"
        let imported = try LyricsImporter().parse(source)
        let pipeline = try LyricsPipeline(.standard).process(imported: imported)
        let converted = try LyricsConverter().convert(imported: imported, to: .lrc)
        XCTAssertEqual(imported.format, .srt)
        XCTAssertEqual(pipeline.inputFormat, .srt)
        XCTAssertEqual(converted.inputFormat, .srt)
        XCTAssertNil(pipeline.detectedFormat)
        XCTAssertNil(converted.detectedFormat)
        XCTAssertEqual(converted.document, pipeline.document)
        XCTAssertEqual(converted.document.metadata[LyricsMetadataKey.sourceFormat], ["srt"])
        XCTAssertNil(try LyricsPipeline(.raw).process(imported.document).inputFormat)
    }

    func testClassicImportsAndPreciseErrorsStaySeparate() throws {
        let data = Data("[00:01.00]Example".utf8)
        let legacy = try LyricsParser().parse(data)
        let imported = try LyricsImporter(format: .init(.lrc)).parse(data)
        XCTAssertEqual(legacy.document, imported.document)
        XCTAssertEqual(imported.format.legacyFormat, legacy.detectedFormat)
        XCTAssertEqual(try LyricsPipeline(.raw).process(imported: imported), try LyricsPipeline(.raw).process(data))
        let marker = Data("krc1-not-a-text-export".utf8)
        XCTAssertThrowsError(try LyricsParser().parse(marker)) { XCTAssertEqual($0 as? LyricsFormatError, .unreadableEncoding) }
        XCTAssertThrowsError(try LyricsImporter().parse(marker)) { XCTAssertEqual($0 as? LyricsImportError, .unsupportedBinaryContainer(.krc)) }
        // A legacy side track error is still reported as a skipped track and does not abort the main result.
        let side = LyricsSideTrackInput(source: .data(marker), mergeOptions: .init(role: .translation))
        XCTAssertEqual(try LyricsPipeline(.raw).process(data, sideTracks: [side]).skippedSideTracks.first?.error, .unreadableEncoding)
    }
}
