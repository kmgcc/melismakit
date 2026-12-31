import CoreText
import XCTest
@testable import MelismaKit
import MelismaKitBenchCore

/// Multilingual layout, baseline, word-by-word highlight, emphasis motion,
/// and layout stability verification across English long words, CJK + Latin + digits,
/// European diacritics, RTL (Arabic & Hebrew), Emoji ZWJ/flag/keycap sequences,
/// and Unicode combining characters.
final class MultilingualVerificationTests: XCTestCase {

    private func decodeMultilingual() throws -> LyricsDocument {
        try TTMLDecoder().decode(Data(SyntheticTTML.corpus(.multilingual).utf8))
    }

    // MARK: - 1. Line Wrapping & Grapheme Cluster Integrity

    func testLongEnglishWordsWrapCleanlyAcrossCompactAndDesktopWidths() throws {
        let doc = try decodeMultilingual()
        let longLine = doc.groups[0].main
        let group = PreparedGroup(source: doc.groups[0], main: longLine, background: nil)
        let engine = TextLayoutEngine()

        for wrapping in [LyricsLineWrapping.natural, .balanced] {
            var config = LyricsConfiguration()
            config.layout.lineWrapping = wrapping
            config.typography.fontSize = 36

            let compact = engine.group(group, width: 320, config: config, dynamic: true, hasDuet: false).main
            let desktop = engine.group(group, width: 760, config: config, dynamic: true, hasDuet: false).main

            XCTAssertGreaterThan(compact.height, 0, "wrapping=\(wrapping)")
            XCTAssertTrue(compact.height.isFinite && desktop.height.isFinite)
            // Compact width must wrap the ultra-long words onto more visual rows than desktop.
            XCTAssertGreaterThan(compact.height, desktop.height, "Compact width should wrap more rows (\(wrapping))")

            let distinctRowYs = Set(compact.words.map { Int($0.rect.origin.y.rounded()) })
            XCTAssertGreaterThanOrEqual(distinctRowYs.count, 3, "Long English words should wrap onto multiple rows at 320pt")
            let pieces = compact.words.flatMap(\.pieces)
            XCTAssertFalse(pieces.isEmpty)
            for piece in pieces {
                XCTAssertTrue(piece.origin.x.isFinite && piece.origin.y.isFinite)
                XCTAssertTrue(piece.width.isFinite && piece.width >= 0)
                XCTAssertGreaterThan(CTFontGetAscent(piece.font) + CTFontGetDescent(piece.font), 0)
            }
        }
    }

    func testGraphemeClustersAndCombiningSequencesStayIntactInLayout() throws {
        let doc = try decodeMultilingual()
        let emojiCombiningGroup = doc.groups[5]
        let prepared = PreparedGroup(source: emojiCombiningGroup, main: emojiCombiningGroup.main, background: nil)
        var config = LyricsConfiguration()
        config.typography.fontSize = 32
        let layout = TextLayoutEngine().group(prepared, width: 360, config: config, dynamic: true, hasDuet: false).main

        let pieces = layout.words.flatMap(\.pieces)
        XCTAssertFalse(pieces.isEmpty)

        // Reassembled text from placed glyph pieces must preserve combining marks and ZWJ sequences.
        let joined = pieces.map(\.text).joined()
        XCTAssertTrue(joined.contains("cafe\u{0301}"), "NFD accent must stay attached to base 'e'")
        XCTAssertTrue(joined.contains("👩\u{200D}👩\u{200D}👧\u{200D}👦"), "ZWJ family emoji must not split")
        XCTAssertTrue(joined.contains("🇯🇵"), "Regional indicator flag must not split")
        XCTAssertTrue(joined.contains("1\u{FE0F}\u{20E3}"), "Keycap emoji sequence must not split")

        // Every individual piece containing a combining accent or ZWJ must contain valid, non-empty geometry.
        for piece in pieces {
            XCTAssertFalse(piece.text.isEmpty)
            XCTAssertTrue(piece.origin.x.isFinite && piece.origin.y.isFinite)
            XCTAssertTrue(piece.width.isFinite && piece.width >= 0)
            XCTAssertGreaterThan(CTFontGetAscent(piece.font) + CTFontGetDescent(piece.font), 0)
            // No piece should start with a bare combining mark or ZWJ detached from its base.
            if let firstScalar = piece.text.unicodeScalars.first {
                XCTAssertNotEqual(firstScalar.value, 0x0301, "Combining acute accent detached into its own piece")
                XCTAssertNotEqual(firstScalar.value, 0x0308, "Combining diaeresis detached into its own piece")
                XCTAssertNotEqual(firstScalar.value, 0x200D, "ZWJ detached at piece start")
                XCTAssertNotEqual(firstScalar.value, 0x20E3, "Combining enclosing keycap detached")
            }
        }
    }

