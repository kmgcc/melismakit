import Foundation
import XCTest
import MelismaFormats

final class ExporterAndDiagnosticsTests: XCTestCase {
    private let exporter = LyricsExporter()
    private let parser = LyricsParser()

    // MARK: - TTML Roundtrip

    func testTTMLFullFeatureRoundtripCompactAndPrettyPrint() throws {
        let rubyWord = LyricWord(
            text: "桜",
            range: LyricRange(start: 1.0, end: 1.8),
            ruby: [RubySyllable(text: "さくら", range: LyricRange(start: 1.0, end: 1.8))]
        )
        let obsceneWord = LyricWord(
            text: "word",
            range: LyricRange(start: 2.0, end: 2.5),
            isObscene: true,
            emptyBeat: 2
        )
        let lineBreak = LyricWord(text: "\n", range: LyricRange(start: 2.5, end: 2.5))
        let secondHalf = LyricWord(text: "next", range: LyricRange(start: 2.5, end: 3.0))

        let bg = LyricLine(
            range: LyricRange(start: 1.5, end: 2.8),
            words: [
                LyricWord(text: "ooh ", range: LyricRange(start: 1.5, end: 2.0)),
                LyricWord(text: "yeah", range: LyricRange(start: 2.0, end: 2.8)),
            ],
            translations: [LyricTextLayer(language: "en", text: "bg trans")],
            isWordTimed: true,
            isBackground: true,
            isDuet: false,
            agent: "v1"
        )

        let group1 = LyricGroup(
            main: LyricLine(
                sourceID: "L1",
                range: LyricRange(start: 1.0, end: 3.0),
                words: [rubyWord, LyricWord(text: " ", range: LyricRange(start: 1.8, end: 2.0)), obsceneWord, lineBreak, secondHalf],
                translations: [
                    LyricTextLayer(language: "zh-Hans", text: "樱花"),
                    LyricTextLayer(language: "en", text: "Cherry blossom"),
                ],
                romanizations: [LyricTextLayer(language: "ja-Latn", text: "sakura")],
                isWordTimed: true,
                isDuet: false,
                agent: "v1",
                songPart: "Verse",
                blockIndex: 1
            ),
            background: bg
        )

        let group2 = LyricGroup(
            main: LyricLine(
                sourceID: "L2",
                range: LyricRange(start: 4.0, end: 6.0),
                words: [LyricWord(text: "Duet reply & <check>", range: LyricRange(start: 4.0, end: 6.0))],
                isWordTimed: false,
                isDuet: true,
                agent: "v2",
                songPart: "Chorus",
                blockIndex: 2
            )
        )

        let original = LyricsDocument(
            groups: [group1, group2],
            title: "Sakura & Song",
            mediaDuration: 185.5,
            declaredTimingMode: .word,
            metadata: [
                LyricsMetadataKey.artist: ["Singer"],
                "musicName": ["Sakura & Song"],
            ]
        )

        for pretty in [false, true] {
            let exported = try exporter.export(
                original,
                as: .ttml,
                options: LyricsExportOptions(prettyPrintXML: pretty)
            )
            XCTAssertTrue(exported.isLossless, "Unexpected diagnostics: \(exported.diagnostics)")
            XCTAssertEqual(exported.format, .ttml)

            let roundtripped = try TTMLDecoder().decode(exported.text)
            XCTAssertEqual(roundtripped.title, "Sakura & Song")
            XCTAssertEqual(roundtripped.mediaDuration ?? -1, 185.5, accuracy: 0.001)
            XCTAssertEqual(roundtripped.metadata[LyricsMetadataKey.artist], ["Singer"])
            XCTAssertEqual(roundtripped.groups.count, 2)

            let r1 = roundtripped.groups[0]
            XCTAssertEqual(r1.main.sourceID, "L1")
            XCTAssertEqual(r1.main.songPart, "Verse")
            XCTAssertFalse(r1.main.isDuet)
            XCTAssertEqual(r1.main.words.first?.ruby.first?.text, "さくら")
            XCTAssertTrue(r1.main.words.contains { $0.isObscene && $0.emptyBeat == 2 })
            XCTAssertTrue(r1.main.words.contains { $0.text == "\n" })
            XCTAssertEqual(r1.main.translations.count, 2)
            XCTAssertEqual(r1.main.romanizations.first?.text, "sakura")
            XCTAssertEqual(r1.background?.text, "ooh yeah")
            XCTAssertEqual(r1.background?.translations.first?.text, "bg trans")

            let r2 = roundtripped.groups[1]
            XCTAssertEqual(r2.main.sourceID, "L2")
            XCTAssertEqual(r2.main.songPart, "Chorus")
            XCTAssertTrue(r2.main.isDuet)
            XCTAssertEqual(r2.main.text, "Duet reply & <check>")
        }
    }

