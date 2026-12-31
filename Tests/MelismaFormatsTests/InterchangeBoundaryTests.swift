import Foundation
import XCTest
import MelismaFormats

/// Synthetic text, not song excerpts. Exercise public auto/forced import, not a test-only tokenizer.
final class InterchangeBoundaryTests: XCTestCase {
    private let importer = LyricsImporter()
    private func vtt(_ payload: String) -> String { "WEBVTT\n\n00:01.000 --> 00:05.000\n" + payload }

    func testOmittedRubyTextCloseAndClassesKeepBaseAndFollowingText() throws {
        for reading in ["<ruby>東<rt>とう</ruby>", "<ruby.base>東<rt.reading><i>とう</i></ruby>"] {
            let result = try importer.parse(vtt(reading + "京<00:03.000>X"))
            let line = try XCTUnwrap(result.document.groups.first?.main)
            XCTAssertEqual(line.text, "東京X")
            XCTAssertEqual(line.words.map(\.text), ["東京", "X"])
            XCTAssertEqual(line.words.map(\.range), [.init(start: 1, end: 3), .init(start: 3, end: 5)])
            let xml = try LyricsExporter().export(result.document, as: .ttml)
            XCTAssertEqual(try importer.parse(xml.text).document.groups.first?.main.text, "東京X")
        }
        let adjacent = try importer.parse(vtt("<ruby>甲<rt>一</rt>乙<rt.x>二</ruby><rt>外</rt>"))
        XCTAssertEqual(adjacent.document.groups.first?.main.text, "甲乙外")
    }

    func testSRTEnvelopeWinsOverLabelsInsideItsCuesWithoutChangingLegacyDetection() throws {
        for (caption, legacy) in [("[1,20] parts", LyricsFormat.lyl), ("Use <tt>display</tt>", .ttml)] {
            let source = "1\r\n00:00:01,000 --> 00:00:05,000\r\n" + caption
            XCTAssertEqual(LyricsFormatDetector.detectInputFormat(in: source), .srt)
            XCTAssertEqual(LyricsFormatDetector.detect(in: source), legacy)
            let result = try importer.parse(source)
            XCTAssertEqual(result.format, .srt)
            XCTAssertEqual(result.document.groups.first?.main.text, caption)
            XCTAssertEqual(result.document.groups.first?.main.range, .init(start: 1, end: 5))
        }
        let xml = #"<tt xmlns="http://www.w3.org/ns/ttml"><body><div><p begin="1s" end="3s">"# +
            "\n00:00:01,000 --> 00:00:03,000\n" + "</p></div></body></tt>"
        XCTAssertEqual(try importer.parse(xml).format, .init(.ttml))
        let unnumbered = "\n00:00:01,000 --> 00:00:03,000\n[1,20] parts"
        XCTAssertEqual(try importer.parse(unnumbered).format, .srt)
    }

    func testSPLTranslationFollowsMainEndAndOutOfRangeMarkersNeverDropText() throws {
        let salt = LyricsImporter(format: .spl)
        func translation(_ source: String) throws -> LyricTextLayer {
            let doc = try salt.parse(source).document
            let line = try XCTUnwrap(doc.groups.first?.main)
            XCTAssertEqual(line.range, .init(start: 1, end: 3))
            return try XCTUnwrap(line.translations.first)
        }
        let trimmed = try translation("[0:1.0]A\n[0:1.0]译[0:8.0]尾\n[0:3.0]B")
        XCTAssertEqual(trimmed.text, "译尾")
        XCTAssertEqual(trimmed.words.map(\.range), [.init(start: 1, end: 3)])
        let valid = try translation("[0:1.0]A\n[0:1.0]译[0:2.0]尾\n[0:3.0]B")
        XCTAssertEqual(valid.words.map(\.range), [.init(start: 1, end: 2), .init(start: 2, end: 3)])
        // Translation may also arrive after an explicit main end. Its own earlier end is meaningful.
        let shorter = try translation("[0:1]A[0:3]\n[0:4]B\n[0:1]译[0:2]尾[0:2.5]")
        XCTAssertEqual(shorter.words.last?.range.end, 2.5)
        let detached = try translation("[0:1]A[0:3]\n[0:4]B\n[0:1]译[0:2]尾[0:4.5]")
        XCTAssertEqual(detached.words.last?.range.end, 3)
        let open = try salt.parse("[0:1]A\n[0:1]译[0:2]尾")
        XCTAssertNil(open.document.groups.first?.main.translations.first?.words.last?.range.end)
    }

    func testVTTWhitespaceOnlyLineIsPayloadButSRTStillAcceptsLooseSeparator() throws {
        let source = vtt("A\n   \nB") + "\n\n00:06.000 --> 00:07.000\nC"
        XCTAssertEqual(try importer.parse(source).document.groups.map { $0.main.text }, ["A\n   \nB", "C"])
        let srt = "1\n00:00:01,000 --> 00:00:02,000\nA\n   \n2\n00:00:03,000 --> 00:00:04,000\nC"
        XCTAssertEqual(try importer.parse(srt).document.groups.map { $0.main.text }, ["A", "C"])
    }

    func testVTTIdentifiersAreNotMistakenForNonCueBlocks() throws {
        for id in ["STYLE", "REGION", "NOTE", "NOTE local label"] {
            let source = "WEBVTT\n\nSTYLE\n::cue { color: red; }\n\nREGION\nid:example\n\n"
                + "NOTE ignore\nannotation\n\n" + id + "\n00:01.000 --> 00:04.000\nA"
            let doc = try importer.parse(source).document
            XCTAssertEqual(doc.groups.map { $0.main.text }, ["A"], id)
            XCTAssertEqual(doc.groups.first?.main.range, .init(start: 1, end: 4), id)
            XCTAssertTrue(doc.diagnostics.isEmpty, id)
        }
    }

    func testVTTHtmlCharacterReferencesDecodeOnceInTextNotIntoMarkup() throws {
        let raw = "&eacute; &copy; &rarr; &NotEqualTilde; &amp;lt; &lt;b&gt; &#x1F642; "
            + "&thisIsUnknown; &copy x &#128; &#0; &amp;copy;"
        let expected = "é © → \u{2242}\u{338} &lt; <b> 🙂 &thisIsUnknown; © x € � &copy;"
        let imported = try importer.parse(vtt(raw))
        XCTAssertEqual(imported.document.groups.first?.main.text, expected)
        let exported = try LyricsExporter().export(imported.document, as: .ttml)
        XCTAssertEqual(try importer.parse(exported.text).document.groups.first?.main.text, expected)
    }
}