    // MARK: - 2. Shared Baseline Across Mixed Scripts & European Diacritics

    func testMixedCJKLatinDigitsAndEuropeanDiacriticsShareBaselinePerVisualRow() throws {
        let latinFamily = ["Helvetica Neue", "Arial"].first(where: fontFamilyAvailable)
        let cjkFamily = ["PingFang SC", "Hiragino Sans GB"].first(where: fontFamilyAvailable)
        guard let latinFamily, let cjkFamily else {
            throw XCTSkip("Requires installed Latin and CJK test fonts")
        }

        let doc = try decodeMultilingual()
        var config = LyricsConfiguration()
        config.typography.fontFamily = latinFamily
        config.typography.cjkFontFamily = cjkFamily
        config.typography.fontWeight = .semibold
        config.typography.fontSize = 38
        let engine = TextLayoutEngine()

        // Test both mixed CJK/Latin/digits (index 1) and European diacritics + Greek (index 2).
        for groupIndex in [1, 2] {
            let source = doc.groups[groupIndex]
            let prepared = PreparedGroup(source: source, main: source.main, background: nil)
            for dynamic in [false, true] {
                let layout = engine.group(prepared, width: 760, config: config, dynamic: dynamic, hasDuet: false).main
                let pieces = layout.words.flatMap(\.pieces)
                XCTAssertFalse(pieces.isEmpty)

                // Group pieces by visual row (clustered within 12pt of baseline) and verify every
                // piece on the same visual row shares an identical baseline within 0.001pt.
                var rows: [[GlyphPlacement]] = []
                for piece in pieces {
                    let b = Double(piece.origin.y) + Double(CTFontGetAscent(piece.font))
                    if let rowIdx = rows.firstIndex(where: { row in
                        guard let first = row.first else { return false }
                        let fb = Double(first.origin.y) + Double(CTFontGetAscent(first.font))
                        return abs(b - fb) < 12.0
                    }) {
                        rows[rowIdx].append(piece)
                    } else {
                        rows.append([piece])
                    }
                }
                for (rIdx, row) in rows.enumerated() {
                    let expected = Double(row[0].origin.y) + Double(CTFontGetAscent(row[0].font))
                    for piece in row {
                        let actual = Double(piece.origin.y) + Double(CTFontGetAscent(piece.font))
                        XCTAssertEqual(
                            actual, expected, accuracy: 0.001,
                            "group=\(groupIndex) dynamic=\(dynamic) row=\(rIdx) piece=\(piece.text)"
                        )
                    }
                }
            }
        }
    }

    // MARK: - 3. Word-by-Word Highlight Progression Across All Scripts (incl. RTL)

