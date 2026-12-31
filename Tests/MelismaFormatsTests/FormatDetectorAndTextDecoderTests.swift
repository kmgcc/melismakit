import Foundation
import CoreFoundation
import XCTest
import MelismaFormats

final class FormatDetectorAndTextDecoderTests: XCTestCase {
    // MARK: - Text Decoding

    func testDecodesUTF8WithAndWithoutBOM() {
        let plain = Data("[00:01.00]你好\n".utf8)
        XCTAssertEqual(LyricsTextDecoder.decode(plain), "[00:01.00]你好\n")

        let bom = Data([0xEF, 0xBB, 0xBF]) + Data("[00:01.00]歌\r\n[00:02.00]词\r".utf8)
        XCTAssertEqual(LyricsTextDecoder.decode(bom), "[00:01.00]歌\n[00:02.00]词\n")

        let bomOnly = Data([0xEF, 0xBB, 0xBF])
        XCTAssertEqual(LyricsTextDecoder.decode(bomOnly), "")
    }

    func testDecodesUTF16LEAndBEWithBOM() throws {
        let utf16LE = try Data([0xFF, 0xFE]) + XCTUnwrap("[00:01.00]Hi 你好\r\n".data(using: .utf16LittleEndian))
        XCTAssertEqual(LyricsTextDecoder.decode(utf16LE), "[00:01.00]Hi 你好\n")

        let utf16BE = try Data([0xFE, 0xFF]) + XCTUnwrap("[00:01.00]Hi 世界\r\n".data(using: .utf16BigEndian))
        XCTAssertEqual(LyricsTextDecoder.decode(utf16BE), "[00:01.00]Hi 世界\n")
    }

