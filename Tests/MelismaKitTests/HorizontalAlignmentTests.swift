import CoreGraphics
import Metal
import XCTest
@testable import MelismaKit

final class HorizontalAlignmentTests: XCTestCase {
    private func group(_ main: LyricLine, backing: LyricLine? = nil, width: Double = 340,
                       config: LyricsConfiguration, duet: Bool = false, dynamic: Bool = false) -> GroupTextLayout {
        TextLayoutEngine().group(.init(source: .init(main: main, background: backing), main: main, background: backing),
                                 width: width, config: config, dynamic: dynamic, hasDuet: duet)
    }

    func testOldPresetAndPublicRoundTrip() throws {
        var config = LyricsConfiguration()
        config.layout.focusOffset = 119
        config.layout.horizontalPadding = 23
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
        var layout = try XCTUnwrap(json["layout"] as? [String: Any])
        layout.removeValue(forKey: "horizontalAlignment")
        json["layout"] = layout
        XCTAssertEqual(try JSONDecoder().decode(LyricsConfiguration.self, from: JSONSerialization.data(withJSONObject: json)), config)
        for alignment in LyricsHorizontalAlignment.allCases {
            var next = config
            next.layout.horizontalAlignment = alignment
            XCTAssertEqual(try JSONDecoder().decode(LyricsConfiguration.self, from: JSONEncoder().encode(next)), next)
            XCTAssertEqual(next.diff(from: config).contains(.layout), alignment != .left)
            XCTAssertFalse(next.diff(from: config).contains(.timeline))
            XCTAssertFalse(next.diff(from: config).contains(.rasterReset))
        }
    }

    func testWrappingAndSecondaryRowsAlignIndividuallyWithoutChangingTheSweep() throws {
        let words = [
            LyricWord(text: "測", range: .init(0, 0.4), ruby: [.init(text: "そく", range: .init(0, 0.4))]),
            LyricWord(text: " marker ", range: .init(0.4, 0.9)),
            LyricWord(text: "視", range: .init(0.9, 1.2)),
            LyricWord(text: " " + String(repeating: "long test word ", count: 14), range: .init(1.2, 2.8)),
        ]
        let line = LyricLine(range: .init(0, 3), words: words,
                             translations: [.init(language: "en", text: "Note")],
                             romanizations: [.init(language: "ja-Latn", text: "so ku")], isWordTimed: true)
        let backing = LyricLine(range: .init(0, 3), text: "Echo", isBackground: true)
        var config = LyricsConfiguration()
        config.content.showsTranslation = true
        config.content.showsRomanization = true
        config.content.showsRuby = true
        config.effects.isEmphasisEnabled = false
        config.typography.fontSize = 29

        for width in [315.0, 760] {
            config.layout.horizontalAlignment = .left
            let reference = group(line, width: width, config: config, dynamic: true).main
            let baseMask = MaskPath(reference.words, fadeWidth: 12)
            for alignment in LyricsHorizontalAlignment.allCases {
                config.layout.horizontalAlignment = alignment
                let layout = group(line, backing: backing, width: width, config: config, dynamic: true)
                let main = layout.main
                let rows = Dictionary(grouping: main.words, by: { $0.rect.minY })
                XCTAssertGreaterThan(rows.count, 1)
                for row in rows.values {
                    let left = try XCTUnwrap(row.first).rect.minX
                    let right = try XCTUnwrap(row.last).rect.maxX
                    let slack = max(0, main.width - (right - left))
                    let expected = alignment == .left ? 0.0 : alignment == .right ? slack : slack / 2
                    XCTAssertEqual(left, expected, accuracy: 0.001)
                }
                XCTAssertEqual(main.words.map { $0.atom.word.range }, reference.words.map { $0.atom.word.range })
                XCTAssertEqual(main.words.map { $0.pieces.map(\.origin) }, reference.words.map { $0.pieces.map(\.origin) })
                let mask = MaskPath(main.words, fadeWidth: 12)
                for time in [0.1, 0.55, 1.0, 1.7, 2.6] {
                    XCTAssertEqual(mask.position(at: time), baseMask.position(at: time), accuracy: 0.001)
                }
                let translation = try XCTUnwrap(main.sublines.first { $0.text == "Note" })
                let roman = try XCTUnwrap(main.sublines.first { $0.text == "so ku" })
                let bg = try XCTUnwrap(layout.background)
                let bgWord = try XCTUnwrap(bg.words.first)
                func expectedX(_ runWidth: Double, in width: Double) -> Double {
                    switch alignment {
                    case .left: return 0
                    case .center: return (width - runWidth) / 2
                    case .right: return width - runWidth
                    }
                }
                XCTAssertEqual(translation.origin.x, expectedX(translation.width, in: main.width), accuracy: 0.001)
                XCTAssertEqual(roman.origin.x, expectedX(roman.width, in: main.width), accuracy: 0.001)
                XCTAssertEqual(bgWord.rect.minX, expectedX(bgWord.width, in: bg.width), accuracy: 0.001)
            }
        }
    }

    func testHardBreakAndTimedRomanizationAttachToTheirOwnRows() throws {
        let words: [LyricWord] = [.init(text: "島", range: .init(0, 1)), .init(text: "\n", range: .init(1, 1)),
                                  .init(text: "橋", range: .init(1, 2))]
        let notes: [LyricWord] = [.init(text: "shima", range: .init(0, 1)), .init(text: "hashi", range: .init(1, 2))]
        let line = LyricLine(range: .init(0, 2), words: words, romanizations: [.init(language: "ja", words: notes)], isWordTimed: true)
        var config = LyricsConfiguration()
        config.layout.horizontalAlignment = .right
        config.effects.isEmphasisEnabled = false
        config.content.showsRomanization = true
        let result = group(line, config: config, dynamic: true).main
        XCTAssertEqual(result.words.count, 2)
        XCTAssertEqual(result.mainLineCount, 2)
        for (word, note) in zip(result.words, notes) {
            XCTAssertEqual(word.rect.maxX, result.width, accuracy: 0.001)
            let syllable = try XCTUnwrap(word.pieces.first { $0.text == note.text })
            XCTAssertEqual(syllable.origin.x, try XCTUnwrap(word.pieces.first).origin.x, accuracy: 0.001)
        }
    }