    func testWordByWordHighlightProgressesMonotonicallyAcrossAllMultilingualLines() throws {
        let doc = try decodeMultilingual()
        var config = LyricsConfiguration()
        config.typography.fontSize = 34
        config.effects.highlightMode = .smooth
        let engine = TextLayoutEngine()

        for (index, group) in doc.groups.enumerated() {
            let prepared = PreparedGroup(source: group, main: group.main, background: nil)
            let layout = engine.group(prepared, width: 390, config: config, dynamic: true, hasDuet: false).main
            XCTAssertTrue(layout.isDynamic, "Group \(index) should use dynamic word timing")
            XCTAssertGreaterThan(layout.words.count, 1, "Group \(index) should have multiple timed words")

            let node = LineNode(layout, config: config, previous: nil, now: 0)
            let start = group.main.range.start
            let end = try XCTUnwrap(group.main.range.end)
            let samples = 12
            var cursors: [Double] = []
            for step in 0...samples {
                let t = start + (end - start) * Double(step) / Double(samples)
                node.update(now: t, media: t, floatTime: t, active: true, alpha: 1, background: false, config: config, seek: step == 0)
                let cursor = node.renderedCursor
                XCTAssertTrue(cursor.isFinite, "Group \(index) cursor must stay finite at t=\(t)")
                cursors.append(cursor)
            }

            // Sweep cursor must be non-decreasing across the line and advance strictly from start to end.
            for i in 1..<cursors.count {
                XCTAssertGreaterThanOrEqual(
                    cursors[i], cursors[i - 1] - 0.001,
                    "Group \(index) sweep cursor moved backward from \(cursors[i - 1]) to \(cursors[i])"
                )
            }
            XCTAssertGreaterThan(
                try XCTUnwrap(cursors.last), try XCTUnwrap(cursors.first),
                "Group \(index) sweep cursor must advance across timed words"
            )

            // Every glyph visual at midpoint must have finite frame, opacity, and sweep boundary.
            let mid = (start + end) * 0.5
            node.update(now: mid, media: mid, floatTime: mid, active: true, alpha: 1, background: false, config: config)
            let visuals = node.words.flatMap { $0.glyphs.compactMap(\.visual) }
            XCTAssertFalse(visuals.isEmpty, "Group \(index) should emit glyph visuals")
            for visual in visuals {
                XCTAssertTrue(visual.frame.origin.x.isFinite && visual.frame.origin.y.isFinite)
                XCTAssertTrue(visual.frame.width.isFinite && visual.frame.height.isFinite)
                XCTAssertTrue(visual.sweepBoundary.isFinite)
                XCTAssertTrue(visual.activeAlpha.isFinite && visual.baseAlpha.isFinite)
            }
        }
    }

    // MARK: - 4. Emphasis Motion & Glow on Long Multilingual Syllables + Reduce Motion

    func testEmphasisLiftAndGlowActivateOnSustainedSyllablesAndRespectReduceMotion() throws {
        let doc = try decodeMultilingual()
        let engine = TextLayoutEngine()

        // Test default word-grouped emphasis on sustained multilingual words (<= 7 UTF-16 units, >= 1s):
        // Group 1 ("FM98.5" 1.4s), Group 2 ("Ωmega" 1.5s), Group 3 ("الليل" 1.3s)
        // plus raw-segment emphasis (`groupsEmphasisByWord = false`) on Group 0 ("electroencephalographically" 1.8s).
        let cases: [(groupIndex: Int, groupsByWord: Bool)] = [
            (0, false),
            (1, true),
            (2, true),
            (3, true),
        ]
        for (groupIndex, groupsByWord) in cases {
            let group = doc.groups[groupIndex]
            let prepared = PreparedGroup(source: group, main: group.main, background: nil)
            let targetWord = try XCTUnwrap(group.main.words.max(by: { ($0.range.duration ?? 0) < ($1.range.duration ?? 0) }))
            let wordStart = targetWord.range.start
            let wordDur = try XCTUnwrap(targetWord.range.duration)
            XCTAssertGreaterThanOrEqual(wordDur, 1.3)

            var normalConfig = LyricsConfiguration()
            normalConfig.effects.isEmphasisEnabled = true
            normalConfig.effects.groupsEmphasisByWord = groupsByWord
            normalConfig.effects.isGlowEnabled = true
            let layout = engine.group(prepared, width: 760, config: normalConfig, dynamic: true, hasDuet: false).main

            let normalNode = LineNode(layout, config: normalConfig, previous: nil, now: 0)
            let peakTime = wordStart + wordDur * 0.45
            normalNode.update(
                now: peakTime,
                media: peakTime,
                floatTime: peakTime,
                active: true,
                alpha: 1,
                background: false,
                config: normalConfig,
                reduceMotion: false,
                seek: true
            )
            let peakVisuals = normalNode.words.flatMap { $0.glyphs.compactMap(\.visual) }
            XCTAssertTrue(
                peakVisuals.contains { $0.glowOpacity > 0.01 },
                "Group \(groupIndex) sustained word '\(targetWord.text)' should emit emphasis glow"
            )

            // Under Reduce Motion, glyph frames stay strictly anchored without emphasis lift/scale drift.
            let reducedNode = LineNode(layout, config: normalConfig, previous: nil, now: 0)
            reducedNode.update(
                now: peakTime,
                media: peakTime,
                floatTime: peakTime,
                active: true,
                alpha: 1,
                background: false,
                config: normalConfig,
                reduceMotion: true,
                seek: true
            )
            let baselineNode = LineNode(layout, config: normalConfig, previous: nil, now: 0)
            baselineNode.update(
                now: 0,
                media: 0,
                floatTime: 0,
                active: true,
                alpha: 1,
                background: false,
                config: normalConfig,
                reduceMotion: true,
                seek: true
            )
            let reducedFrames = reducedNode.words.flatMap { $0.glyphs.compactMap(\.visual).map(\.frame) }
            let baselineFrames = baselineNode.words.flatMap { $0.glyphs.compactMap(\.visual).map(\.frame) }
            XCTAssertEqual(reducedFrames.count, baselineFrames.count)
            for (r, b) in zip(reducedFrames, baselineFrames) {
                XCTAssertEqual(r.origin.y, b.origin.y, accuracy: 0.01, "Reduce Motion must suppress emphasis lift (group \(groupIndex))")
                XCTAssertEqual(r.height, b.height, accuracy: 0.01, "Reduce Motion must suppress emphasis scale (group \(groupIndex))")
            }
        }
    }

