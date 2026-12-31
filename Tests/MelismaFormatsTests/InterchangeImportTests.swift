import Foundation
import XCTest
import MelismaFormats

final class InterchangeImportTests: XCTestCase {
    private let parser = LyricsImporter()

    func testKRCUsesRelativeMillisecondsAndPreservesSpacesAndAuthoredEnd() throws {
        let source = "[ti:Demo]\n[offset:250]\n[1250,2000]<200,300,0>가 <800,700,0>漢字"
        let result = try parser.parse(Data(source.utf8))
        XCTAssertEqual(result.format, .krc)
        let line = try XCTUnwrap(result.document.groups.first?.main)
        XCTAssertEqual(line.text, "가 漢字")
        XCTAssertEqual(line.range, .init(start: 1.25, end: 3.25))
        XCTAssertEqual(line.words.map(\.range), [.init(start: 1.45, end: 1.75), .init(start: 2.05, end: 2.75)])
        XCTAssertEqual(result.document.title, "Demo")
        XCTAssertEqual(result.document.metadata[LyricsMetadataKey.offset], ["250"])
        let standard = try LyricsPipeline(.standard).process(imported: result).document
        XCTAssertEqual(standard.groups[0].main.range.start, 1)
        XCTAssertTrue(try LyricsConverter().convert(imported: result, to: .lrc).diagnostics.contains { $0.kind == .wordTiming })
    }

    func testLanguageIndexesEmptyRowsDifferForTranslationAndRomanization() throws {
        let encoded = Data(#"{"content":[{"type":1,"lyricContent":[["first"],[""],["last"]]},{"type":0,"lyricContent":[["a","b"],["c"]]}]}"#.utf8).base64EncodedString()
        let source = "[language:\(encoded)]\n[100,900]<0,300,0>甲<400,200,0>乙\n[1500,200]\n[14000,1000]<0,300,0>丙"
        let groups = try parser.parse(source).document.groups
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups.map { $0.main.translations.first?.text }, ["first", "last"])
        XCTAssertEqual(groups[0].main.romanizations.first?.words.map(\.range), groups[0].main.words.map(\.range))
        XCTAssertEqual(groups[1].main.romanizations.first?.text, "c")
    }