    func testDuetsOverrideGlobalAlignmentAndRTLKeepsItsLogicalOrder() throws {
        var config = LyricsConfiguration()
        config.layout.horizontalAlignment = .center
        let line = LyricLine(range: .init(0, 2), text: "مرحبا بالعالم")
        var other = line
        other.isDuet = true
        let lhs = group(line, config: config, duet: true).main
        let rhs = group(other, config: config, duet: true).main
        XCTAssertEqual(try XCTUnwrap(lhs.words.first).rect.minX, 0, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(rhs.words.last).rect.maxX, rhs.width, accuracy: 0.001)
        for alignment in LyricsHorizontalAlignment.allCases {
            config.layout.horizontalAlignment = alignment
            let solo = group(line, config: config).main
            XCTAssertEqual(solo.words.map { $0.atom.word.text }, lhs.words.map { $0.atom.word.text })
            if alignment == .center {
                XCTAssertEqual((try XCTUnwrap(solo.words.first).rect.minX + XCTUnwrap(solo.words.last).rect.maxX) / 2,
                               solo.width / 2, accuracy: 0.001)
            }
        }
    }

    @MainActor
    func testInterludeFollowsTheActiveColumnAfterSeekingAndInstallingANewDocument() throws {
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 640, height: 480))
        view.configuration.motion.isSpringEnabled = false
        view.configuration.layout.horizontalPadding = 30
        view.configuration.layout.horizontalAlignment = .center
        func document(duet: Bool) -> LyricsDocument {
            .init(groups: [.init(main: .init(range: .init(0, 2), text: "First")),
                           .init(main: .init(range: .init(12, 18), text: "Second", isDuet: duet))])
        }
        view.install(document: document(duet: false), time: 1, playing: true, hostTime: 0)
        view.synchronize(time: 5, playing: true, seek: true, hostTime: 1)
        let centered = try XCTUnwrap(view.render(at: 1.2).interlude)
        XCTAssertEqual(centered.x + centered.width / 2, 320, accuracy: 0.001)
        view.configuration.layout.horizontalAlignment = .right
        view.finishLayout(at: 1.3)
        let right = try XCTUnwrap(view.render(at: 1.3).interlude)
        XCTAssertGreaterThan(right.x, centered.x + 100)
        view.configuration.layout.horizontalAlignment = .center
        view.install(document: document(duet: true), time: 5, playing: true, hostTime: 2)
        let duet = try XCTUnwrap(view.render(at: 2.2).interlude)
        XCTAssertEqual(duet.x, right.x, accuracy: 0.001)
    }

    @MainActor
    func testLyricsViewSwitchWhilePausedActuallyMovesRenderedInkWithoutReflowOnSubsequentFrames() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal required for glyph readback") }
        let width = 640, height = 380
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: width, height: height))
        view.configuration.motion.isSpringEnabled = false
        view.configuration.layout.focusPosition = 0.5
        view.configuration.layout.focusOffset = 0
        view.configuration.layout.focusAnchor = .center
        view.configuration.layout.horizontalPadding = 36
        view.configuration.effects.isGlowEnabled = false
        view.configuration.effects.isBlurEnabled = false
        view.configuration.effects.isInactiveRowScaleEnabled = false
        view.reduceMotionOverride = true
        let document = LyricsDocument(groups: [.init(main: .init(range: .init(0, 10), text: "MMMM"))])
        view.install(document: document, time: 3, playing: false, hostTime: 0)
        var ink: [LyricsHorizontalAlignment: ClosedRange<Int>] = [:]
        for (index, alignment) in LyricsHorizontalAlignment.allCases.enumerated() {
            view.configuration.layout.horizontalAlignment = alignment
            let now = Double(index + 1)
            view.finishLayout(at: now)
            let frame = view.render(at: now)
            let image = try XCTUnwrap(view.snapshotImage(scale: 1))
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            var lo = width, hi = -1
            for y in 0..<height {
                for x in 0..<width where bytes[4 * (y * width + x) + 3] > 32 {
                    lo = min(lo, x); hi = max(hi, x)
                }
            }
            XCTAssertLessThan(lo, hi)
            guard lo < hi else { return }
            ink[alignment] = lo...hi
            let row = try XCTUnwrap(frame.groups.first)
            XCTAssertEqual(view.groupIndex(at: CGPoint(x: Double(lo + hi) / 2, y: row.y + row.height / 2)), 0)
            for i in 1...6 { XCTAssertEqual(view.render(at: now + Double(i) / 60).layoutCount, frame.layoutCount) }
        }
        let left = try XCTUnwrap(ink[.left]), center = try XCTUnwrap(ink[.center]), right = try XCTUnwrap(ink[.right])
        XCTAssertEqual(Double(center.lowerBound + center.upperBound) / 2, Double(width) / 2, accuracy: 4)
        XCTAssertEqual(Double(width - 1 - right.upperBound), Double(left.lowerBound), accuracy: 4)
        XCTAssertLessThan(left.upperBound, center.lowerBound)
        XCTAssertLessThan(center.upperBound, right.lowerBound)
    }
}
