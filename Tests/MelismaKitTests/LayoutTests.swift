#if os(iOS)
import UIKit
#endif
import CoreText
import XCTest
@testable import MelismaKit

final class LayoutTests: XCTestCase {
    func testFlatLRCLineIsNotTreatedAsKaraokeWordTiming() {
        let word = LyricWord(sourceID: "line", text: "A whole LRC line", range: .init(1, 4))
        let line = LyricLine(sourceID: "line", range: .init(1, 4), words: [word], isWordTimed: true)
        XCTAssertFalse(line.hasEffectiveWordTiming)
        let group = PreparedGroup(source: .init(main: line), main: line, background: nil)
        let layout = TextLayoutEngine().group(
            group, width: 760, config: LyricsConfiguration(),
            dynamic: line.hasEffectiveWordTiming, hasDuet: false
        )
        XCTAssertFalse(layout.main.isDynamic)
    }

    func testSingleSpanMultiWordLineDoesNotSynthesizePseudoWordTiming() {
        let multiWord = LyricLine(
            sourceID: "multi",
            range: .init(1, 4),
            words: [LyricWord(sourceID: "line", text: "CB on the beat", range: .init(1, 4))],
            isWordTimed: true
        )
        let bogusWordHeaderDocument = LyricsDocument(
            groups: [LyricGroup(main: multiWord)],
            title: "single-span-word-mode",
            mediaDuration: 4,
            declaredTimingMode: .word,
            diagnostics: []
        )
        XCTAssertFalse(usesVisualWordTiming(multiWord, document: bogusWordHeaderDocument))
        let layout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: multiWord), main: multiWord, background: nil),
            width: 760,
            config: LyricsConfiguration(),
            dynamic: usesVisualWordTiming(multiWord, document: bogusWordHeaderDocument),
            hasDuet: false
        )
        XCTAssertFalse(layout.main.isDynamic)

        // Inside a genuinely word-timed song, an isolated single-word line
        // (e.g. "Again") still uses word timing, while a multi-word single-span
        // line stays on whole-line highlighting.
        let realWordTimedLine = LyricLine(
            sourceID: "real",
            range: .init(0, 1),
            words: [
                LyricWord(sourceID: "w1", text: "One ", range: .init(0, 0.5)),
                LyricWord(sourceID: "w2", text: "two", range: .init(0.5, 1))
            ],
            isWordTimed: true
        )
        let singleWordLine = LyricLine(
            sourceID: "solo",
            range: .init(4, 5),
            words: [LyricWord(sourceID: "solo-w", text: "Again", range: .init(4, 5))],
            isWordTimed: true
        )
        let mixedWordDocument = LyricsDocument(
            groups: [
                LyricGroup(main: realWordTimedLine),
                LyricGroup(main: multiWord),
                LyricGroup(main: singleWordLine)
            ],
            title: "mixed-word-mode",
            mediaDuration: 5,
            declaredTimingMode: .word,
            diagnostics: []
        )
        XCTAssertFalse(usesVisualWordTiming(multiWord, document: mixedWordDocument))
        XCTAssertTrue(usesVisualWordTiming(singleWordLine, document: mixedWordDocument))
        XCTAssertEqual(multiWord.words[0].range, .init(1, 4))
    }

    func testDistinctWordRangesEnableKaraokeWordTiming() {
        let words = [
            LyricWord(sourceID: "a", text: "One", range: .init(1, 2)),
            LyricWord(sourceID: "b", text: "Two", range: .init(2, 4))
        ]
        let line = LyricLine(sourceID: "line", range: .init(1, 4), words: words, isWordTimed: true)
        XCTAssertTrue(line.hasEffectiveWordTiming)
    }

    func testTypographyDefaultsAndNumericPresetRoundTrip() throws {
        var config = LyricsConfiguration()
        #if os(iOS)
        XCTAssertEqual(config.resolvedFontWeight, .bold)
        XCTAssertEqual(config.resolvedSecondaryFontWeight, .semibold)
        XCTAssertEqual(config.resolvedBackgroundFontWeight, .bold)
        #else
        XCTAssertEqual(config.resolvedFontWeight, .semibold)
        XCTAssertEqual(config.resolvedSecondaryFontWeight, .regular)
        XCTAssertEqual(config.resolvedBackgroundFontWeight, .semibold)
        #endif
        config.typography.fontWeight = .css(521)
        XCTAssertEqual(config.resolvedFontWeight, .css(521))
        XCTAssertEqual(config.resolvedBackgroundFontWeight, .css(521))
        config.typography.secondaryFontWeight = .css(200)
        config.typography.backgroundFontWeight = .css(652.5)
        let data = try JSONEncoder().encode(config)
        let restored = try JSONDecoder().decode(LyricsConfiguration.self, from: data)
        XCTAssertEqual(restored, config)
        XCTAssertEqual(restored.resolvedFontWeight, .css(521))
        XCTAssertEqual(restored.resolvedSecondaryFontWeight, .css(200))
        XCTAssertEqual(restored.resolvedBackgroundFontWeight, .css(652.5))
    }

    func testNumericWeightsReachActualLatinAndCJKGlyphs() throws {
        let engine = TextLayoutEngine()
        for text in ["A", "歌"] {
            let word = LyricWord(sourceID: "word", text: text, range: .init(0, 2))
            let line = LyricLine(sourceID: "line", range: .init(0, 2), words: [word])
            let group = PreparedGroup(source: .init(main: line), main: line, background: nil)
            func glyph(_ weight: LyricsFontWeight) throws -> GlyphPlacement {
                var config = LyricsConfiguration()
                config.typography.fontWeight = weight
                let layout = engine.group(group, width: 760, config: config, dynamic: false, hasDuet: false)
                return try XCTUnwrap(layout.main.words.first?.pieces.first)
            }
            _ = try glyph(.semibold)
            let first = try glyph(.css(521))
            let axes = CTFontCopyVariationAxes(first.font) as? [[String: Any]] ?? []
            let key = 0x77676874
            guard axes.contains(where: { ($0[kCTFontVariationAxisIdentifierKey as String] as? Int) == key }) else {
                throw XCTSkip("No system weight axis for \(text) on this OS")
            }
            let next = try glyph(.css(522))
            for (piece, weight) in [(first, 521.0), (next, 522.0), (try glyph(.css(600)), 600.0), (try glyph(.css(200)), 200.0)] {
                let axes = CTFontCopyVariation(piece.font) as? [Int: Double]
                XCTAssertEqual(try XCTUnwrap(axes?[key]), weight, accuracy: 0.01, text)
            }
            XCTAssertNotEqual(GlyphAtlas.key(first, scale: 2), GlyphAtlas.key(next, scale: 2))
            let cache = GlyphCache()
            let coverage = try stride(from: 500, through: 700, by: 10).map { weight -> Int in
                let piece = try glyph(.css(Double(weight)))
                let image = try XCTUnwrap(cache.glyph(piece, scale: 2)?.image)
                let bytes = try XCTUnwrap(image.dataProvider?.data) as Data
                return bytes.reduce(0) { $0 + Int($1) }
            }
            XCTAssertGreaterThan(Set(coverage).count, 15)
        }
    }

    func testStaticWeightUsesSameGlyphWithinADetent() throws {
        guard fontFamilyAvailable("Helvetica Neue") else { throw XCTSkip("Helvetica Neue unavailable") }
        let engine = TextLayoutEngine()
        let word = LyricWord(sourceID: "word", text: "Weight", range: .init(0, 2))
        let line = LyricLine(sourceID: "line", range: .init(0, 2), words: [word])
        let group = PreparedGroup(source: .init(main: line), main: line, background: nil)
        func maskKey(_ weight: Double) throws -> String {
            var config = LyricsConfiguration()
            config.typography.fontFamily = "Helvetica Neue"
            config.typography.fontWeight = .css(weight)
            let layout = engine.group(group, width: 760, config: config, dynamic: false, hasDuet: false)
            let piece = try XCTUnwrap(layout.main.words.first?.pieces.first)
            return GlyphAtlas.key(piece, scale: 2)
        }
        let regular = try maskKey(400)
        for weight in [380.0, 399, 401, 425, 449] {
            XCTAssertEqual(try maskKey(weight), regular)
        }
        XCTAssertNotEqual(try maskKey(700), regular)
    }

    @MainActor func testWeightScrubKeepsCompleteGlyphsUntilReplacementIsReady() async throws {
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 500))
        try view.load(ttml: Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='20s'>Melisma 歌词</p></div></body></tt>".utf8),
                      time: 3, playing: false, hostTime: 0)
        // Advancing simulated host time does not advance a background worker.
        // Wait only in the settling windows, never between scrub samples.
        @MainActor func settle(from start: Double) async throws {
            let deadline = ContinuousClock.now + .seconds(5)
            for i in 1...12 {
                while view.hasPendingGlyphRasterization {
                    guard ContinuousClock.now < deadline else {
                        XCTFail("Glyph rasterization did not settle within five seconds")
                        return
                    }
                    try await Task.sleep(for: .milliseconds(1))
                }
                view.render(at: start + Double(i) / 60)
            }
        }
        try await settle(from: 1)
        guard let initial = view.lastRenderSnapshot else { throw XCTSkip("Metal unavailable") }
        XCTAssertGreaterThan(initial.glyphCount, 0)
        for i in 0..<30 {
            view.configuration.typography.fontWeight = .css(Double(470 + i * 5))
            view.render(at: 2 + Double(i) / 60)
            let frame = try XCTUnwrap(view.lastRenderSnapshot)
            XCTAssertFalse(frame.hasPendingGlyphs)
            XCTAssertEqual(frame.glyphCount, initial.glyphCount)
        }
        try await settle(from: 3)
        let final = try XCTUnwrap(view.lastRenderSnapshot)
        XCTAssertGreaterThan(final.hostTime, 3)
        XCTAssertFalse(final.hasPendingGlyphs)
        XCTAssertEqual(final.glyphCount, initial.glyphCount)
    }

    func testIndependentFontWeightsResolveConcreteFamilyFaces() {
        guard fontFamilyAvailable("Helvetica Neue") else { return }
        let word = LyricWord(sourceID: "word", text: "Weight", range: .init(0, 2))
        let line = LyricLine(sourceID: "line", range: .init(0, 2), words: [word])
        let group = PreparedGroup(source: .init(main: line), main: line, background: nil)
        var thin = LyricsConfiguration(); thin.typography.fontFamily = "Helvetica Neue"; thin.typography.fontWeight = .ultraLight
        var bold = thin; bold.typography.fontWeight = .bold
        let thinLayout = TextLayoutEngine().group(group, width: 760, config: thin, dynamic: false, hasDuet: false)
        let boldLayout = TextLayoutEngine().group(group, width: 760, config: bold, dynamic: false, hasDuet: false)
        guard let thinFont = thinLayout.main.words.first?.pieces.first?.font,
              let boldFont = boldLayout.main.words.first?.pieces.first?.font else {
            return XCTFail("Expected shaped glyphs")
        }
        let thinName = String(CTFontCopyPostScriptName(thinFont))
        let boldName = String(CTFontCopyPostScriptName(boldFont))
        XCTAssertNotEqual(thinName, boldName)
        XCTAssertTrue(thinName.localizedCaseInsensitiveContains("ultralight") || thinName.localizedCaseInsensitiveContains("thin"))
        XCTAssertTrue(boldName.localizedCaseInsensitiveContains("bold"))
    }

