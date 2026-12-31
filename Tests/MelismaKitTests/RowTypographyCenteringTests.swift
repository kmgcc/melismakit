import CoreText
import XCTest
@testable import MelismaKit

final class RowTypographyCenteringTests: XCTestCase {
    private func line(_ text: String, background: Bool = false) -> LyricLine {
        LyricLine(range: .init(0, 8), text: text, isBackground: background)
    }

    private func makeLayout(_ line: LyricLine, config: LyricsConfiguration,
                            width: Double = 760, dynamic: Bool = false, backing: LyricLine? = nil) -> GroupTextLayout {
        TextLayoutEngine().group(
            .init(source: .init(main: line, background: backing), main: line, background: backing),
            width: width, config: config, dynamic: dynamic, hasDuet: false
        )
    }

    private func baseline(of glyph: GlyphPlacement) -> Double {
        glyph.origin.y + CTFontGetAscent(glyph.font)
    }

    func testSingleRowBalancesSharedTypefaceBoxAndKeepsBaselineIndependentOfString() throws {
        for size in [24.0, 41, 64] {
            var config = LyricsConfiguration()
            config.typography.fontSize = size
            config.typography.fontFamily = "Helvetica Neue"
            config.typography.cjkFontFamily = "PingFang SC"
            let reference = makeLayout(line("A田"), config: config).main
            let pieces = reference.words.flatMap(\.pieces)
            let ascent = try XCTUnwrap(pieces.map { CTFontGetAscent($0.font) }.max())
            let descent = try XCTUnwrap(pieces.map { CTFontGetDescent($0.font) }.max())
            let expected = try baseline(of: XCTUnwrap(pieces.first))
            XCTAssertEqual(expected - ascent, reference.height - (expected + descent), accuracy: 0.001)
            for text in ["AAA", "gyp", "A\u{030A}p", "田", "A田", "المثال"] {
                for dynamic in [true, false] {
                    let layout = makeLayout(line(text), config: config, dynamic: dynamic).main
                    XCTAssertEqual(layout.height, reference.height, accuracy: 0.001)
                    for glyph in layout.words.flatMap(\.pieces) {
                        XCTAssertEqual(baseline(of: glyph), expected, accuracy: 0.001, text)
                    }
                }
            }
        }
    }

    // Measure the actual CPU glyph mask consumed by the Metal atlas, not the
    // padded texture rectangle. This synthetic CJK specimen exercises the
    // visible offset without fitting our baseline to each individual string.
    func testRasterizedCJKStrokeBoundsMoveCloserToPillCenter() throws {
        var config = LyricsConfiguration()
        config.typography.fontSize = 40
        let reference = makeLayout(line("A中"), config: config).main
        let previousBaseline = try XCTUnwrap(reference.words.flatMap(\.pieces).map { CTFontGetAscent($0.font) }.max())
        let group = makeLayout(line("田"), config: config)
        let word = try XCTUnwrap(group.main.words.first)
        let piece = try XCTUnwrap(word.pieces.first)
        let entry = try XCTUnwrap(GlyphCache().glyph(piece, scale: 3))
        let image = entry.image
        XCTAssertEqual(image.bitsPerPixel, 8)
        let data = try XCTUnwrap(image.dataProvider?.data)
        let rows = try withExtendedLifetime(data) {
            let bytes = try XCTUnwrap(CFDataGetBytePtr(data))
            return (0..<image.height).filter { y in
                (0..<image.width).contains { x in bytes[y * image.bytesPerRow + x] >= 128 }
            }
        }
        let top = try XCTUnwrap(rows.first), bottom = try XCTUnwrap(rows.last)
        let centerInMask = Double(top + bottom + 1) / (2 * entry.scale) - entry.padding
        let centerFromBaseline = centerInMask - CTFontGetAscent(piece.font)
        let target = group.collapsedHeight / 2
        let before = group.padding + previousBaseline + centerFromBaseline - target
        let after = group.padding + word.rect.minY + baseline(of: piece) + centerFromBaseline - target
        print("Synthetic CJK ink center minus rounded-row center (pt): before=\(before), after=\(after)")
        XCTAssertLessThan(abs(after), abs(before))
        XCTAssertLessThan(abs(after), group.main.fontSize * 0.08 + 0.5)
    }

    func testWrappingBackingAndSecondaryBandsKeepBalancedOuterMargins() throws {
        // The same explicit face for both scripts makes the independent
        // typographic top/bottom measurement unambiguous for each size.
        var config = LyricsConfiguration()
        config.typography.fontFamily = "Helvetica Neue"
        config.typography.cjkFontFamily = "Helvetica Neue"
        config.typography.fontWeight = .semibold
        config.typography.secondaryFontFamily = "Helvetica Neue"
        config.typography.secondaryFontWeight = .medium
        config.typography.backgroundFontFamily = "Helvetica Neue"
        config.typography.backgroundFontWeight = .medium
        config.typography.fontSize = 38
        config.typography.secondaryFontSize = 19
        config.content.showsTranslation = true
        func check(_ layout: LineTextLayout) throws {
            let first = try XCTUnwrap(layout.words.first)
            let firstGlyph = try XCTUnwrap(first.pieces.first)
            let last = try XCTUnwrap(layout.words.last)
            let lastGlyph = try XCTUnwrap(layout.sublines.last ?? last.pieces.last)
            let glyphTop = first.rect.minY + baseline(of: firstGlyph) - CTFontGetAscent(firstGlyph.font)
            let glyphBottom = (layout.sublines.isEmpty ? last.rect.minY : 0)
                + baseline(of: lastGlyph) + CTFontGetDescent(lastGlyph.font)
            XCTAssertEqual(glyphTop, layout.height - glyphBottom, accuracy: 0.001)
        }
        var main = line("Section number one section number two section number three")
        main.translations = [.init(text: "This independent sizing sample also wraps at this width.")]
        let backing = line("Secondary voice entries", background: true)
        let group = makeLayout(main, config: config, width: 220, backing: backing)
        XCTAssertGreaterThan(group.main.mainLineCount, 1)
        XCTAssertGreaterThan(group.main.sublineCount, 1)
        try check(group.main)
        try check(XCTUnwrap(group.background))
        main.translations = [.init(text: "   ")]
        let whitespaceOnly = makeLayout(main, config: config, width: 220).main
        XCTAssertTrue(whitespaceOnly.sublines.isEmpty)
        try check(whitespaceOnly)
    }

    func testRubyAndWordRomanizationStayOnOppositeSidesOfTheBase() throws {
        var config = LyricsConfiguration()
        config.typography.fontSize = 40
        config.content.showsRuby = true
        config.content.showsRomanization = true
        let range = LyricRange(0, 4)
        var primary = LyricLine(range: range, words: [
            .init(text: "田", range: range, ruby: [.init(text: "ru", range: range)])
        ], isWordTimed: true)
        primary.romanizations = [.init(words: [.init(text: "ro", range: range)])]
        let layout = makeLayout(primary, config: config, dynamic: true).main
        let pieces = layout.words.flatMap(\.pieces)
        let main = try XCTUnwrap(pieces.first { $0.text == "田" })
        let ruby = try XCTUnwrap(pieces.first { $0.text == "ru" })
        let roman = try XCTUnwrap(pieces.first { $0.text == "ro" })
        XCTAssertLessThan(baseline(of: ruby), baseline(of: main))
        XCTAssertLessThan(baseline(of: main), baseline(of: roman))
        XCTAssertEqual(baseline(of: roman) - baseline(of: ruby), 40 * (0.5 + 1.42), accuracy: 0.001)
    }
}
