import Foundation
import MelismaFormats
import XCTest

final class PlaygroundFormatsTests: XCTestCase {
    func testPickerAndSampleMenuCoverEverySupportedInputOnce() {
        let supported = LyricsInputFormat.allCases
        XCTAssertEqual(supported.count, Set(supported).count)
        XCTAssertEqual(PlaygroundFormats.samples.map(\.format), supported)
        XCTAssertEqual(Set(supported.map(\.displayName)).count, supported.count)
        XCTAssertEqual(LyricsInputFormat(.lrcA2).displayName, "LRC-A2")
        XCTAssertEqual(LyricsInputFormat.webVTT.displayName, "WebVTT")
        // An automatically detectable profile cannot silently disappear from the catalogue.
        XCTAssertEqual(Set(supported), Set(LyricsFormatDetector.inputDetectionOrder).union([.spl]))
    }

    func testEachMenuSampleParsesWithItsHintAndPreservesItsTiming() throws {
        let lineOnly = Set([LyricsInputFormat(.lrc), .init(.lyl), .srt])
        for sample in PlaygroundFormats.samples {
            let name = sample.format.displayName
            let parsed = try PlaygroundFormats.importText(sample.content, hint: sample.format, options: .init())
            let result = try LyricsPipeline(.playback).process(imported: parsed)
            XCTAssertEqual(result.inputFormat, sample.format, name)
            XCTAssertEqual(result.document.groups.count, 1, name)
            let line = try XCTUnwrap(result.document.groups.first?.main, name)
            XCTAssertEqual(line.text, "标记", name)
            XCTAssertEqual(line.range, .init(start: 1, end: 3), name)
            XCTAssertEqual(line.isWordTimed, !lineOnly.contains(sample.format), name)
            if !lineOnly.contains(sample.format) {
                XCTAssertEqual(line.words.map(\.range), [.init(start: 1, end: 2), .init(start: 2, end: 3)], name)
            }
            if sample.format == .spl || sample.format == .init(.lqe) {
                XCTAssertEqual(line.translations.first?.text, "Marker", name)
            }
        }
    }

    func testAutomaticModeKeepsOverlappingFormatsDistinct() throws {
        for sample in PlaygroundFormats.samples {
            let automatic = try PlaygroundFormats.importText(sample.content, hint: nil, options: .init())
            XCTAssertEqual(automatic.format, sample.format == .spl ? .init(.lrc) : sample.format, sample.format.displayName)
        }
        // Filename hints are advisory: .lrc must still detect LRC-A2, not force LRC or SPL.
        let enhanced = try XCTUnwrap(PlaygroundFormats.samples.first { $0.format == .init(.lrcA2) })
        let hint = PlaygroundFormats.fileHint(for: URL(fileURLWithPath: "/demo.LRC"))
        XCTAssertNil(hint)
        XCTAssertEqual(try LyricsImporter(format: hint).parse(Data(enhanced.content.utf8)).format, enhanced.format)
    }

    func testFileAndFolderImportsUseTheSameExtensionsAndAmbiguityHints() throws {
        let extensions = PlaygroundFormats.fileExtensions
        XCTAssertEqual(extensions.count, Set(extensions).count)
        XCTAssertEqual(Set(extensions), Set(LyricsInputFormat.allCases.flatMap(\.fileExtensions)))
        for sample in PlaygroundFormats.samples {
            let ext = try XCTUnwrap(sample.format.fileExtensions.first)
            let hint = PlaygroundFormats.fileHint(for: URL(fileURLWithPath: "/demo.\(ext.uppercased())"))
            let imported = try LyricsImporter(format: hint).parse(Data(sample.content.utf8))
            XCTAssertEqual(imported.format, sample.format, ext)
        }
        let lineOnlyKRC = Data("[1000,2000]标记".utf8)
        let hint = PlaygroundFormats.fileHint(for: URL(fileURLWithPath: "/demo.KRC"))
        XCTAssertEqual(try LyricsImporter(format: hint).parse(lineOnlyKRC).document.groups.first?.main.range.end, 3)
        XCTAssertEqual(try LyricsImporter().parse(lineOnlyKRC).document.groups.first?.main.range.end, 2)
    }

    func testALRCIsAnInputAliasNotAnotherFormatOrAnOverrideForGenericLRC() throws {
        let format = LyricsInputFormat(.lrcA2)
        XCTAssertEqual(format.fileExtensions, ["lrc", "alrc"])
        XCTAssertEqual(LyricsFormat.lrcA2.fileExtensions, ["lrc"]) // Keep original 1.x API behavior.
        XCTAssertTrue(PlaygroundFormats.fileExtensions.contains("alrc"))
        let hint = PlaygroundFormats.fileHint(for: URL(fileURLWithPath: "/test.ALRC"))
        XCTAssertEqual(hint, format)
        XCTAssertNil(PlaygroundFormats.fileHint(for: URL(fileURLWithPath: "/test.lrc")))
        let sample = try XCTUnwrap(PlaygroundFormats.samples.first { $0.format == format })
        let result = try LyricsImporter(format: hint).parse(Data(sample.content.utf8))
        XCTAssertEqual(result.format, format)
        XCTAssertEqual(result.document.groups.first?.main.words.map(\.range), [.init(start: 1, end: 2), .init(start: 2, end: 3)])
    }

    func testProcessingExamplesRemainAvailableAndHaveCorrectLabels() throws {
        XCTAssertFalse(PlaygroundFormats.processingSamples.isEmpty)
        for sample in PlaygroundFormats.processingSamples {
            let auto = try PlaygroundFormats.importText(sample.content, hint: nil, options: .init())
            let explicit = try PlaygroundFormats.importText(sample.content, hint: sample.format, options: .init())
            XCTAssertEqual(auto.format, sample.format, sample.title)
            XCTAssertEqual(auto.document, explicit.document, sample.title)
            XCTAssertFalse(explicit.document.groups.isEmpty, sample.title)
        }
    }
}