#if os(iOS)
    /// On iOS the system font is bold for main lyrics and semibold for translations.
    /// Translation size follows the main size, with regional CJK fallback left to the system.
    func testDefaultFontsUseSystemFontAndNeutralFallback() throws {
        let latin = LyricWord(sourceID: "latin", text: "Sun ", range: .init(0, 1))
        let cjk = LyricWord(sourceID: "cjk", text: "太阳", range: .init(1, 2))
        var line = LyricLine(sourceID: "line", range: .init(0, 2), words: [latin, cjk])
        line.translations = [LyricTextLayer(language: "zh-Hans", text: "太阳")]
        let group = PreparedGroup(source: .init(main: line), main: line, background: nil)
        let config = LyricsConfiguration()
        let layout = TextLayoutEngine().group(group, width: 390, config: config, dynamic: false, hasDuet: false)
        let latinFont = try XCTUnwrap(layout.main.words.first?.pieces.first?.font)
        let latinName = String(CTFontCopyPostScriptName(latinFont))
        XCTAssertEqual(String(CTFontCopyFamilyName(latinFont)), String(CTFontCopyFamilyName(UIFont.systemFont(ofSize: 10) as CTFont)), latinName)
        let weight = (CTFontCopyTraits(latinFont) as NSDictionary)[kCTFontWeightTrait as String] as? Double ?? 0
        XCTAssertEqual(weight, Double(UIFont.Weight.bold.rawValue), accuracy: 0.01, latinName)
        XCTAssertNil(config.typography.cjkFontFamily)
        let translation = try XCTUnwrap(layout.main.sublines.first)
        XCTAssertEqual(CTFontGetSize(translation.font), CGFloat(config.resolvedFontSize(for: 390) * 0.55), accuracy: 0.01)
        let translationWeight = (CTFontCopyTraits(translation.font) as NSDictionary)[kCTFontWeightTrait as String] as? Double ?? 0
        XCTAssertEqual(translationWeight, Double(UIFont.Weight.semibold.rawValue), accuracy: 0.01)
    }