    // MARK: - 5. End-to-End View Layout Stability Across Resizes & Script Mixes

    @MainActor
    func testMultilingualViewStabilityAcrossPlaybackAndViewportResizes() throws {
        let ttmlData = Data(SyntheticTTML.corpus(.multilingual).utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        try view.load(ttml: ttmlData, mediaDuration: 30.2, time: 0, playing: true, hostTime: 0)

        let widths: [CGFloat] = [760, 390, 320, 760]
        var hostTime = 0.0
        for (passIndex, width) in widths.enumerated() {
            view.frame.size = CGSize(width: width, height: 700)
            // Step across all 6 multilingual groups (0s .. 29s).
            for step in 0..<15 {
                let media = Double(step) * 2.0
                hostTime += 0.25
                view.synchronize(time: media, playing: true, rate: 1.0, seek: step == 0, hostTime: hostTime)
                let frame = view.render(at: hostTime)
                XCTAssertEqual(frame.groups.count, 6, "width=\(width)")
                for g in frame.groups {
                    XCTAssertTrue(g.y.isFinite, "NaN/Inf y at width=\(width) group=\(g.index)")
                    XCTAssertTrue(g.height.isFinite && g.height > 0, "Invalid height at width=\(width) group=\(g.index)")
                    XCTAssertTrue(g.scale.isFinite && g.scale > 0, "Invalid scale at width=\(width) group=\(g.index)")
                    XCTAssertTrue(g.opacity.isFinite && g.opacity >= 0 && g.opacity <= 1.001)
                }
                // Groups must stay strictly ordered top-to-bottom without collapsing into one another.
                for i in 1..<frame.groups.count {
                    XCTAssertGreaterThan(
                        frame.groups[i].y, frame.groups[i - 1].y,
                        "Rows inverted at width=\(width) media=\(media) idx=\(i)"
                    )
                }
            }
            // Once settled at a fixed width, consecutive renders must not trigger extra relayouts.
            let settled1 = view.render(at: hostTime + 0.05)
            let settled2 = view.render(at: hostTime + 0.10)
            XCTAssertEqual(
                settled2.layoutCount, settled1.layoutCount,
                "Unexpected relayout thrash at steady width \(width) (pass \(passIndex))"
            )
            hostTime += 0.2
        }

        // Seek back to group 0 and toggle translations off/on: visible row height shrinks and recovers cleanly.
        view.synchronize(time: 0.5, playing: true, rate: 1.0, seek: true, hostTime: hostTime)
        _ = view.render(at: hostTime + 0.05)

        view.configuration.content.showsTranslation = false
        let noTrans = view.render(at: hostTime + 0.1)
        XCTAssertTrue(noTrans.groups.allSatisfy { $0.height.isFinite && $0.height > 0 })

        view.configuration.content.showsTranslation = true
        let withTrans = view.render(at: hostTime + 0.2)
        XCTAssertTrue(withTrans.groups.allSatisfy { $0.height.isFinite && $0.height > 0 })
        XCTAssertGreaterThan(withTrans.groups[0].height, noTrans.groups[0].height)
    }
}