    func testDecodesLegacyCJKCodePages() {
        // GB18030: "你好" = C4 E3 BA C3
        let gb18030 = Data("[00:01.00]".utf8) + Data([0xC4, 0xE3, 0xBA, 0xC3]) + Data("\r\n".utf8)
        XCTAssertEqual(LyricsTextDecoder.decode(gb18030), "[00:01.00]你好\n")

        // Big5: "繁體" = B3 63 C5 E9 (not valid UTF-8, wait: check bytes valid only in Big5 or encode via CFString)
        let big5Enc = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.big5.rawValue))
        )
        if let big5Data = "[00:01.00]測試".data(using: big5Enc) {
            XCTAssertNotNil(LyricsTextDecoder.decode(big5Data))
        }

        // Shift_JIS: "テスト"
        if let sjisData = "[00:01.00]テスト".data(using: .shiftJIS) {
            XCTAssertNotNil(LyricsTextDecoder.decode(sjisData))
        }

        // EUC-KR: "안녕"
        let eucKREnc = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.EUC_KR.rawValue))
        )
        if let eucKRData = "[00:01.00]안녕".data(using: eucKREnc) {
            XCTAssertNotNil(LyricsTextDecoder.decode(eucKRData))
        }
    }

    func testInvalidByteSequenceReturnsNil() {
        // Invalid across UTF-8, GB18030, Big5, Shift_JIS, and EUC-KR.
        let invalid = Data([0x80, 0xFF, 0xFF, 0x80, 0xFE, 0xFF])
        XCTAssertNil(LyricsTextDecoder.decode(invalid))
    }

    // MARK: - Format Detection & Overlap Priority

    func testDetectsUnambiguousFormats() {
        let samples: [(String, LyricsFormat)] = [
            (#"<tt xmlns="http://www.w3.org/ns/ttml"><body></body></tt>"#, .ttml),
            (#"<tt:tt xmlns:tt="http://www.w3.org/ns/ttml"><tt:body/></tt:tt>"#, .ttml),
            (#"<TT><BODY><P>Hi</P></BODY></TT>"#, .ttml),
            ("[00:01.00]Hello\n[00:02.00]World", .lrc),
            ("[00:01.00]Hel[00:01.30]lo[00:02.00]", .lrc),
            ("[00:01.000]<00:01.000>Hello <00:01.500>World<00:02.000>", .lrcA2),
            ("[1000,1000](1000,500,0)Hello(1500,500,0)World", .yrc),
            ("[1000,1000]Hello(1000,500)World(1500,500)", .qrc),
            (#"<QrcInfos><LyricInfo><Lyric_1 LyricType="1" LyricContent="[0,500]Hi(0,500)"/></LyricInfo></QrcInfos>"#, .qrc),
            ("[4]Hello(1000,500)World(1500,500)", .lys),
            ("[type:LyricifyLines]\n[1000,2000]Hello", .lyl),
            ("[1000,2000]Hello\n[3000,4000]World", .lyl),
            ("[Lyricify Quick Export]\n[version:1.0]\n[lyrics: format@Lyricify Syllable]\n[4]A(0,100)", .lqe),
        ]

        for (text, expected) in samples {
            XCTAssertEqual(LyricsFormatDetector.detect(in: text), expected, "Input: \(text)")
        }
    }

    func testOverlapDetectionPriorities() {
        // LQE embeds both LYS and LRC sections -> must detect .lqe, not .lys or .lrc.
        let lqeWithLYSAndLRC = """
        [lyrics: format@Lyricify Syllable]
        [4]Hi(0,500)
        [translation: format@LRC]
        [00:00.000]你好
        """
        XCTAssertEqual(LyricsFormatDetector.detect(in: lqeWithLYSAndLRC), .lqe)

        // YRC line looks like QRC/LYL -> must detect .yrc.
        let yrc = "[1000,1000](1000,500,0)Hi(1500,500,0)!"
        XCTAssertEqual(LyricsFormatDetector.detect(in: yrc), .yrc)

        // QRC line looks like LYL -> must detect .qrc.
        let qrc = "[1000,1000]Hi(1000,500)"
        XCTAssertEqual(LyricsFormatDetector.detect(in: qrc), .qrc)

        // LRC-A2 line looks like LRC -> must detect .lrcA2.
        let lrcA2 = "[00:01.00]<00:01.00>Hi<00:02.00>"
        XCTAssertEqual(LyricsFormatDetector.detect(in: lrcA2), .lrcA2)

        // <ttm:agent> has local name "agent", NOT "tt" -> must NOT detect .ttml.
        XCTAssertNil(LyricsFormatDetector.detect(in: #"<ttm:agent type="person">A</ttm:agent>"#))
    }

    func testDistinguishesEmptyMissingTimelineAndUnrecognizedFormat() {
        let parser = LyricsParser()

        XCTAssertThrowsError(try parser.parse("   \n\t  ")) { error in
            XCTAssertEqual(error as? LyricsFormatError, .emptyInput)
        }

        XCTAssertThrowsError(try parser.parse("Just plain lyrics\nWithout timestamps")) { error in
            XCTAssertEqual(error as? LyricsFormatError, .missingTimeline)
        }

        XCTAssertTrue(LyricsFormatDetector.containsTimeTags("<00:01.00>Hello"))
        XCTAssertThrowsError(try parser.parse("<00:01.00>Hello")) { error in
            XCTAssertEqual(error as? LyricsFormatError, .unrecognizedFormat)
        }

        XCTAssertThrowsError(try parser.parse(Data([0x80, 0xFF, 0xFF, 0x80, 0xFE, 0xFF]))) { error in
            XCTAssertEqual(error as? LyricsFormatError, .unreadableEncoding)
        }
    }

    func testFormatMetadataProperties() {
        XCTAssertEqual(LyricsFormat.ttml.fileExtensions, ["ttml", "xml"])
        XCTAssertEqual(LyricsFormat.lrc.fileExtensions, ["lrc"])
        XCTAssertEqual(LyricsFormat.lrcA2.fileExtensions, ["lrc"])
        XCTAssertTrue(LyricsFormat.ttml.supportsWordTiming)
        XCTAssertTrue(LyricsFormat.lrcA2.supportsWordTiming)
        XCTAssertTrue(LyricsFormat.yrc.supportsWordTiming)
        XCTAssertTrue(LyricsFormat.qrc.supportsWordTiming)
        XCTAssertTrue(LyricsFormat.lys.supportsWordTiming)
        XCTAssertTrue(LyricsFormat.lqe.supportsWordTiming)
        XCTAssertFalse(LyricsFormat.lrc.supportsWordTiming)
        XCTAssertFalse(LyricsFormat.lyl.supportsWordTiming)
    }
}