    func testInvalidLanguageDoesNotDiscardOriginalOrShiftLaterWords() throws {
        let mismatch = Data(#"{"content":[{"type":1,"lyricContent":[]},{"type":0,"lyricContent":[["a","b"]]}]}"#.utf8).base64EncodedString()
        let doc = try parser.parse("[language:\(mismatch)]\n[100,500]<0,300,0>〇").document
        XCTAssertEqual(Set(doc.diagnostics.map(\.code)), ["krc.layerRowCount", "krc.romanizationWordCount"])
        XCTAssertEqual(doc.groups.first?.main.text, "〇")
        XCTAssertEqual(try parser.parse("[language:??]\n[100,500]<0,300,0>Z").document.diagnostics.first?.code, "krc.languageHeader")
    }

    func testAmbiguousKRCRequiresHintAndBinaryIsNeverTreatedAsLegacyText() throws {
        let ambiguous = "[2000,3200]plain"
        XCTAssertEqual(LyricsFormatDetector.detect(in: ambiguous), .lyl)
        let line = try XCTUnwrap(LyricsImporter(format: .krc).parse(ambiguous).document.groups.first?.main)
        XCTAssertEqual(line.range, .init(start: 2, end: 5.2))
        XCTAssertFalse(line.isWordTimed)
        let envelope = Data("krc1".utf8) + Data([0xff, 0, 0x41])
        XCTAssertThrowsError(try parser.parse(envelope)) { XCTAssertEqual($0 as? LyricsImportError, .unsupportedBinaryContainer(.krc)) }
        XCTAssertThrowsError(try LyricsImporter(maxInputBytes: 4).parse(envelope)) { XCTAssertEqual($0 as? LyricsFormatError, .inputTooLarge(byteCount: 7, limit: 4)) }
        XCTAssertThrowsError(try LyricsImporter(format: .krc).parse("[100,40]<99999999999,200,0>z")) { XCTAssertEqual($0 as? LyricsImportError, .malformedInput(.krc)) }
    }

    func testSaltProfileTranslationCompatibilityFieldAndImplicitEnds() throws {
        let src = "[0:1.5]原文\n[aWlRc:lrc:QQ==]\n翻译一\n번역\n[0:5.000000]次\n[0:1.500]third\n[0:6]"
        let doc = try LyricsImporter(format: .spl).parse(src).document
        XCTAssertEqual(doc.groups.count, 2)
        XCTAssertEqual(doc.groups[0].main.range, .init(start: 1.5, end: 5))
        XCTAssertTrue(doc.groups[0].main.isEndEstimated)
        XCTAssertEqual(doc.groups[0].main.translations.map(\.text), ["翻译一", "번역", "third"])
        XCTAssertEqual(LyricsFormatDetector.detect(in: src), .lrc)
    }

    func testSaltDelayedWordMixedBracketsAndRegressingMarker() throws {
        let src = "[0:1]<0:1.4>one [0:2]t<0:1.5>wo[0:4]\n[0:4.25]\n[0:6][0:12]same\nother language"
        let groups = try LyricsImporter(format: .spl).parse(src).document.groups
        XCTAssertEqual(groups.count, 3)
        let line = groups[0].main
        XCTAssertEqual(line.text, "one two")
        XCTAssertEqual(line.range, .init(start: 1, end: 4))
        XCTAssertEqual(line.words.map(\.range), [.init(start: 1.4, end: 2), .init(start: 2, end: 4)])
        XCTAssertEqual(groups[1].main.translations.first?.text, "other language")
        XCTAssertEqual(groups[2].main.translations.first?.text, "other language")
    }

    func testLateWordMarkerBeyondImplicitEndIsIgnoredWithoutLosingText() throws {
        let doc = try LyricsImporter(format: .spl).parse("[0:1]A[0:10]B\n[0:5]C").document
        XCTAssertEqual(doc.groups[0].main.text, "AB")
        XCTAssertEqual(doc.groups[0].main.words.map(\.range), [.init(start: 1, end: 5)])
    }

    func testSaltTimestampOnlyClosesLineDoesNotCreateTranslation() throws {
        let groups = try LyricsImporter(format: .spl).parse("[0:1]unit\n[0:3]\n[0:3]tick\n[0:3]翻译").document.groups
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].main.range.end, 3)
        XCTAssertFalse(groups[0].main.isEndEstimated)
        XCTAssertEqual(groups[1].main.translations.map(\.text), ["翻译"])
    }

    func testSubRipOverlappingCuesMultilineAndFormatting() throws {
        let src = "1\r\n00:00:01,250 --> 00:00:03,000\r\n<i>one</i>\r\ntwo &amp; three\r\n\r\n2\r\n00:00:02,000 --> 00:00:04,000\r\n次"
        let result = try parser.parse(Data(src.utf8))
        XCTAssertEqual(result.format, .srt)
        XCTAssertEqual(result.document.groups.map { $0.main.text }, ["one\ntwo & three", "次"])
        XCTAssertEqual(result.document.groups[0].main.range, .init(start: 1.25, end: 3))
        XCTAssertFalse(result.document.groups[0].main.isWordTimed)
    }

    func testVTTBlocksStylesAndCueTimestampsAreNotRenderedAsText() throws {
        let src = "WEBVTT note\n\nSTYLE\n::cue { color: red; }\n\nNOTE reminder\nignore\n\nREGION\nid:preview\n\na\n00:01.000 --> 00:04.000 align:start\n<v Speaker><ruby>甲<rt>こ</rt></ruby><00:02.250><c.x>乙</c> &lt;b&gt;"
        let result = try parser.parse(src)
        XCTAssertEqual(result.format, .webVTT)
        let line = try XCTUnwrap(result.document.groups.first?.main)
        XCTAssertEqual(line.text, "甲乙 <b>")
        XCTAssertEqual(line.words.map(\.range), [.init(start: 1, end: 2.25), .init(start: 2.25, end: 4)])
        XCTAssertTrue(line.isWordTimed)
        XCTAssertEqual(result.document.groups.count, 1)
    }

    func testBadSubtitleCueWarnsWithoutSuppressingGoodCue() throws {
        let src = "WEBVTT\n\n00:05.000 --> 00:04.000\nskip\n\n00:06.000 --> 00:09.000\nok<00:10.010>!"
        let doc = try parser.parse(src).document
        XCTAssertEqual(doc.groups.first?.main.text, "ok!")
        XCTAssertEqual(doc.diagnostics.map(\.code), ["subtitle.skippedCue"])
        XCTAssertThrowsError(try LyricsImporter(format: .webVTT).parse("no signature")) { XCTAssertEqual($0 as? LyricsImportError, .malformedInput(.webVTT)) }
    }

    func testDataDecoderAcceptsTextButRejectsProtectedHeaderAndOverlongSubtitle() throws {
        let text = Data("[2300,80]<0,40,0>X".utf8)
        XCTAssertEqual(try LyricsTextDecoder.decode(text, maximumBytes: text.count), String(decoding: text, as: UTF8.self))
        XCTAssertNil(LyricsTextDecoder.decode(Data("krc1xxxx".utf8)))
        let oversized = "WEBVTT\n\n00:01.000 --> 00:02.000\n" + String(repeating: "a", count: 256 * 1024 + 1)
        XCTAssertThrowsError(try parser.parse(oversized)) { XCTAssertEqual($0 as? LyricsImportError, .structureLimitExceeded(.webVTT)) }
        XCTAssertFalse(LyricsFormatDetector.containsTimeTags("WEBVTT"))
    }

    func testRepeatedSaltLineCannotExpandUnboundedlyAndCancellationPropagates() async throws {
        let repeats = (0..<512).map { "[\($0):0]" }.joined() + String(repeating: "x", count: 40_000)
        XCTAssertThrowsError(try LyricsImporter(format: .spl).parse(repeats)) { XCTAssertEqual($0 as? LyricsImportError, .structureLimitExceeded(.spl)) }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try LyricsImporter().parse("[100,250]<0,150,0>Z")
        }
        do { _ = try await task.value; XCTFail("Expected cancellation") }
        catch is CancellationError {}
    }
}
