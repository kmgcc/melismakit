import Foundation
import XCTest
import MelismaFormats

final class ParsersFidelityTests: XCTestCase {
    private let parser = LyricsParser()

    // MARK: - TTML

    func testTTMLDelegatesToTTMLDecoderAndForwardsProfiles() throws {
        let relativeTTML = #"""
        <tt xmlns="http://www.w3.org/ns/ttml">
            <body>
                <div begin="10s" end="20s">
                    <p begin="2s" end="5s">Relative</p>
                </div>
            </body>
        </tt>
        """#

        let absoluteResult = try parser.parse(relativeTTML, options: .init(ttmlProfile: .absolute))
        XCTAssertEqual(absoluteResult.detectedFormat, .ttml)
        XCTAssertEqual(absoluteResult.document.metadata[LyricsMetadataKey.sourceFormat], ["ttml"])
        XCTAssertEqual(absoluteResult.document.groups.first?.main.range.start ?? -1, 2.0, accuracy: 0.001)

        let w3cResult = try parser.parse(relativeTTML, options: .init(ttmlProfile: .w3cRelative))
        XCTAssertEqual(w3cResult.document.groups.first?.main.range.start ?? -1, 12.0, accuracy: 0.001)
        XCTAssertEqual(w3cResult.document.groups.first?.main.range.end ?? -1, 15.0, accuracy: 0.001)

        // Malformed TTML wraps TTMLDecodingError into LyricsFormatError.ttmlDecoding.
        let missingBody = #"<tt xmlns="http://www.w3.org/ns/ttml"></tt>"#
        XCTAssertThrowsError(try parser.parse(missingBody)) { error in
            XCTAssertEqual(error as? LyricsFormatError, .ttmlDecoding(.missingBody))
        }
    }

    // MARK: - LRC (Line-timed, Multi-timestamp, Explicit End, Bracket Word-timed)

    func testLRCPreservesMetadataOffsetAndOpenClosedSemantics() throws {
        let lrc = """
        [ti:Midnight Rain]
        [ar:Artist Name]
        [al:Album Name]
        [by:Author]
        [offset:500]
        [tool:Editor]
        [00:10.00][00:30.00]Chorus line
        [00:12.00]Explicitly closed[00:15.00]
        [00:20.00]Closed by empty next line
        [00:23.50]
        [01:02:03,250]Open final line
        """

        let result = try parser.parse(lrc)
        XCTAssertEqual(result.detectedFormat, .lrc)
        let doc = result.document

        XCTAssertEqual(doc.title, "Midnight Rain")
        XCTAssertEqual(doc.metadata[LyricsMetadataKey.artist], ["Artist Name"])
        XCTAssertEqual(doc.metadata[LyricsMetadataKey.album], ["Album Name"])
        XCTAssertEqual(doc.metadata[LyricsMetadataKey.by], ["Author"])
        XCTAssertEqual(doc.metadata[LyricsMetadataKey.offset], ["500"])
        XCTAssertEqual(doc.metadata["tool"], ["Editor"])

        // Raw parser NEVER shifts timestamps by [offset:].
        XCTAssertEqual(doc.groups.count, 5)
        XCTAssertEqual(doc.groups[0].main.range, LyricRange(start: 10.0, end: nil))
        XCTAssertTrue(doc.groups[0].main.range.isOpen)
        XCTAssertEqual(doc.groups[0].main.text, "Chorus line")

        XCTAssertEqual(doc.groups[1].main.range, LyricRange(start: 30.0, end: nil))
        XCTAssertTrue(doc.groups[1].main.range.isOpen)

        // Explicitly closed via trailing empty tag.
        XCTAssertEqual(doc.groups[2].main.range, LyricRange(start: 12.0, end: 15.0))
        XCTAssertFalse(doc.groups[2].main.range.isOpen)
        XCTAssertFalse(doc.groups[2].main.isEndEstimated)

        // Explicitly closed via immediately following empty timestamp line.
        XCTAssertEqual(doc.groups[3].main.range, LyricRange(start: 20.0, end: 23.5))
        XCTAssertFalse(doc.groups[3].main.range.isOpen)
        XCTAssertFalse(doc.groups[3].main.isEndEstimated)

        // Final line with hh:mm:ss,xxx stays open.
        XCTAssertEqual(doc.groups[4].main.range.start, 3723.25, accuracy: 0.001)
        XCTAssertTrue(doc.groups[4].main.range.isOpen)
    }

    func testBracketWordTimedLRCPreservesSpacingAndZeroDurationPunctuation() throws {
        let lrc = """
        [00:10.00]Hel[00:10.30]lo [00:10.50]world[00:11.00]
        [00:36.00]thing[00:36.710]?[00:36.710]
        [00:40.00]Open [00:40.50]ending
        """

        let doc = try parser.parseDocument(lrc)
        XCTAssertEqual(doc.groups.count, 3)

        let line0 = doc.groups[0].main
        XCTAssertTrue(line0.isWordTimed)
        XCTAssertEqual(line0.words.map(\.text), ["Hel", "lo ", "world"])
        XCTAssertEqual(line0.text, "Hello world")
        XCTAssertEqual(line0.range, LyricRange(start: 10.0, end: 11.0))

        // Explicit zero-duration punctuation (`end == start`, NOT open).
        let line1 = doc.groups[1].main
        XCTAssertTrue(line1.isWordTimed)
        XCTAssertEqual(line1.words.count, 2)
        XCTAssertTrue(line1.words[1].range.isZeroDuration)
        XCTAssertEqual(line1.words[1].range, LyricRange(start: 36.71, end: 36.71))

        // Open last word without trailing empty tag.
        let line2 = doc.groups[2].main
        XCTAssertTrue(line2.isWordTimed)
        XCTAssertTrue(line2.range.isOpen)
        XCTAssertTrue(line2.words.last?.range.isOpen == true)
    }

    // MARK: - LRC-A2

    func testLRCA2ParsesWordTagsSpacingAndFallbackLines() throws {
        let text = """
        [ar:Artist]
        [offset:250]
        [00:01.000]<00:01.000>Hello <00:01.500>World<00:02.000>
        [00:03.000]Plain line fallback
        [00:05.000]<00:05.000>Open <00:05.400>tail
        """

        let result = try parser.parse(text)
        XCTAssertEqual(result.detectedFormat, .lrcA2)
        let doc = result.document
        XCTAssertEqual(doc.metadata[LyricsMetadataKey.artist], ["Artist"])
        XCTAssertEqual(doc.metadata[LyricsMetadataKey.offset], ["250"])
        XCTAssertEqual(doc.groups.count, 3)

        let line0 = doc.groups[0].main
        XCTAssertTrue(line0.isWordTimed)
        XCTAssertEqual(line0.words.map(\.text), ["Hello", " ", "World"])
        XCTAssertEqual(line0.range, LyricRange(start: 1.0, end: 2.0))
        XCTAssertEqual(line0.words[2].range, LyricRange(start: 1.5, end: 2.0))

        let line1 = doc.groups[1].main
        XCTAssertFalse(line1.isWordTimed)
        XCTAssertTrue(line1.range.isOpen)
        XCTAssertEqual(line1.text, "Plain line fallback")

        let line2 = doc.groups[2].main
        XCTAssertTrue(line2.isWordTimed)
        XCTAssertTrue(line2.range.isOpen)
        XCTAssertTrue(line2.words.last?.range.isOpen == true)
    }

    // MARK: - YRC

    func testYRCSkipsJSONAndPreservesBackgroundAsIndependentGroupInRawMode() throws {
        let yrc = #"{"t":0,"c":[{"tx":"作词: "}]}"# + "\n"
            + "[1000,1000](1000,500,0)Hello (1500,500,0)World\r\n"
            + "[3000,1000](3000,500,0)(Ooh (3500,500,0)yeah)"

        let result = try parser.parse(yrc)
        XCTAssertEqual(result.detectedFormat, .yrc)
        let doc = result.document

        XCTAssertEqual(doc.groups.count, 2)
        XCTAssertEqual(doc.groups[0].main.range, LyricRange(start: 1.0, end: 2.0))
        XCTAssertEqual(doc.groups[0].main.words.map(\.text), ["Hello ", "World"])
        XCTAssertTrue(doc.groups[1].main.isBackground)
        XCTAssertEqual(doc.groups[1].main.text, "Ooh yeah")
        // Raw mode does not merge background onto previous group yet.
        XCTAssertNil(doc.groups[0].background)
    }

    // MARK: - QRC

    func testQRCParsesPlainAndXMLWithNumericEntitiesAndMetadata() throws {
        let plain = try parser.parse("[190871,1984]For (190871,361)the (191232,172)first(191404,376)")
        XCTAssertEqual(plain.detectedFormat, .qrc)
        XCTAssertEqual(plain.document.groups.first?.main.words.map(\.text), ["For ", "the ", "first"])
        XCTAssertEqual(plain.document.groups.first?.main.words.last?.range.end ?? 0, 191.78, accuracy: 0.001)

        let wrapped = #"""
        <?xml version="1.0"?>
        <QrcInfos><LyricInfo LyricCount="1">
        <Lyric_1 LyricType="1" LyricContent="[ti:Rock Song]&#13;&#10;[offset:-100]&#10;[0,500]Rock &amp; &#39;roll&#x27;(0,500)&#10;[600,400](echo)(600,400)"/>
        </LyricInfo></QrcInfos>
        """#
        let xmlResult = try parser.parse(wrapped)
        XCTAssertEqual(xmlResult.detectedFormat, .qrc)
        XCTAssertEqual(xmlResult.document.title, "Rock Song")
        XCTAssertEqual(xmlResult.document.metadata[LyricsMetadataKey.offset], ["-100"])
        XCTAssertEqual(xmlResult.document.groups.count, 2)
        XCTAssertEqual(xmlResult.document.groups[0].main.text, "Rock & 'roll'")
        XCTAssertTrue(xmlResult.document.groups[1].main.isBackground)
        XCTAssertEqual(xmlResult.document.groups[1].main.text, "echo")
    }

    // MARK: - LYS / LYL / LQE

    func testLYSPropertiesAndMissingClosingParenTolerance() throws {
        let lys = """
        no prop
        [0](Inferred bg)(100,200)
        [2](Duet bg)(300,200)
        [4]Lead(1000,500) Line(1500,500)
        [5]Duet lead(2000,500)
        [8](Missing close(2600,300)
        [99]OutOfRange(3000,400)
        [0]Bad(a,b)
        """

        let result = try parser.parse(lys)
        XCTAssertEqual(result.detectedFormat, .lys)
        let lines = result.document.groups.map(\.main)
        XCTAssertEqual(lines.count, 6)

        XCTAssertTrue(lines[0].isBackground)
        XCTAssertFalse(lines[0].isDuet)
        XCTAssertEqual(lines[0].text, "Inferred bg")

        XCTAssertTrue(lines[1].isBackground)
        XCTAssertTrue(lines[1].isDuet)
        XCTAssertEqual(lines[1].agent, "v2")

        XCTAssertFalse(lines[2].isBackground)
        XCTAssertFalse(lines[2].isDuet)
        XCTAssertEqual(lines[2].agent, "v1")

        XCTAssertFalse(lines[3].isBackground)
        XCTAssertTrue(lines[3].isDuet)
        XCTAssertEqual(lines[3].agent, "v2")

        XCTAssertTrue(lines[4].isBackground)
        XCTAssertTrue(lines[4].isDuet)
        XCTAssertEqual(lines[4].text, "Missing close")

        XCTAssertFalse(lines[5].isBackground)
        XCTAssertFalse(lines[5].isDuet)
    }

    func testLYLParsesExplicitStartEndAndBackground() throws {
        let lyl = "[type:LyricifyLines]\n"
            + "[54260,57380]Stop and stare\n"
            + "[58000,60000](Ooh yeah)\n"
            + "[61000,62000]   "

        let result = try parser.parse(lyl)
        XCTAssertEqual(result.detectedFormat, .lyl)
        let doc = result.document
        XCTAssertEqual(doc.groups.count, 2)
        XCTAssertEqual(doc.groups[0].main.range, LyricRange(start: 54.26, end: 57.38))
        XCTAssertEqual(doc.groups[0].main.text, "Stop and stare")
        XCTAssertFalse(doc.groups[0].main.isWordTimed)
        XCTAssertTrue(doc.groups[1].main.isBackground)
        XCTAssertEqual(doc.groups[1].main.text, "Ooh yeah")
    }

    func testLQEParsesSectionsLanguageDirectivesAndToleranceMatching() throws {
        let lqe = """
        [Lyricify Quick Export]
        [version:1.0]

        [lyrics: format@Lyricify Syllable]
        [4]A(365,350)ni(715,307)
        [4]Ro(2000,300)

        [translation: format@LRC, language@zh-Hans]
        [00:00.365]不生亦不灭
        [00:02.015]近似命中译文

        [pronunciation: format@LRC, language@romaji]
        [00:02.000]ro
        """

        let result = try parser.parse(lqe)
        XCTAssertEqual(result.detectedFormat, .lqe)
        let doc = result.document
        XCTAssertEqual(doc.groups.count, 2)

        XCTAssertEqual(doc.groups[0].main.translations.count, 1)
        XCTAssertEqual(doc.groups[0].main.translations[0].language, "zh-Hans")
        XCTAssertEqual(doc.groups[0].main.translations[0].text, "不生亦不灭")

        // 2.015s is within 20 ms of 2.000s -> matched by tolerance fallback.
        XCTAssertEqual(doc.groups[1].main.translations.first?.text, "近似命中译文")
        XCTAssertEqual(doc.groups[1].main.romanizations.first?.language, "romaji")
        XCTAssertEqual(doc.groups[1].main.romanizations.first?.text, "ro")
    }
}