    func testTTMLExportAutoClosesOpenLinesAndReportsDiagnostic() throws {
        let openDoc = try parser.parseDocument("[00:01.00]Open line one\n[00:04.00]Open final line")
        let exported = try exporter.export(openDoc, as: .ttml)

        XCTAssertFalse(exported.isLossless)
        XCTAssertEqual(exported.diagnostics.map(\.kind), [.openLineAutoClosed])
        XCTAssertEqual(exported.diagnostics.first?.affectedCount, 2)

        // Resulting TTML must decode cleanly without throwing.
        let decoded = try TTMLDecoder().decode(exported.text)
        XCTAssertEqual(decoded.groups.count, 2)
        XCTAssertTrue(decoded.groups[0].main.range.isClosed)
        XCTAssertTrue(decoded.groups[1].main.range.isClosed)
    }

    // MARK: - LRC Export & Loss Diagnostics

    func testLRCExportIsLosslessForPureOpenLineDocument() throws {
        let plain = try parser.parseDocument("""
        [ti:Simple Song]
        [ar:Artist]
        [00:01.00]First line
        [00:04.50]Second line
        """)

        let exported = try exporter.export(
            plain,
            as: .lrc,
            options: LyricsExportOptions(lrcTimestampPrecision: .centiseconds)
        )
        XCTAssertTrue(exported.isLossless, "Unexpected diagnostics: \(exported.diagnostics)")
        XCTAssertTrue(exported.text.contains("[ti:Simple Song]"))
        XCTAssertTrue(exported.text.contains("[00:01.00]First line"))
        XCTAssertTrue(exported.text.contains("[00:04.50]Second line"))
    }

    func testLRCExportReportsExactLossDiagnosticsForRichDocument() throws {
        let rich = makeRichDocument()

        let exported = try exporter.export(
            rich,
            as: .lrc,
            options: LyricsExportOptions(
                lrcBilingualMode: .omitTranslations,
                lrcTimestampPrecision: .milliseconds
            )
        )
        XCTAssertFalse(exported.isLossless)

        let kinds = Set(exported.diagnostics.map(\.kind))
        XCTAssertTrue(kinds.contains(.wordTiming))
        XCTAssertTrue(kinds.contains(.lineEndTime))
        XCTAssertTrue(kinds.contains(.backgroundVocals))
        XCTAssertTrue(kinds.contains(.duetAlignment))
        XCTAssertTrue(kinds.contains(.rubyAnnotations))
        XCTAssertTrue(kinds.contains(.translations))
        XCTAssertTrue(kinds.contains(.romanizations))
        XCTAssertTrue(kinds.contains(.songStructure))
        XCTAssertTrue(kinds.contains(.wordAttributes))
        XCTAssertTrue(kinds.contains(.metadata))
    }

    // MARK: - LRC-A2 Export & Roundtrip

    func testLRCA2ExportRoundtripsWordTimingWithoutWordTimingLoss() throws {
        let wordDoc = LyricsDocument(
            groups: [
                LyricGroup(
                    main: LyricLine(
                        range: LyricRange(start: 1.0, end: 2.0),
                        words: [
                            LyricWord(text: "Hello", range: LyricRange(start: 1.0, end: 1.5)),
                            LyricWord(text: " ", range: LyricRange(start: 1.5, end: 1.5)),
                            LyricWord(text: "World", range: LyricRange(start: 1.5, end: 2.0)),
                        ],
                        isWordTimed: true
                    )
                ),
            ],
            metadata: [LyricsMetadataKey.artist: ["Tester"]]
        )

        let exported = try exporter.export(wordDoc, as: .lrcA2)
        XCTAssertTrue(exported.isLossless, "Unexpected diagnostics: \(exported.diagnostics)")
        XCTAssertTrue(exported.text.contains("[00:01.000]<00:01.000>Hello <00:01.500>World<00:02.000>"))

        let reparsed = try parser.parse(exported.text)
        XCTAssertEqual(reparsed.detectedFormat, .lrcA2)
        XCTAssertEqual(reparsed.document.groups[0].main.words.map(\.text), ["Hello", " ", "World"])
        XCTAssertEqual(reparsed.document.groups[0].main.range, LyricRange(start: 1.0, end: 2.0))

        // On rich document, LRC-A2 must NOT report `.wordTiming`, while still reporting other losses.
        let richA2 = try exporter.export(makeRichDocument(), as: .lrcA2)
        let kinds = Set(richA2.diagnostics.map(\.kind))
        XCTAssertFalse(kinds.contains(.wordTiming))
        XCTAssertTrue(kinds.contains(.backgroundVocals))
        XCTAssertTrue(kinds.contains(.duetAlignment))
        XCTAssertTrue(kinds.contains(.rubyAnnotations))
        XCTAssertTrue(kinds.contains(.romanizations))
    }