#endif

    /// Helvetica Neue lists Condensed Bold and Condensed Black in the same
    /// family; a heavier lyric weight must not switch to a condensed face.
    func testHeavyWeightsKeepTheNormalWidth() {
        guard fontFamilyAvailable("Helvetica Neue") else { return }
        let word = LyricWord(sourceID: "word", text: "Weight", range: .init(0, 2))
        let line = LyricLine(sourceID: "line", range: .init(0, 2), words: [word])
        let group = PreparedGroup(source: .init(main: line), main: line, background: nil)
        for weight in [700.0, 750.0, 800.0, 900.0] {
            var config = LyricsConfiguration(); config.typography.fontFamily = "Helvetica Neue"; config.typography.fontWeight = .css(weight)
            let layout = TextLayoutEngine().group(group, width: 760, config: config, dynamic: false, hasDuet: false)
            guard let font = layout.main.words.first?.pieces.first?.font else { return XCTFail("Expected shaped glyphs") }
            let name = String(CTFontCopyPostScriptName(font))
            XCTAssertFalse(name.localizedCaseInsensitiveContains("condensed"), "weight \(weight) resolved to \(name)")
            XCTAssertTrue(name.localizedCaseInsensitiveContains("bold"), "weight \(weight) resolved to \(name)")
        }
    }

    func testScriptSpecificFamiliesAndExtremeWeightsReachGlyphs() {
        guard fontFamilyAvailable("Inter"),
              fontFamilyAvailable("PingFang SC") else { return }
        let word = LyricWord(sourceID:"mixed",text:"Hello 世界",range:.init(0,4))
        let line = LyricLine(sourceID:"mixed",range:.init(0,4),words:[word])
        let group = PreparedGroup(source:.init(main:line),main:line,background:nil)
        var config = LyricsConfiguration()
        config.typography.fontFamily = "Inter"
        config.typography.cjkFontFamily = "PingFang SC"
        config.typography.fontWeight = .black
        let layout = TextLayoutEngine().group(group, width: 760, config: config, dynamic: false, hasDuet: false)
        let names = layout.main.words.flatMap(\.pieces).map { String(CTFontCopyPostScriptName($0.font)) }
        XCTAssertTrue(names.contains { $0.localizedCaseInsensitiveContains("Black") || $0.localizedCaseInsensitiveContains("ExtraBold") })
        XCTAssertTrue(names.contains { $0.localizedCaseInsensitiveContains("PingFang") })

        var thin = config
        thin.typography.fontWeight = .ultraLight
        let thinLayout = TextLayoutEngine().group(group,width:760,config:thin,dynamic:false,hasDuet:false)
        let thinNames = thinLayout.main.words.flatMap(\.pieces).map { String(CTFontCopyPostScriptName($0.font)) }
        XCTAssertTrue(thinNames.contains { $0.localizedCaseInsensitiveContains("Thin") || $0.localizedCaseInsensitiveContains("ExtraLight") })
    }

    func testMixedScriptRunsShareOneBaseline() throws {
        let latinFamily = ["Helvetica Neue", "Arial"].first(where: fontFamilyAvailable)
        let cjkFamily = ["PingFang SC", "Hiragino Sans GB"].first(where: fontFamilyAvailable)
        guard let latinFamily, let cjkFamily else {
            XCTFail("Requires installed Latin and CJK test fonts")
            return
        }
        var config = LyricsConfiguration()
        config.typography.fontFamily = latinFamily
        config.typography.cjkFontFamily = cjkFamily
        config.typography.fontWeight = .semibold
        config.typography.fontSize = 41
        config.typography.secondaryFontFamily = nil
        config.typography.secondaryFontWeight = .medium
        config.typography.secondaryFontSize = 21
        func layout(_ text: String, translation: String? = nil, dynamic: Bool = false) -> LineTextLayout {
            let word = LyricWord(sourceID: "word", text: text, range: .init(0, 6))
            var line = LyricLine(sourceID: "line", range: .init(0, 6), words: [word])
            if let translation {
                line.translations = [LyricTextLayer(language: "zh-Hans", text: translation)]
            }
            return TextLayoutEngine().group(
                PreparedGroup(source: .init(main: line), main: line, background: nil),
                width: 760, config: config, dynamic: dynamic, hasDuet: false
            ).main
        }
        func baseline(_ piece: GlyphPlacement) -> Double {
            Double(piece.origin.y) + Double(CTFontGetAscent(piece.font))
        }
        func assertSharedBaseline(_ pieces: [GlyphPlacement], _ message: String) throws {
            let expected = baseline(try XCTUnwrap(pieces.first))
            for piece in pieces {
                XCTAssertEqual(baseline(piece), expected, accuracy: 0.001, "\(message): \(piece.text)")
            }
        }

        let mixed = layout("只剩33秒")
        let main = mixed.words.flatMap(\.pieces)
        let mainFaces = Set(main.map { String(CTFontCopyPostScriptName($0.font)) })
        XCTAssertEqual(mainFaces.count, 2, "Expected distinct Latin and CJK faces")
        XCTAssertTrue(mainFaces.contains { $0.localizedCaseInsensitiveContains("PingFang") || $0.localizedCaseInsensitiveContains("Hiragino") })
        let mainAscents = main.map { Double(CTFontGetAscent($0.font)) }
        let maxAscent = try XCTUnwrap(mainAscents.max())
        let minAscent = try XCTUnwrap(mainAscents.min())
        XCTAssertGreaterThan(maxAscent - minAscent, 0.5, "The test must cover faces with different ascents")
        try assertSharedBaseline(main, "main line")
        let emphasized = layout("只剩33秒", dynamic: true).words.flatMap(\.pieces)
        XCTAssertTrue(emphasized.contains { $0.characterIndex != nil })
        try assertSharedBaseline(emphasized, "emphasized main line")

        let commonBaseline = baseline(try XCTUnwrap(main.first))
        let latin = try XCTUnwrap(layout("33").words.first?.pieces.first)
        let cjk = try XCTUnwrap(layout("只剩").words.first?.pieces.first)
        XCTAssertEqual(baseline(latin), commonBaseline, accuracy: 0.001)
        XCTAssertEqual(baseline(cjk), commonBaseline, accuracy: 0.001)

        let translated = layout("只剩", translation: "还剩 33 秒")
        let sublines = translated.sublines
        let subFaces = Set(sublines.map { String(CTFontCopyPostScriptName($0.font)) })
        XCTAssertEqual(subFaces.count, 2, "Expected distinct Latin and CJK faces on the translation")
        XCTAssertTrue(subFaces.contains { $0.localizedCaseInsensitiveContains("PingFang") || $0.localizedCaseInsensitiveContains("Hiragino") })
        try assertSharedBaseline(sublines, "translation")
    }

    func testMaskDwellsBetweenWordsAndReachesEnd() {
        let a = LyricWord(sourceID:"a",text:"Alpha",range:.init(1,2)), b = LyricWord(sourceID:"b",text:"Beta",range:.init(4,5))
        let placements = [a,b].map { WordPlacement(atom:TextAtom(word:$0),rect:.zero,pieces:[],width:100,fontSize:40,fadeHeight:48) }
        let path = MaskPath(placements,fadeWidth:20)
        XCTAssertEqual(path.position(at:0),-10)
        XCTAssertEqual(path.position(at:2),100)
        XCTAssertEqual(path.position(at:3),100)
        XCTAssertEqual(path.position(at:5),210)
        XCTAssertEqual(path.position(at:4.5),155)
    }
    func testLineTimedLineHighlightsWholeLineWithoutPseudoWordSweep() throws {
        let line = LyricLine(
            sourceID: "good-night",
            range: .init(0, 4),
            words: [LyricWord(sourceID: "good-night-word", text: "good night", range: .init(0, 4))],
            isWordTimed: false
        )
        var lightConfig = LyricsConfiguration()
        lightConfig.appearance.palette = .light
        let layout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 760,
            config: lightConfig,
            dynamic: false,
            hasDuet: false
        ).main
        XCTAssertFalse(layout.isDynamic)
        let node = LineNode(layout, config: lightConfig, previous: nil, now: 0)
        node.update(now: 0, media: 0, floatTime: 0, active: false, alpha: 0, background: false, config: lightConfig, seek: true)
        let start = node.renderedCursor
        node.update(now: 1, media: 2, floatTime: 2, active: true, alpha: 1, background: false, config: lightConfig)
        node.update(now: 1.5, media: 2.5, floatTime: 2.5, active: true, alpha: 1, background: false, config: lightConfig)
        let middle = node.renderedCursor
        node.update(now: 2, media: 4, floatTime: 4, active: true, alpha: 1, background: false, config: lightConfig)
        let end = node.renderedCursor
        XCTAssertGreaterThanOrEqual(start, 1e8)
        XCTAssertEqual(middle, start)
        XCTAssertEqual(end, middle)
        // Every word in the active line is uniformly lit (no left-to-right sweep edge across the line).
        for word in node.words where !word.glyphs.isEmpty {
            let glyph = try XCTUnwrap(word.glyphs.first)
            let visual = try XCTUnwrap(glyph.visual)
            XCTAssertEqual(visual.activeAlpha, 1, accuracy: 0.001)
            XCTAssertGreaterThanOrEqual(visual.sweepBoundary, Double(visual.frame.width))
        }
    }
    func testTimedRubyControlsBaseSweep() {
        let word = LyricWord(sourceID:"a",text:"星空",range:.init(1,5),ruby:[.init(text:"ほし",range:.init(1,2)),.init(text:"ぞら",range:.init(4,5))])
        let path = MaskPath([WordPlacement(atom:TextAtom(word:word),rect:.zero,pieces:[],width:100,fontSize:40,fadeHeight:48)],fadeWidth:10)
        XCTAssertEqual(path.position(at:2),50); XCTAssertEqual(path.position(at:3),50); XCTAssertEqual(path.position(at:5),105)
    }
    @MainActor func testResizeDoesNotResetTimelineOrJumpGroupPosition() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        try view.load(ttml:Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='1s' end='12s'><span begin='1s' end='5s'>Watch </span><span begin='5s' end='12s'>the stars moving across the sky</span></p></div></body></tt>".utf8),playing:true,hostTime:0)
        for i in 0...600 { view.render(at:Double(i)/120) }
        let before = view.render(at:5)
        view.frame.size = CGSize(width:390,height:600)
        let after = view.render(at:5)
        XCTAssertEqual(after.timeline,before.timeline)
        XCTAssertEqual(after.groups[0].y,before.groups[0].y,accuracy:0.001)
        XCTAssertGreaterThan(after.layoutCount,before.layoutCount)
        let steady = view.render(at:5.1); XCTAssertEqual(steady.layoutCount,after.layoutCount)
    }
    @MainActor func testResizeUsesGentleReflowForWrappedLine() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        try view.load(ttml:Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='1s' end='12s'><span begin='1s' end='12s'>Watch the stars moving across the sky tonight</span></p><p begin='12s' end='20s'>Next line</p></div></body></tt>".utf8),playing:true,hostTime:0)
        for i in 0...600 { _ = view.render(at:Double(i)/120) }
        let before = view.render(at:5)
        view.frame.size = CGSize(width:390,height:600)
        let atResize = view.render(at:5)
        let first = view.render(at:5.08)
        let second = view.render(at:5.18)
        let target = view.render(at:7).groups[0].y
        XCTAssertEqual(atResize.groups[0].y,before.groups[0].y,accuracy:0.001)
        if target < atResize.groups[0].y {
            XCTAssertLessThan(first.groups[0].y,atResize.groups[0].y)
            XCTAssertLessThan(second.groups[0].y,first.groups[0].y)
            XCTAssertGreaterThanOrEqual(second.groups[0].y,target-0.01)
        } else {
            XCTAssertGreaterThan(first.groups[0].y,atResize.groups[0].y)
            XCTAssertGreaterThan(second.groups[0].y,first.groups[0].y)
            XCTAssertLessThanOrEqual(second.groups[0].y,target+0.01)
        }
    }
    @MainActor func testInvalidReloadPreservesSurface() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        let valid = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='1s' end='3s'>Keep me</p></div></body></tt>".utf8)
        try view.load(ttml:valid,hostTime:0)
        let before = view.document
        XCTAssertThrowsError(try view.load(ttml:Data("bad xml".utf8)))
        XCTAssertEqual(view.document,before)
    }
    @MainActor func testClearRemovesDocumentAndStopsAutomaticUpdates() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        try view.load(ttml:Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='1s' end='3s'>Clear me</p></div></body></tt>".utf8),playing:true,hostTime:0)
        XCTAssertNotNil(view.document)
        view.clear(time:2,playing:true,hostTime:10)
        XCTAssertNil(view.document)
        XCTAssertNil(view.lastFrame)
        XCTAssertFalse(view.isDisplayUpdateRunning)
    }
    @MainActor func testInterludeDotLayersReappearAfterClearAndReload() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='8s' end='10s'>First</p><p begin='15s' end='17s'>Second</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml: data, playing: true, hostTime: 0)
        let intro = view.render(at: 2)
        XCTAssertEqual(intro.timeline.interlude?.anchor, -1)
        XCTAssertNotNil(intro.interlude)
        XCTAssertTrue(view.areInterludeDotLayersVisible)

        view.clear(time: 2, playing: true, hostTime: 2)
        try view.load(ttml: data, time: 2, playing: true, hostTime: 2)
        XCTAssertNotNil(view.render(at: 3).interlude)
        XCTAssertTrue(view.areInterludeDotLayersVisible)
    }
    @MainActor func testPlayingViewAdvancesFromHostClockAndPauseFreezes() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        try view.load(
            ttml:Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='10s'><span begin='0s' end='5s'>Moving </span><span begin='5s' end='10s'>on</span></p></div></body></tt>".utf8),
            time:1,
            playing:true,
            hostTime:100
        )
        let first = view.render(at:100)
        let advanced = view.render(at:102.5)
        XCTAssertEqual(first.timeline.time,1,accuracy:0.0001)
        XCTAssertEqual(advanced.timeline.time,3.5,accuracy:0.0001)
        XCTAssertGreaterThan(advanced.groups[0].maskPosition,first.groups[0].maskPosition)

        // Pause may be accompanied by a stale presentation sample. The
        // transition must freeze at the predicted clock boundary, not at the
        // older sample supplied by the callback.
        view.synchronize(time:3.8,playing:false,hostTime:103)
        let frozen = view.render(at:200)
        XCTAssertEqual(frozen.timeline.time,4,accuracy:0.0001)
        view.synchronize(time:3.8,playing:true,hostTime:204)
        let resumed = view.render(at:205)
        XCTAssertEqual(resumed.timeline.time,5,accuracy:0.0001)
    }
    @MainActor func testClickUsesSourceNotTrackOffset() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.configuration.behavior.timing.trackOffset = 0.5
        view.configuration.behavior.timing.seekOffset = 0.5
        view.configuration.behavior.timing.highlightAdvance = 0.2
        try view.load(ttml:Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='5s' end='8s'>Seek here</p></div></body></tt>".utf8),hostTime:0)
        XCTAssertEqual(view.seekTime(forGroup:0),5.5)
    }

    func testRenderPassesSelectChannels() throws {
        let word = LyricWord(sourceID: "word", text: "Highlight", range: .init(0, 2))
        let line = LyricLine(sourceID: "line", range: .init(0, 2), words: [word], isWordTimed: true)
        let group = PreparedGroup(source: .init(main: line), main: line, background: nil)
        let configBase = LyricsConfiguration()
        let layout = TextLayoutEngine().group(group, width: 760, config: configBase, dynamic: true, hasDuet: false).main
        let now = 1.5

        func opacities(_ pass: LyricsRenderPass) throws -> (Double, Double) {
            var config = configBase
            config.appearance.compositing.isOpaqueSurface = true
            config.appearance.compositing.renderPass = pass
            let node = LineNode(layout, config: config, previous: nil, now: 0)
            node.update(now: 0, media: 0, floatTime: 0, active: true, alpha: 1, background: false, config: config, palette: .dark)
            node.update(now: now, media: 1.5, floatTime: 1.5, active: true, alpha: 1, background: false, config: config, palette: .dark)
            let visual = try XCTUnwrap(node.words.first?.glyphs.first?.visual)
            return (visual.baseAlpha, visual.activeAlpha)
        }

        let all = try opacities(.all)
        XCTAssertGreaterThan(all.0, 0); XCTAssertGreaterThan(all.1, 0)
        let base = try opacities(.base)
        XCTAssertGreaterThan(base.0, 0); XCTAssertEqual(base.1, 0)
        let highlight = try opacities(.highlight)
        XCTAssertEqual(highlight.0, 0); XCTAssertGreaterThan(highlight.1, 0)
    }

    func testBasePassSuppressesEmphasisGlowAutomatically() {
        var config = LyricsConfiguration()
        config.effects.isGlowEnabled = true
        config.appearance.compositing.renderPass = .all
        XCTAssertTrue(config.effectiveGlowEnabled)
        config.appearance.compositing.renderPass = .base
        XCTAssertFalse(config.effectiveGlowEnabled)
        config.appearance.compositing.renderPass = .highlight
        XCTAssertTrue(config.effectiveGlowEnabled)
    }

    @MainActor func testNoPerFrameTextLayoutAndBoundedGlyphCache() throws {
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.performance.cacheBudgetBytes = 1024 * 1024
        try view.load(ttml:Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='1s' end='8s'><span begin='1s' end='8s'>天空 👩🏽‍🚀 é ffi</span></p></div></body></tt>".utf8),playing:true,hostTime:0)
        let count = view.lastFrame!.layoutCount
        for i in 0...600 { let frame = view.render(at:Double(i)/120); XCTAssertEqual(frame.layoutCount,count); XCTAssertLessThanOrEqual(frame.glyphCacheBytes,1024*1024) }
    }

    func testWrappedLinesNeverStartWithLeadingWhitespace() {
        let rawWords = [
            ("If ", 1.0, 1.3), ("you ", 1.3, 1.6), ("draw ", 1.6, 2.0),
            ("that ", 2.0, 2.4), ("line, ", 2.4, 2.8), ("bae, ", 2.8, 3.2),
            ("I ", 3.2, 3.4), ("hope ", 3.4, 3.8), ("you ", 3.8, 4.1),
            ("know ", 4.1, 4.5), ("I'm ", 4.5, 4.8), ("crossing ", 4.8, 5.3),
            ("it", 5.3, 5.6)
        ]
        let words = rawWords.enumerated().map { i, item in
            LyricWord(sourceID: "w-\(i)", text: item.0, range: .init(item.1, item.2))
        }
        let line = LyricLine(sourceID: "line", range: .init(1.0, 5.6), words: words, isWordTimed: true)
        let group = PreparedGroup(source: .init(main: line), main: line, background: nil)
        var config = LyricsConfiguration()
        config.typography.fontSize = 28
        // Using a narrow width of 240 forces multiple line wraps, mirroring the user-reported view
        let layout = TextLayoutEngine().group(group, width: 240, config: config, dynamic: true, hasDuet: false).main
        XCTAssertGreaterThan(layout.words.count, 0)

        // Group placements by their line row (distinct Y origins)
        let rows = Dictionary(grouping: layout.words, by: { round($0.rect.origin.y * 10) / 10 })
        XCTAssertGreaterThan(rows.count, 1, "The narrow width must trigger multiple wrapped rows")

        for (_, rowWords) in rows {
            let sorted = rowWords.sorted { $0.rect.origin.x < $1.rect.origin.x }
            guard let firstWord = sorted.first else { continue }
            // The first word on each row must start exactly at x = 0 (no leading whitespace offset)
            XCTAssertEqual(firstWord.rect.origin.x, 0, accuracy: 0.001, "First word in a wrapped row must start at 0, got \(firstWord.rect.origin.x) for '\(firstWord.atom.word.text)'")
            let firstPieceText = firstWord.pieces.first?.text ?? ""
            XCTAssertFalse(firstPieceText.hasPrefix(" "), "First glyph piece must not be or start with a space")
        }
    }

    private func romanizationTTML(_ romanSpans: [(String, String, String)]) -> String {
        let spans = romanSpans.map {
            "<span begin=\"\($0.1)\" end=\"\($0.2)\" xmlns=\"http://www.w3.org/ns/ttml\">\($0.0)</span>"
        }.joined(separator: " ")
        return """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word" xml:lang="zh-Hant"><head><metadata><iTunesMetadata xmlns="http://music.apple.com/lyric-ttml-internal"><transliterations><transliteration xml:lang="zh-Latn-pinyin"><text for="L1">\(spans)</text></transliteration></transliterations></iTunesMetadata></metadata></head><body><div><p begin="1.000" end="2.600" itunes:key="L1"><span begin="1.000" end="1.300">好</span><span begin="1.300" end="1.900">險</span><span begin="2.100" end="2.600">這個</span></p></div></body></tt>
        """
    }

    /// Romanization pieces are the ones set in the half-size face.
    private func romanText(_ placement: WordPlacement) -> String {
        placement.pieces.filter { Double(CTFontGetSize($0.font)) < placement.fontSize*0.75 }.map(\.text).joined()
    }

    private func layoutLine(_ ttml: String, trackOffset: Double = 0, width: Double = 760, showRomanization: Bool = true) throws -> LineTextLayout {
        let document = try TTMLDecoder().decode(Data(ttml.utf8))
        var config = LyricsConfiguration()
        config.behavior.timing.trackOffset = trackOffset
        config.content.showsRomanization = showRomanization
        let group = try XCTUnwrap(TimingPolicy.prepare(document, config).first)
        return TextLayoutEngine().group(group, width: width, config: config, dynamic: true, hasDuet: false).main
    }

    private func romanizationByWord(_ ttml: String, trackOffset: Double) throws -> [String: String] {
        var result: [String: String] = [:]
        for placement in try layoutLine(ttml, trackOffset: trackOffset).words {
            result[placement.atom.word.text, default: ""] += romanText(placement)
        }
        return result
    }

    func testRomanizationSyllablesStayOnTheirWordsUnderTimingOffset() throws {
        let ttml = romanizationTTML([("hao", "1.000", "1.300"), ("xian", "1.300", "1.900"), ("zhe ge", "2.100", "2.600")])
        for offset in [0, -0.3, 0.4] {
            let roman = try romanizationByWord(ttml, trackOffset: offset)
            XCTAssertEqual(roman["好"], "hao", "offset \(offset)")
            XCTAssertEqual(roman["險"], "xian", "offset \(offset)")
            // Each syllable of a multi-character word sits under its own character.
            XCTAssertEqual(roman["這"], "zhe", "offset \(offset)")
            XCTAssertEqual(roman["個"], "ge", "offset \(offset)")
        }
    }

    func testTimeMatchedRomanizationFollowsTimingOffset() throws {
        // Unequal span counts fall back to time pairing, which must use the
        // same shifted clock as the main words.
        let ttml = romanizationTTML([("hao", "1.000", "1.300"), ("xian", "1.300", "1.900")])
        let roman = try romanizationByWord(ttml, trackOffset: -0.3)
        XCTAssertEqual(roman["好"], "hao")
        XCTAssertEqual(roman["險"], "xian")
        XCTAssertEqual(roman["這"] ?? "", "")
    }

    private let longWordTTML = """
    <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word" xml:lang="zh-Hant"><head><metadata><iTunesMetadata xmlns="http://music.apple.com/lyric-ttml-internal"><transliterations><transliteration xml:lang="zh-Latn-pinyin"><text for="L1"><span begin="57.070" end="59.260" xmlns="http://www.w3.org/ns/ttml">duo shao de lei shui dou mei ban</span> <span begin="59.260" end="59.653" xmlns="http://www.w3.org/ns/ttml">fa</span> <span begin="59.891" end="62.038" xmlns="http://www.w3.org/ns/ttml">ba wo bian cheng</span> <span begin="62.038" end="63.627" xmlns="http://www.w3.org/ns/ttml">ni</span></text></transliteration></transliterations></iTunesMetadata></metadata></head><body><div><p begin="57.070" end="63.627" itunes:key="L1"><span begin="57.070" end="59.260">多少的淚水都沒辦</span><span begin="59.260" end="59.653">法</span><span begin="59.891" end="62.038">把我變成</span><span begin="62.038" end="63.627">你</span></p></div></body></tt>
    """

    func testLongRomanizedWordWrapsAndKeepsEverySyllable() throws {
        // A narrow column forces the eight-character word to wrap. Every
        // syllable must survive, in order, and each row must start flush left
        // with its romanization starting under its first glyph.
        let layout = try layoutLine(longWordTTML, width: 300)
        let rows = Dictionary(grouping: layout.words) { ($0.rect.minY*10).rounded()/10 }
        XCTAssertGreaterThan(rows.count, 1)
        var syllables: [String] = []
        for key in rows.keys.sorted() {
            let row = rows[key]!.sorted { $0.rect.minX < $1.rect.minX }
            XCTAssertEqual(row[0].rect.minX, 0, accuracy: 0.001)
            let first = row[0]
            if let roman = first.pieces.first(where: { Double(CTFontGetSize($0.font)) < first.fontSize*0.75 }) {
                XCTAssertEqual(roman.origin.x, first.pieces[0].origin.x, accuracy: 0.001)
            }
            syllables += row.map(romanText).filter { !$0.isEmpty }
        }
        XCTAssertEqual(syllables.joined(separator: " "), "duo shao de lei shui dou mei ban fa ba wo bian cheng ni")
    }

    func testEachSyllableStartsUnderItsOwnCharacter() throws {
        // Apple sidecars often author one span over several characters, and
        // sometimes over a space ("歡 什麼都不"). Every syllable must still
        // start under its own glyph, and no two syllables may touch.
        let ttml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word" xml:lang="zh-Hant"><head><metadata><iTunesMetadata xmlns="http://music.apple.com/lyric-ttml-internal"><transliterations><transliteration xml:lang="zh-Latn-pinyin"><text for="L1"><span begin="1.000" end="1.600" xmlns="http://www.w3.org/ns/ttml">ni xi</span> <span begin="1.600" end="3.000" xmlns="http://www.w3.org/ns/ttml">huan shen me dou bu</span> <span begin="3.000" end="3.500" xmlns="http://www.w3.org/ns/ttml">shuo</span></text></transliteration></transliterations></iTunesMetadata></metadata></head><body><div><p begin="1.000" end="3.500" itunes:key="L1"><span begin="1.000" end="1.600">你喜</span><span begin="1.600" end="3.000">歡 什麼都不</span><span begin="3.000" end="3.500">說</span></p></div></body></tt>
        """
        let layout = try layoutLine(ttml)
        var syllables: [String] = []
        var previousEnd = -Double.infinity
        for placement in layout.words.sorted(by: { $0.rect.minX < $1.rect.minX }) {
            let small = placement.pieces.filter { Double(CTFontGetSize($0.font)) < placement.fontSize*0.75 }
            guard let first = small.first else { continue }
            let glyph = try XCTUnwrap(placement.pieces.first)
            XCTAssertEqual(first.origin.x, glyph.origin.x, accuracy: 0.001, placement.atom.word.text)
            let start = placement.rect.minX + first.origin.x
            XCTAssertGreaterThan(start, previousEnd, placement.atom.word.text)
            previousEnd = placement.rect.minX + (small.map { $0.origin.x+$0.width }.max() ?? 0)
            syllables.append(small.map(\.text).joined())
        }
        XCTAssertEqual(syllables, ["ni", "xi", "huan", "shen", "me", "dou", "bu", "shuo"])
    }

    func testRomanizationKeepsTheLyricsOwnCharacters() throws {
        // The lyric is cut the same way with or without romanization, so
        // switching it can move words but never re-split them.
        let on = try layoutLine(longWordTTML, showRomanization: true).words.map(\.atom.word.sourceID)
        let off = try layoutLine(longWordTTML, showRomanization: false).words.map(\.atom.word.sourceID)
        XCTAssertEqual(on, off)
    }

    func testHorizontalPaddingOverridesDefaultInset() {
        let word = LyricWord(sourceID: "w", text: "Aligned edge", range: .init(0, 2))
        let line = LyricLine(sourceID: "l", range: .init(0, 2), words: [word])
        let group = PreparedGroup(source: .init(main: line), main: line, background: nil)
        var config = LyricsConfiguration()
        config.layout.horizontalPadding = 32
        let layout = TextLayoutEngine().group(group, width: 393, config: config, dynamic: false, hasDuet: false)
        XCTAssertEqual(layout.main.width, 393 - 64, accuracy: 0.01)

        config.layout.horizontalPadding = 0
        let fullWidth = TextLayoutEngine().group(group, width: 329, config: config, dynamic: false, hasDuet: false)
        XCTAssertEqual(fullWidth.main.width, 329, accuracy: 0.01)
    }

    func testUnspacedTimedTitleWrapsAtExistingSpans() {
        let title = ["Chemtrails", "Over", "The", "Country", "Club", "-", "Lana", "Del", "Rey"]
        let words = title.enumerated().map { i, text in
            LyricWord(sourceID: "\(i)", text: text, range: .init(Double(i) / 50, Double(i + 1) / 50))
        }
        let line = LyricLine(sourceID: "title", range: .init(0, 0.2), words: words, isWordTimed: true)
        let group = PreparedGroup(source: .init(main: line), main: line, background: nil)
        var config = LyricsConfiguration()
        config.typography.fontSize = 30
        for mode in LyricsLineWrapping.allCases {
            config.layout.lineWrapping = mode
            let layout = TextLayoutEngine().group(group, width: 336, config: config, dynamic: true, hasDuet: false).main
            XCTAssertGreaterThan(layout.mainLineCount, 1)
            XCTAssertEqual(layout.words.map { $0.atom.word.text }, title)
            XCTAssertEqual(layout.words.map { $0.atom.word.range }, words.map(\.range))
            XCTAssertLessThanOrEqual(layout.inkWidth, layout.width + 0.001)
        }
    }

    func testSingleOverflowingSpanWrapsWithoutRestartingSweep() throws {
        let text = String(repeating: "abc👩‍👩‍👧‍👦e\u{301}xyz", count: 5)
        let words = [LyricWord(sourceID: "long", text: text, range: .init(0, 2)),
                     LyricWord(sourceID: "tail", text: "end", range: .init(2, 3))]
        let line = LyricLine(sourceID: "l", range: .init(0, 3), words: words, isWordTimed: true)
        let group = PreparedGroup(source: .init(main: line), main: line, background: nil)
        var config = LyricsConfiguration()
        config.effects.groupsEmphasisByWord = false
        config.typography.fontSize = 30
        for mode in LyricsLineWrapping.allCases {
            config.layout.lineWrapping = mode
            let layout = TextLayoutEngine().group(group, width: 200, config: config, dynamic: true, hasDuet: false).main
            let parts = layout.words.filter { $0.atom.source == 0 }
            XCTAssertGreaterThan(parts.count, 2)
            XCTAssertEqual(parts.flatMap { Array($0.atom.word.text) }, Array(text))
            XCTAssertEqual(parts.flatMap { $0.pieces.compactMap(\.characterIndex) }, Array(0..<text.count))
            XCTAssertEqual(layout.mainLineCount, Set(layout.words.map { $0.rect.minY }).count)
            XCTAssertLessThanOrEqual(layout.inkWidth, layout.width + 0.001)
            let path = MaskPath(layout.words, fadeWidth: 0)
            let length = parts.reduce(0) { $0 + $1.width }
            XCTAssertEqual(path.position(at: 0.5), length * 0.25, accuracy: 0.001)
            XCTAssertEqual(path.position(at: 1.5), length * 0.75, accuracy: 0.001)
        }
    }

    func testNaturalWrappingOnCompactWidthAvoidsAggressiveLineBreaks() {
        let sentence = ["Hang", " ", "your", " ", "head", " ", "low", " ", "in", " ", "the", " ", "glow", " ", "of", " ", "the", " ", "vending", " ", "machine"]
        let words = sentence.enumerated().map { i, text in
            LyricWord(sourceID: "\(i)", text: text, range: .init(Double(i) * 0.2, Double(i + 1) * 0.2))
        }
        let line = LyricLine(sourceID: "l", range: .init(0, 5), words: words, isWordTimed: true)
        let group = PreparedGroup(source: .init(main: line), main: line, background: nil)

        var naturalConfig = LyricsConfiguration()
        naturalConfig.typography.fontSize = 34
        naturalConfig.layout.horizontalPadding = 32
        naturalConfig.layout.lineWrapping = .automatic
        let naturalLayout = TextLayoutEngine().group(group, width: 393, config: naturalConfig, dynamic: true, hasDuet: false)

        var balancedConfig = naturalConfig
        balancedConfig.layout.lineWrapping = .balanced
        let balancedLayout = TextLayoutEngine().group(group, width: 393, config: balancedConfig, dynamic: true, hasDuet: false)

        let naturalRows = Set(naturalLayout.main.words.map { Int($0.rect.minY.rounded()) }).count
        let balancedRows = Set(balancedLayout.main.words.map { Int($0.rect.minY.rounded()) }).count
        XCTAssertLessThanOrEqual(naturalRows, balancedRows)
        XCTAssertLessThanOrEqual(naturalRows, 3)
    }

    func testNaturalBreaksPreventSingleCharacterCJKOrphan() {
        // 7 CJK characters in a 6-character column: greedy wrapping would leave
        // "身" alone on line 2; anti-orphan pulls "身外" down to form "身外身".
        let texts = ["还要", "见", "那", "身外", "身"]
        let widths = [60.0, 30.0, 30.0, 60.0, 30.0]
        let breaks = naturalBreaks(widths: widths, texts: texts, width: 180.0)
        XCTAssertEqual(breaks, [3])
    }

    func testNaturalBreaksPreventSingleShortLatinWordOrphan() {
        // Greedy wrapping would leave "me" alone on line 2; anti-orphan pulls "on" down.
        let texts = ["You", " ", "should", " ", "bet", " ", "on", " ", "me"]
        let widths = [45.0, 10.0, 75.0, 10.0, 40.0, 10.0, 30.0, 10.0, 35.0]
        let breaks = naturalBreaks(widths: widths, texts: texts, width: 230.0)
        XCTAssertEqual(breaks, [6])
    }

    func testNaturalBreaksKeepWideSingleWordOnLastLine() {
        // A single long word taking >= 45% of the line width is not treated as an orphan.
        let texts = ["Beyond", " ", "the", " ", "extraordinary"]
        let widths = [80.0, 10.0, 40.0, 10.0, 140.0]
        let breaks = naturalBreaks(widths: widths, texts: texts, width: 220.0)
        XCTAssertEqual(breaks, [4])
    }
}
