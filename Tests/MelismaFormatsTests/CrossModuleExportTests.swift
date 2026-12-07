import Foundation
import XCTest
import MelismaFormats
import MelismaModel

final class CrossModuleExportTests: XCTestCase {
    func testMelismaFormatsReexportsModelAndTTMLTypesWithStrictIdentity() throws {
        // Explicit type identity checks proving zero duplication / zero XML roundtrip across modules.
        XCTAssertTrue(MelismaFormats.LyricsDocument.self == MelismaModel.LyricsDocument.self)
        XCTAssertTrue(MelismaFormats.LyricRange.self == MelismaModel.LyricRange.self)
        XCTAssertTrue(MelismaFormats.LyricWord.self == MelismaModel.LyricWord.self)
        XCTAssertTrue(MelismaFormats.LyricLine.self == MelismaModel.LyricLine.self)
        XCTAssertTrue(MelismaFormats.LyricGroup.self == MelismaModel.LyricGroup.self)
        XCTAssertTrue(MelismaFormats.LyricTextLayer.self == MelismaModel.LyricTextLayer.self)
        XCTAssertTrue(MelismaFormats.RubySyllable.self == MelismaModel.RubySyllable.self)
        XCTAssertTrue(MelismaFormats.LyricsTimingMode.self == MelismaModel.LyricsTimingMode.self)
        XCTAssertTrue(MelismaFormats.LyricsDiagnostic.self == MelismaModel.LyricsDiagnostic.self)
        XCTAssertTrue(MelismaFormats.LyricsMetadataKey.self == MelismaModel.LyricsMetadataKey.self)

        // Direct TTMLDecoder access via MelismaFormats without importing MelismaTTML.
        let ttml = #"<tt xmlns="http://www.w3.org/ns/ttml"><body><div><p begin="00:01.000" end="00:02.000">Hello</p></div></body></tt>"#
        let decoded: MelismaModel.LyricsDocument = try TTMLDecoder(profile: .amllAbsolute).decode(ttml)
        let processed: MelismaModel.LyricsDocument = try LyricsPipeline(.playback).process(decoded).document
        XCTAssertEqual(processed.groups.first?.main.text, "Hello")
    }
}