    private func makeRichDocument() -> LyricsDocument {
        let main = LyricLine(
            range: LyricRange(start: 1.0, end: 3.0),
            words: [
                LyricWord(
                    text: "桜",
                    range: LyricRange(start: 1.0, end: 2.0),
                    ruby: [RubySyllable(text: "さくら", range: LyricRange(start: 1.0, end: 2.0))],
                    isObscene: true
                ),
                LyricWord(text: "色", range: LyricRange(start: 2.0, end: 3.0), emptyBeat: 1),
            ],
            translations: [LyricTextLayer(language: "en", text: "Cherry color")],
            romanizations: [LyricTextLayer(language: "ja-Latn", text: "sakura iro")],
            isWordTimed: true,
            isDuet: true,
            agent: "v2",
            songPart: "Chorus",
            blockIndex: 1
        )
        let bg = LyricLine(
            range: LyricRange(start: 2.0, end: 3.0),
            text: "ooh",
            isBackground: true
        )
        return LyricsDocument(
            groups: [LyricGroup(main: main, background: bg)],
            metadata: ["customTag": ["value"]]
        )
    }

    func testTTMLTimedSideLayersRoundTripIndependentlyOfForeground() throws {
        let layer = LyricTextLayer(language: "en", words: [
            LyricWord(sourceID: "part&1", text: "One  & ", range: LyricRange(1, 1.3)),
            LyricWord(text: "two", range: LyricRange(2, 3)),
        ])
        let line = LyricLine(range: LyricRange(1, 3), text: "Hello",
                             translations: [layer], romanizations: [layer])
        let input = LyricsDocument(groups: [LyricGroup(main: line, background: line)])
        for pretty in [false, true] {
            let output = try exporter.export(input, as: .ttml, options: .init(prettyPrintXML: pretty))
            XCTAssertTrue(output.isLossless, "\(output.diagnostics)")
            let decoded = try XCTUnwrap(parser.parseDocument(output.text).groups.first)
            XCTAssertFalse(decoded.main.isWordTimed)
            XCTAssertEqual(decoded.main.translations, [layer])
            XCTAssertEqual(decoded.main.romanizations, [layer])
            XCTAssertEqual(decoded.background?.translations, [layer])
            XCTAssertEqual(decoded.background?.romanizations, [layer])
        }
    }

    func testTTMLReportsUnencodableSideTimingAndKeepsText() throws {
        let layer = LyricTextLayer(words: [LyricWord(text: "Open", range: LyricRange(1))])
        let line = LyricLine(range: LyricRange(1, 2), text: "Hello",
                             translations: [layer], romanizations: [layer])
        let input = LyricsDocument(groups: [LyricGroup(main: line)])
        let output = try exporter.export(input, as: .ttml)
        XCTAssertEqual(output.diagnostics.map(\.kind), [.translations, .romanizations])
        XCTAssertEqual(try parser.parseDocument(output.text).groups.first?.main.translations.first?.text, "Open")
        let lrc = try exporter.export(input, as: .lrcA2)
        XCTAssertTrue(lrc.diagnostics.map(\.kind).contains(.translations))
    }

    func testA2ReportsNonContiguousRangesAndLineEndMismatch() throws {
        for end in [1.3, 2.1] {
            let line = LyricLine(range: LyricRange(1, 4), words: [
                LyricWord(text: "A", range: LyricRange(1, end)),
                LyricWord(text: "B", range: LyricRange(2, 3)),
            ], isWordTimed: true)
            let output = try exporter.export(LyricsDocument(groups: [LyricGroup(main: line)]), as: .lrcA2)
            XCTAssertEqual(output.diagnostics.map(\.kind), [.wordTiming, .lineEndTime])
            XCTAssertEqual(output.diagnostics.map(\.affectedCount), [1, 1])
            let decoded = try XCTUnwrap(parser.parseDocument(output.text).groups.first)
            XCTAssertEqual(decoded.main.words.first?.range.end, 2)
            XCTAssertEqual(decoded.main.range.end, 3)
        }
    }
}
