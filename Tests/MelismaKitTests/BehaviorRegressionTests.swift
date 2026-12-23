#if os(macOS)
import AppKit
#endif
import NaturalLanguage
import XCTest
@testable import MelismaKit

final class BehaviorRegressionTests: XCTestCase {
    func testPillFadeIsFastInSlowOutAndRetargetsWithoutJumping() {
        var fade = LyricsPillFade()
        func sample(_ target: Double, _ t: Double) -> Double {
            fade.sample(target: target, at: t, spring: .position, animated: true)
        }
        XCTAssertEqual(sample(0.07, 0), 0)
        XCTAssertGreaterThan(sample(0.07, 0.05), 0.05)
        XCTAssertEqual(sample(0, 0.1), 0.07, accuracy: 0.001)
        let midway = sample(0, 0.2)
        XCTAssertGreaterThan(midway, 0.035)
        XCTAssertLessThan(midway, 0.07)
        XCTAssertEqual(sample(0.14, 0.2), midway, accuracy: 0.0001)
        XCTAssertEqual(sample(0, 0.35), 0.14, accuracy: 0.001)
        XCTAssertEqual(sample(0, 0.95), 0)
        XCTAssertFalse(fade.animating)
    }

    func testAuthoredEmphasisDoesNotChangeWrappingOrWordTiming() throws {
        let line = LyricLine(sourceID: "line", range: .init(0, 3), words: [
            LyricWord(sourceID: "a", text: "sum", range: .init(0, 0.2)),
            LyricWord(sourceID: "b", text: "m", range: .init(0.2, 1.5)),
            LyricWord(sourceID: "c", text: "er", range: .init(1.5, 1.7)),
            LyricWord(sourceID: "d", text: "天空", range: .init(1.7, 3))
        ], isWordTimed: true)
        let grouped = makeAtoms(line, dynamic: true)
        let precise = makeAtoms(line, dynamic: true, groupsEmphasisByWord: false)
        XCTAssertEqual(grouped.map(\.chunk), precise.map(\.chunk))
        XCTAssertEqual(grouped.map(\.word.range), precise.map(\.word.range))
        XCTAssertEqual(grouped.first?.emphasis?.characters, 6)
        XCTAssertNil(precise[0].emphasis)
        XCTAssertEqual(precise[1].emphasis?.characters, 1)
        XCTAssertEqual(precise[1].emphasis?.start, 0.2)
        XCTAssertNil(precise[2].emphasis)
        XCTAssertEqual(precise[3].emphasis?.characters, 2)
        XCTAssertEqual(precise[4].characterOffset, 1)
        var stretched = line
        stretched.words[0].range.end = 1.1
        XCTAssertNil(makeAtoms(stretched, dynamic: true, groupsEmphasisByWord: false, authored: line)[0].emphasis)

        var config = LyricsConfiguration()
        config.effects.groupsEmphasisByWord = false
        XCTAssertTrue(config.diff(from: LyricsConfiguration()).contains(.layout))
        let data = try JSONEncoder().encode(config.effects)
        let decoded = try JSONDecoder().decode(LyricsConfiguration.Effects.self, from: data)
        XCTAssertFalse(decoded.groupsEmphasisByWord)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "groupsEmphasisByWord")
        let old = try JSONDecoder().decode(LyricsConfiguration.Effects.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertTrue(old.groupsEmphasisByWord)
    }

    func testReusedTokenizerMatchesFreshTokenizerAcrossLanguages() {
        let tokenizer = NLTokenizer(unit: .word)
        let texts = ["我想要自由，hello world", "夜に駆ける、さようなら", "Hello again, 世界！", "한글 노래"]
        for dynamic in [false, true] {
            for text in texts + Array(texts.reversed()) {
                let word = LyricWord(sourceID: "w", text: text, range: .init(0, 2))
                let line = LyricLine(sourceID: "l", range: .init(0, 2), words: [word], isWordTimed: dynamic)
                let fresh = makeAtoms(line, dynamic: dynamic)
                let reused = makeAtoms(line, dynamic: dynamic, tokenizer: tokenizer)
                XCTAssertEqual(reused.map(\.word.text), fresh.map(\.word.text), text)
                XCTAssertEqual(reused.map(\.chunk), fresh.map(\.chunk), text)
                XCTAssertEqual(reused.map(\.word.range.start), fresh.map(\.word.range.start), text)
                XCTAssertEqual(reused.map(\.word.range.end), fresh.map(\.word.range.end), text)
            }
            let words = texts.enumerated().map { index, text in
                LyricWord(sourceID: "w\(index)", text: text, range: .init(Double(index), Double(index + 1)))
            }
            let mixedLine = LyricLine(sourceID: "mixed", range: .init(0, Double(words.count)), words: words, isWordTimed: dynamic)
            let fresh = makeAtoms(mixedLine, dynamic: dynamic)
            let reused = makeAtoms(mixedLine, dynamic: dynamic, tokenizer: tokenizer)
            XCTAssertEqual(reused.map(\.word.text), fresh.map(\.word.text))
            XCTAssertEqual(reused.map(\.chunk), fresh.map(\.chunk))
        }
    }

    private let fixture = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='3s'><span begin='0s' end='1.5s'>First </span><span begin='1.5s' end='3s'>line</span></p><p begin='3s' end='6s'><span begin='3s' end='4.5s'>Second </span><span begin='4.5s' end='6s'>line</span></p><p begin='6s' end='9s'><span begin='6s' end='7.5s'>Third </span><span begin='7.5s' end='9s'>line</span></p><p begin='9s' end='12s'><span begin='9s' end='10.5s'>Fourth </span><span begin='10.5s' end='12s'>line</span></p></div></body></tt>".utf8)

    @MainActor func testHoverKeepsViewportSharpAndOutsideMotionDoesNotRestartExitDelay() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.motion.exitBlurDelay = 0
        try view.load(ttml:fixture,playing:true,hostTime:0)
        let before = view.render(at:2.9)
        XCTAssertGreaterThan(before.groups[1].blur,1.2)
        let transition = view.render(at:3.01)
        XCTAssertGreaterThan(transition.groups[1].blur,1.2)
        let settled = view.render(at:3.6)
        XCTAssertEqual(settled.groups[1].blur,0,accuracy:0.001)
        XCTAssertGreaterThan(settled.groups[0].blur,1.2)
        view.synchronize(time: 3.6, playing: false, hostTime: 3.6)
        view.configuration.behavior.interaction.pointerExitDelay = 0.4
        // A point in the viewport without any glyph or row under it.
        let aboveRows = try XCTUnwrap((0..<720).lazy.map { CGPoint(x: 12, y: $0) }.first {
            view.groupIndex(at: $0) == nil
        })
        view.updatePointerLocation(aboveRows, hostTime: 3.6)
        _ = view.render(at: 3.6)
        let hovered = view.render(at: 4.2)
        XCTAssertTrue(hovered.groups.allSatisfy { $0.blur < 0.001 })
        XCTAssertTrue(view.render(at: 9.0).groups.allSatisfy { $0.blur < 0.001 })
        XCTAssertTrue(hovered.following)
        let outside = CGPoint(x: -5, y: aboveRows.y)
        view.updatePointerLocation(outside, hostTime: 9.0)
        XCTAssertTrue(view.render(at: 9.2).groups.allSatisfy { $0.blur < 0.001 })
        _ = view.render(at: 9.41)
        let restored = view.render(at: 10.0)
        XCTAssertGreaterThan(restored.groups[0].blur, 1.2)
        view.updatePointerLocation(CGPoint(x: -12, y: aboveRows.y + 3), hostTime: 10.0)
        _ = view.render(at: 10.0)
        XCTAssertEqual(view.render(at: 10.3).groups.map(\.blur), restored.groups.map(\.blur))
    }

    @MainActor func testBlurredGroupIndicesTrackFrameBlur() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml:fixture,playing:true,hostTime:0)
        _ = view.render(at:2.9)
        let frame = view.render(at:3.6)
        let blurred = frame.groups.filter { $0.blur > 0.01 }.map(\.index)
        XCTAssertFalse(blurred.isEmpty, "The exiting and upcoming rows should carry blur")
        XCTAssertEqual(view.blurredGroupIndices, blurred)
    }

    @MainActor func testRepeatedRenderAtOneHostTimeKeepsBlurStable() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml:fixture,playing:true,hostTime:0)
        _ = view.render(at:2)
        _ = view.render(at:2.9)
        let first = view.render(at:3.6)
        let second = view.render(at:3.6)
        XCTAssertTrue(first.groups.contains { $0.blur > 0.01 })
        XCTAssertEqual(first.groups.map(\.blur), second.groups.map(\.blur))
    }

    @MainActor func testAllParallelRowsStaySharpWhenTTMLRangesOverlap() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='4s'><span begin='0s' end='4s'>Main</span></p><p begin='2s' end='6s'><span begin='2s' end='6s'>Background</span></p><p begin='4.5s' end='7.5s'><span begin='4.5s' end='7.5s'>Next</span></p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.motion.exitBlurDelay = 0
        try view.load(ttml:data,playing:true,hostTime:0)
        let frame = view.render(at:3)
        XCTAssertEqual(frame.timeline.focus,0)
        XCTAssertEqual(frame.groups[0].blur,0,accuracy:0.001)
        // Blur transitions are intentionally eased; once the overlap has
        // settled, every concurrently highlighted row is sharp.
        let settled = view.render(at:3.6)
        XCTAssertEqual(settled.groups[0].blur,0,accuracy:0.001)
        XCTAssertEqual(settled.groups[1].blur,0,accuracy:0.001)
        let held = view.render(at:4.28)
        XCTAssertFalse(held.groups[0].active)
        XCTAssertTrue(held.timeline.highlighted.contains(0))
        XCTAssertEqual(held.groups[0].blur, 0, accuracy: 0.001)
        let handoff = view.render(at:4.51)
        XCTAssertFalse(handoff.timeline.highlighted.contains(0))
        let leaving = view.render(at:4.58)
        XCTAssertLessThan(leaving.groups[0].y, handoff.groups[0].y)
        XCTAssertGreaterThan(leaving.groups[0].blur, 0.001)
        XCTAssertEqual(leaving.groups[1].blur, 0, accuracy: 0.001)
        view.render(at:5.8)
        let next = view.render(at:6.4)
        XCTAssertEqual(next.timeline.focus,1)
        XCTAssertEqual(next.timeline.highlighted,[1,2])
        XCTAssertGreaterThan(next.groups[0].blur,1.2)
        XCTAssertEqual(next.groups[1].blur,0,accuracy:0.001)
        XCTAssertEqual(next.groups[2].blur,0,accuracy:0.001)
        // A completed middle row is still AMLL-buffered while the long main
        // row and the next duet row overlap. It must retain the active scale
        // instead of shrinking as soon as its own range ends.
        XCTAssertEqual(next.groups[1].scale,1,accuracy:0.001)
    }

    @MainActor func testExpiredFocusBlursDuringAnInterlude() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='2s'><span begin='0s' end='2s'>First</span></p><p begin='4s' end='6s'><span begin='4s' end='6s'>Second</span></p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml:data,playing:true,hostTime:0)
        view.render(at:1)
        view.render(at:2.5)
        let gap = view.render(at:3.1)
        XCTAssertTrue(gap.timeline.playing.isEmpty)
        XCTAssertGreaterThan(gap.groups[0].blur,1.2)
        XCTAssertGreaterThan(gap.groups[1].blur,1.2)
    }

    @MainActor func testInterludeKeepsPreviousRowInPlaceAndCentersDots() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='2s'>阖上眼我就是自由灵魂</p><p begin='8s' end='10s'>就闭上眼 当我</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.motion.isSpringEnabled = false
        view.configuration.motion.focusesInterludeSlot = false
        view.configuration.layout.focusAnchor = .center
        view.configuration.effects.isBlurEnabled = false
        try view.load(ttml:data,playing:true,hostTime:0)

        let beforeGap = view.render(at:1.9)
        let inGap = view.render(at:3.0)
        guard let dots = inGap.interlude else {
            return XCTFail("Expected a visible interlude frame")
        }
        XCTAssertEqual(inGap.timeline.interlude?.anchor,0)
        // Inserting the marker must not apply the old AMLL global-origin
        // subtraction, which lifted the completed line at gap entrance.
        XCTAssertEqual(inGap.groups[0].y,beforeGap.groups[0].y,accuracy:0.001)
        let previousBottom = inGap.groups[0].y + inGap.groups[0].height
        let markerMargin = view.configuration.resolvedFontSize(for: view.bounds.width) * 0.4
        let markerHeight = view.configuration.resolvedFontSize(for: view.bounds.width)
        XCTAssertEqual(
            dots.y,
            previousBottom + markerMargin + markerHeight / 2,
            accuracy: 0.001
        )
        XCTAssertEqual(
            inGap.groups[1].y,
            dots.y + markerHeight / 2 + markerMargin,
            accuracy: 0.001
        )
        XCTAssertGreaterThan(dots.opacity,0)
        XCTAssertEqual(dots.walk.count,3)
        XCTAssertGreaterThanOrEqual(dots.walk[0],dots.walk[1])
        XCTAssertGreaterThanOrEqual(dots.walk[1],dots.walk[2])
    }

    @MainActor func testInterludeEntranceDoesNotRestartAfterBackwardPlaybackSample() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='8s' end='10s'>First</p><p begin='15s' end='17s'>Second</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.motion.isSpringEnabled = false
        view.configuration.motion.focusesInterludeSlot = false
        view.configuration.layout.focusAnchor = .center
        view.configuration.effects.isBlurEnabled = false
        try view.load(ttml: data, time: 0, playing: true, hostTime: 0)

        let progressed = view.render(at: 2.0)
        let progressedDots = try XCTUnwrap(progressed.interlude)

        // A stale presentation callback can rebase the lyric clock backwards
        // while the same authored gap is still active. The marker must keep
        // its AMLL-style monotonic progress instead of running scale-in again.
        view.synchronize(time: 0.5, playing: true, seek: false, hostTime: 2.1)
        let afterBacktrack = try XCTUnwrap(view.render(at: 2.2).interlude)
        XCTAssertGreaterThanOrEqual(afterBacktrack.opacity, progressedDots.opacity - 0.001)
        XCTAssertGreaterThanOrEqual(afterBacktrack.walk[0], progressedDots.walk[0] - 0.001)
        XCTAssertGreaterThanOrEqual(afterBacktrack.walk[1], progressedDots.walk[1] - 0.001)
        XCTAssertGreaterThanOrEqual(afterBacktrack.walk[2], progressedDots.walk[2] - 0.001)
    }

    @MainActor func testIntroInterludeUsesFixedMarkerGapAndPushesFirstRowDown() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='8s' end='10s'>First</p><p begin='15s' end='17s'>Second</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.motion.isSpringEnabled = false
        view.configuration.motion.focusesInterludeSlot = false
        view.configuration.layout.focusAnchor = .center
        view.configuration.effects.isBlurEnabled = false
        try view.load(ttml: data, time: 0, playing: true, hostTime: 0)

        let intro = view.render(at: 2)
        let dots = try XCTUnwrap(intro.interlude)
        let activeAnchor = view.bounds.height * view.configuration.resolvedFocusPosition
            - view.configuration.resolvedFocusOffset
        XCTAssertEqual(dots.anchor, -1)
        XCTAssertEqual(dots.y, activeAnchor, accuracy: 0.001)

        let markerHeight = view.configuration.resolvedFontSize(for: view.bounds.width)
        let markerMargin = markerHeight * 0.4
        XCTAssertEqual(
            intro.groups[0].y,
            dots.y + markerHeight / 2 + markerMargin,
            accuracy: 0.001
        )

        let playing = view.render(at: 8.1)
        XCTAssertNil(playing.interlude)
        let playingCenter = playing.groups[0].y + playing.groups[0].height / 2
        XCTAssertEqual(playingCenter, activeAnchor, accuracy: 0.001)
        XCTAssertLessThan(playing.groups[0].y, intro.groups[0].y)
    }

    @MainActor func testIntroInterludeMarkerUsesTheFocusedRowCenterForEveryAnchor() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='8s' end='10s'>First</p><p begin='15s' end='17s'>Second</p></div></body></tt>".utf8)
        for anchor in [LyricsFocusAnchor.top, .center, .bottom] {
            let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
            view.configuration.behavior.timing.isLeadInEnabled = false
            view.configuration.motion.isSpringEnabled = false
            view.configuration.motion.focusesInterludeSlot = false
            view.configuration.effects.isBlurEnabled = false
            view.configuration.layout.focusAnchor = anchor
            try view.load(ttml: data, time: 0, playing: true, hostTime: 0)

            let frame = view.render(at: 2)
            let dots = try XCTUnwrap(frame.interlude)
            let activeAnchor = view.bounds.height * view.configuration.resolvedFocusPosition
                - view.configuration.resolvedFocusOffset
            let first = frame.groups[0]
            let expectedMarker = switch anchor {
            case .top: activeAnchor + first.height / 2
            case .center: activeAnchor
            case .bottom: activeAnchor - first.height / 2
            }
            XCTAssertEqual(dots.y, expectedMarker, accuracy: 0.001)
            XCTAssertEqual(
                first.y,
                dots.y + view.configuration.resolvedFontSize(for: view.bounds.width) / 2
                    + view.configuration.resolvedFontSize(for: view.bounds.width) * 0.4,
                accuracy: 0.001
            )
        }
    }

    @MainActor func testIntroToFirstLyricStaggersWithoutAnIndexChange() throws {
        let rows = (0..<6).map { "<p begin='\(8 + $0 * 3)s' end='\(11 + $0 * 3)s'>Row \($0)</p>" }.joined()
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div>\(rows)</div></body></tt>".utf8)
        for slot in [true, false] {
            let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 393, height: 700))
            view.configuration.behavior.timing.isLeadInEnabled = false
            view.configuration.motion.focusesInterludeSlot = slot
            try view.load(ttml: data, time: 0, playing: true, hostTime: 0)
            _ = view.render(at: 0)
            let intro = view.render(at: 7.5)
            XCTAssertEqual(intro.interlude?.anchor, -1)
            var onsets: [Int: Int] = [:]
            for tick in 1...108 {
                let frame = view.render(at: 7.5 + Double(tick) / 120)
                XCTAssertEqual(frame.timeline.focus, intro.timeline.focus)
                for row in 0...3 where onsets[row] == nil && intro.groups[row].y - frame.groups[row].y > 0.1 {
                    onsets[row] = tick
                }
            }
            for row in 1...3 {
                let lead = try XCTUnwrap(onsets[row - 1])
                let follow = try XCTUnwrap(onsets[row])
                XCTAssertGreaterThanOrEqual(follow - lead, 4, "slot \(slot), onsets \(onsets)")
            }
        }
    }

    @MainActor func testFirstFocusChangeStaggersWhileEntryContinues() throws {
        let rows = (0..<10).map { "<p begin='\($0 * 4)s' end='\(($0 + 1) * 4)s'>Row \($0)</p>" }.joined()
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div>\(rows)</div></body></tt>".utf8)
        func makeView(time: Double) throws -> LyricsView {
            let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
            view.configuration.behavior.timing.isLeadInEnabled = false
            view.configuration.effects.isBlurEnabled = false
            try view.load(ttml: data, time: time, playing: true, hostTime: 0)
            return view
        }

        // Subtract a matching entrance with no line change. Even a follower
        // still flying in from below should keep its original trajectory.
        for (line, switchTick) in [(0, 3), (0, 60), (4, 60), (4, 180)] {
            let start = Double(line * 4)
            let reference = try makeView(time: start)
            let changing = try makeView(time: start + 4 - Double(switchTick) / 120)
            var onsets: [Int: Int] = [:]
            for tick in 0...(switchTick + 48) {
                let t = Double(tick) / 120
                let baseline = reference.render(at: t)
                let frame = changing.render(at: t)
                if tick == switchTick + 1 { XCTAssertEqual(frame.timeline.focus, line + 1) }
                for row in line...(line + 3) where onsets[row] == nil {
                    if baseline.groups[row].y - frame.groups[row].y > 0.1 {
                        onsets[row] = tick - switchTick
                    }
                }
            }
            XCTAssertEqual(onsets.count, 4)
            for row in line..<(line + 3) {
                let lead = try XCTUnwrap(onsets[row])
                let follow = try XCTUnwrap(onsets[row + 1])
                XCTAssertGreaterThanOrEqual(follow - lead, 4, "start \(line), tick \(switchTick), onsets \(onsets)")
            }
        }
    }

    @MainActor func testLoadEntryContinuesIndependentlyWhenIntroInterludeIsVisible() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='8s' end='10s'>First</p><p begin='15s' end='17s'>Second</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.effects.isBlurEnabled = false
        try view.load(ttml: data, time: 0, playing: true, hostTime: 0)

        let start = view.render(at: 0)
        let moving = view.render(at: 0.15)
        let later = view.render(at: 0.6)
        XCTAssertNotNil(start.interlude)
        XCTAssertNotNil(later.interlude)
        XCTAssertLessThan(moving.groups[0].y, start.groups[0].y)
        XCTAssertLessThan(later.groups[0].y, moving.groups[0].y)
        XCTAssertGreaterThan(later.interlude?.opacity ?? 0, start.interlude?.opacity ?? 0)
    }

    @MainActor func testLoadAndWakeEntryAnimationsUseSeparateStates() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='20s'>First</p><p begin='20s' end='40s'>Second</p><p begin='40s' end='60s'>Third</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.effects.isBlurEnabled = false
        try view.load(ttml: data, time: 0, playing: true, hostTime: 0)

        let loadStart = view.render(at: 0)
        let loadMoving = view.render(at: 0.15)
        XCTAssertLessThan(loadMoving.groups[0].y, loadStart.groups[0].y)
        XCTAssertGreaterThan(loadMoving.groups[0].scale, loadStart.groups[0].scale)

        let settled = view.render(at: 5)
        view.prepareWakeEntryAnimation()
        let gathered = view.render(at: 5.01)
        XCTAssertEqual(gathered.groups[0].y, settled.groups[0].y, accuracy: 0.001)
        XCTAssertGreaterThan(gathered.groups[1].y, settled.groups[1].y)
        XCTAssertGreaterThan(gathered.groups[2].y, settled.groups[2].y)

        let closing = view.render(at: 5.35)
        XCTAssertLessThan(closing.groups[1].y, gathered.groups[1].y)
        XCTAssertLessThan(closing.groups[2].y, gathered.groups[2].y)
    }

    @MainActor func testLoadEntryUsesUnderdampedPositionAndSurvivesInitialRebase() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='20s'>First</p><p begin='20s' end='40s'>Second</p></div></body></tt>".utf8)

        let animated = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        animated.configuration.behavior.timing.isLeadInEnabled = false
        animated.configuration.effects.isBlurEnabled = false
        try animated.load(ttml: data, time: 0, playing: true, hostTime: 0)

        _ = animated.render(at: 0)
        let entrySamples = stride(from: 0.15, through: 1.5, by: 0.05).map {
            animated.render(at: $0).groups[0].y
        }

        let reference = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        reference.configuration.behavior.timing.isLeadInEnabled = false
        reference.configuration.effects.isBlurEnabled = false
        try reference.load(ttml: data, time: 0, playing: true, hostTime: 0)
        let targetY = reference.render(at: 5).groups[0].y
        XCTAssertLessThan(entrySamples.min() ?? .infinity, targetY - 0.01)

        animated.synchronize(time: 0, playing: true, seek: true, motion: .immediate, hostTime: 0)
        let afterInitialRebase = animated.render(at: 0.15).groups[0].y
        XCTAssertGreaterThan(afterInitialRebase, targetY + 0.01)
    }

    @MainActor func testLoadEntrySurvivesPausedTrackHandoff() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='20s'>First</p><p begin='20s' end='40s'>Second</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.effects.isBlurEnabled = false
        // A real track switch can deliver the new document while transport is
        // briefly paused. The entrance must remain armed until playback state
        // settles instead of snapping to its final position.
        try view.load(ttml: data, time: 0, playing: false, hostTime: 0)
        let start = view.render(at: 0)
        let moving = view.render(at: 0.15)
        XCTAssertLessThan(moving.groups[0].y, start.groups[0].y)
        XCTAssertGreaterThan(moving.groups[0].scale, start.groups[0].scale)
    }

    @MainActor func testLoadEntrySurvivesDiscontinuousTransportReconciliation() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='20s'>First</p><p begin='20s' end='40s'>Second</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.effects.isBlurEnabled = false
        view.configuration.motion.customPositionSpring = .positionOverride(duration: 0.55, bounce: 0.75)
        try view.load(ttml: data, time: 0, playing: false, hostTime: 0)

        let start = view.render(at: 0)
        // A real track handoff can publish a new media position that is far
        // from the load-time clock before the first display frames arrive.
        // That transport rebase must not cancel the independent entry spring.
        view.synchronize(time: 5, playing: true, seek: true, hostTime: 0.05)
        let moving = view.render(at: 0.15)
        XCTAssertLessThan(moving.groups[0].y, start.groups[0].y)

        let reference = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        reference.configuration.behavior.timing.isLeadInEnabled = false
        reference.configuration.motion.isSpringEnabled = false
        reference.configuration.effects.isBlurEnabled = false
        try reference.load(ttml: data, time: 5, playing: false, hostTime: 5)
        let targetY = reference.render(at: 5).groups[0].y
        XCTAssertGreaterThan(moving.groups[0].y, targetY + 0.01)
    }

    func testLineTimedWindowDoesNotDoubleApplyInactiveOpacity() throws {
        // A line-timed LRC/TTML document keeps an opaque glyph channel in the
        // window surface. Applying the normal karaoke inactive alpha as well
        // would make the whole track appear abnormally pale.
        let word = LyricWord(sourceID:"line-0",text:"Blessing",range:.init(0,4))
        let line = LyricLine(sourceID:"line",range:.init(0,4),words:[word],isWordTimed:false)
        var config = LyricsConfiguration()
        config.appearance.compositing.isOpaqueSurface = false
        let prepared = PreparedGroup(source:.init(main:line),main:line,background:nil)
        let layout = TextLayoutEngine().group(prepared,width:760,config:config,dynamic:false,hasDuet:false).main
        let node = LineNode(layout,config:config,previous:nil,now:0)

        node.update(now:0,media:1,floatTime:1,active:false,alpha:0,background:false,config:config,seek:true)
        let glyph = try XCTUnwrap(node.words.first?.glyphs.first)
        let visual = try XCTUnwrap(glyph.visual)
        XCTAssertEqual(visual.baseAlpha,1,accuracy:0.0001)
        XCTAssertEqual(visual.activeAlpha,0,accuracy:0.0001)
    }

    func testDiscreteHighlightPinsEachWordToAUniformMask() throws {
        let words = [
            LyricWord(sourceID: "first", text: "First", range: .init(0, 1)),
            LyricWord(sourceID: "second", text: "Second", range: .init(1, 2))
        ]
        let line = LyricLine(sourceID: "line", range: .init(0, 2), words: words, isWordTimed: true)
        var config = LyricsConfiguration()
        var tintedPalette = LyricsPalette.dark
        tintedPalette.mainInactive = LyricsColor(0.42, 0.44, 0.49)
        config.appearance.palette = tintedPalette
        config.effects.highlightMode = .discrete
        config.appearance.compositing.isOpaqueSurface = true
        let prepared = PreparedGroup(source: .init(main: line), main: line, background: nil)
        let layout = TextLayoutEngine().group(prepared, width: 760, config: config, dynamic: true, hasDuet: false).main
        let node = LineNode(layout, config: config, previous: nil, now: 0)

        node.update(now: 0.35, media: 0.35, floatTime: 0.35, active: true, alpha: 1, background: false, config: config)

        // A discrete word is composed with one opacity value. Its sweep edge is
        // parked past the glyph instead of sweeping through it.
        for word in node.words {
            let glyph = try XCTUnwrap(word.glyphs.first)
            let visual = try XCTUnwrap(glyph.visual)
            XCTAssertGreaterThanOrEqual(visual.sweepBoundary, Double(visual.frame.width))
        }
    }

    func testDiscreteHighlightUsesPerWordOpacityOnWindowAndFullscreenSurfaces() throws {
        let words = [
            LyricWord(sourceID: "first", text: "First", range: .init(0, 1)),
            LyricWord(sourceID: "second", text: "Second", range: .init(1, 2))
        ]
        let line = LyricLine(sourceID: "line", range: .init(0, 2), words: words, isWordTimed: true)
        let prepared = PreparedGroup(source: .init(main: line), main: line, background: nil)

        for fullscreen in [false, true] {
            var config = LyricsConfiguration()
            config.effects.highlightMode = .discrete
            config.appearance.compositing.isOpaqueSurface = fullscreen
            let layout = TextLayoutEngine().group(
                prepared,
                width: 760,
                config: config,
                dynamic: true,
                hasDuet: false
            ).main
            let node = LineNode(layout, config: config, previous: nil, now: 0)

            // Establish the line highlight, then sample after its short line
            // transition has settled so the assertion isolates word timing.
            node.update(now: 0, media: 0, floatTime: 0, active: true, alpha: 1, background: false, config: config)
            node.update(now: 0.5, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: false, config: config)

            let visuals = try node.words.map { try XCTUnwrap($0.glyphs.first?.visual) }
            let opacities = visuals.map { $0.baseAlpha + $0.activeAlpha }
            XCTAssertGreaterThan(opacities[0], opacities[1] + 0.05)
            if fullscreen {
                // Opaque surfaces keep the unsung word solid in the inactive colour.
                XCTAssertEqual(visuals[1].baseAlpha, 1, accuracy: 0.0001)
                XCTAssertEqual(visuals[1].activeAlpha, 0, accuracy: 0.0001)
            } else {
                XCTAssertEqual(opacities[1], 0.28, accuracy: 0.0001)
            }
        }
    }

    func testDiscreteExitFadesFromTheLitAmountInsteadOfFlashingToFullyLit() throws {
        let words = [
            LyricWord(sourceID: "first", text: "First", range: .init(0, 1)),
            LyricWord(sourceID: "second", text: "Second", range: .init(1, 2))
        ]
        let line = LyricLine(sourceID: "line", range: .init(0, 2), words: words, isWordTimed: true)
        var config = LyricsConfiguration()
        var tintedPalette = LyricsPalette.dark
        tintedPalette.mainInactive = LyricsColor(0.42, 0.44, 0.49)
        config.appearance.palette = tintedPalette
        config.effects.highlightMode = .discrete
        config.appearance.compositing.isOpaqueSurface = true
        let layout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 760,
            config: config,
            dynamic: true,
            hasDuet: false
        ).main
        let node = LineNode(layout, config: config, previous: nil, now: 0)

        node.update(now: 0, media: 0, floatTime: 0, active: true, alpha: 1, background: false, config: config)
        node.update(now: 0.5, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: false, config: config)
        let glyph = try XCTUnwrap(node.words.first?.glyphs.first)
        let sweeping = try XCTUnwrap(glyph.visual).activeAlpha
        XCTAssertLessThan(sweeping, 0.9)

        // The first word is still mid-sweep when the row leaves. It keeps that
        // amount and fades from there rather than jumping to fully lit.
        node.update(now: 0.5, media: 0.5, floatTime: 0.5, active: false, alpha: 1, background: false, config: config)
        node.update(now: 0.51, media: 0.51, floatTime: 0.51, active: false, alpha: 1, background: false, config: config)
        let exiting = try XCTUnwrap(glyph.visual).activeAlpha
        XCTAssertEqual(exiting, sweeping, accuracy: 0.05)
    }

    func testDiscreteHighlightCoversEveryGlyphOfAWrappedRow() throws {
        let words = [
            LyricWord(sourceID: "first", text: "Alpha ", range: .init(0, 1)),
            LyricWord(sourceID: "second", text: "Beta ", range: .init(1, 2)),
            LyricWord(sourceID: "third", text: "Gamma ", range: .init(2, 3)),
            LyricWord(sourceID: "fourth", text: "Delta", range: .init(3, 4))
        ]
        let line = LyricLine(sourceID: "line", range: .init(0, 4), words: words, isWordTimed: true)
        var config = LyricsConfiguration()
        var tintedPalette = LyricsPalette.dark
        tintedPalette.mainInactive = LyricsColor(0.42, 0.44, 0.49)
        config.appearance.palette = tintedPalette
        config.effects.highlightMode = .discrete
        config.appearance.compositing.isOpaqueSurface = true
        let layout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 200,
            config: config,
            dynamic: true,
            hasDuet: false
        ).main
        let node = LineNode(layout, config: config, previous: nil, now: 0)

        node.update(now: 0, media: 0, floatTime: 0, active: true, alpha: 1, background: false, config: config)
        node.update(now: 0.5, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: false, config: config)

        // Words on a second row must not inherit a row-local cursor compared
        // against the line-wide logical x, which left them on the inactive side.
        XCTAssertGreaterThan(Set(node.words.map { $0.placement.rect.minY }).count, 1)
        for word in node.words {
            for glyph in word.glyphs {
                let visual = try XCTUnwrap(glyph.visual)
                XCTAssertGreaterThanOrEqual(visual.sweepBoundary, Double(visual.frame.width))
            }
        }
    }

    func testDiscreteHighlightAlsoAppliesToLineTimedRows() throws {
        let word = LyricWord(sourceID: "line", text: "Line timed", range: .init(0, 2))
        let line = LyricLine(sourceID: "line", range: .init(0, 2), words: [word], isWordTimed: false)
        var config = LyricsConfiguration()
        var tintedPalette = LyricsPalette.dark
        tintedPalette.mainInactive = LyricsColor(0.42, 0.44, 0.49)
        config.appearance.palette = tintedPalette
        config.effects.highlightMode = .discrete
        config.appearance.compositing.isOpaqueSurface = true
        let layout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 760,
            config: config,
            dynamic: false,
            hasDuet: false
        ).main
        let node = LineNode(layout, config: config, previous: nil, now: 0)

        node.update(now: 0, media: 0, floatTime: 0, active: true, alpha: 1, background: false, config: config)
        node.update(now: 0.5, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: false, config: config)
        let visual = try XCTUnwrap(node.words.first?.glyphs.first?.visual)
        XCTAssertGreaterThanOrEqual(visual.sweepBoundary, Double(visual.frame.width))
        XCTAssertGreaterThan(visual.baseAlpha + visual.activeAlpha, 0.28)
    }

    func testLineTimedRowsStayAnchoredWithoutWordFloatOrPseudoSweep() throws {
        let word = LyricWord(sourceID: "line", text: "Line timed", range: .init(0, 2))
        let line = LyricLine(sourceID: "line", range: .init(0, 2), words: [word], isWordTimed: false)
        let config = LyricsConfiguration()
        let layout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 760,
            config: config,
            dynamic: false,
            hasDuet: false
        ).main
        let node = LineNode(layout, config: config, previous: nil, now: 0)

        node.update(now: 0, media: 0, floatTime: 0, active: true, alpha: 1, background: false, config: config, seek: true)
        let start = try XCTUnwrap(node.words.first?.glyphs.first?.visual).frame.origin.y
        node.update(now: 0.5, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: false, config: config)
        let moving = try XCTUnwrap(node.words.first?.glyphs.first?.visual).frame.origin.y
        XCTAssertEqual(moving, start, accuracy: 0.0001)
        XCTAssertGreaterThanOrEqual(node.renderedCursor, 1e8)

        node.update(now: 4.5, media: 4.5, floatTime: 4.5, active: true, alpha: 1, background: false, config: config)
        let settled = try XCTUnwrap(node.words.first?.glyphs.first?.visual).frame.origin.y
        XCTAssertEqual(settled, start, accuracy: 0.0001)
    }

    func testDiscreteHighlightKeepsEmphasisFloatAndGlow() throws {
        let word = LyricWord(sourceID: "word", text: "Soooo", range: .init(0, 4))
        let line = LyricLine(sourceID: "line", range: .init(0, 4), words: [word], isWordTimed: true)
        let prepared = PreparedGroup(source: .init(main: line), main: line, background: nil)

        func sample(_ mode: LyricsHighlightMode, advance: Double = 0) throws -> (CGPoint, Double, Double, Double) {
            var config = LyricsConfiguration()
            config.behavior.timing.highlightAdvance = advance
            config.effects.highlightMode = mode
            let layout = TextLayoutEngine().group(
                prepared,
                width: 760,
                config: config,
                dynamic: true,
                hasDuet: false
            ).main
            let node = LineNode(
                layout,
                config: config,
                previous: nil,
                now: 0
            )
            node.update(
                now: 0,
                media: 1,
                floatTime: 1,
                active: true,
                alpha: 1,
                background: false,
                config: config
            )
            node.update(
                now: 1,
                media: 2,
                floatTime: 2,
                active: true,
                alpha: 1,
                background: false,
                config: config
            )
            let visual = try XCTUnwrap(node.words.first?.glyphs.first?.visual)
            return (visual.frame.origin, visual.glowOpacity, node.renderedCursor, visual.activeAlpha)
        }

        let smooth = try sample(.smooth)
        let early = try sample(.smooth, advance: 0.2)
        XCTAssertEqual(smooth.0, early.0)
        XCTAssertEqual(smooth.1, early.1)
        XCTAssertGreaterThan(early.2, smooth.2)
        let unaffected = try sample(.discrete, advance: 0.2)
        let discrete = try sample(.discrete)
        XCTAssertEqual(unaffected.2, discrete.2)
        XCTAssertEqual(unaffected.3, discrete.3)
        XCTAssertEqual(discrete.0.y, smooth.0.y, accuracy: 0.001)
        XCTAssertEqual(discrete.1, smooth.1, accuracy: 0.001)
        XCTAssertGreaterThan(discrete.1, 0)
    }

    @MainActor func testFullscreenLineTimedRowsStayOpaqueAndCanBlur() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='2s' end='4s'>First</p><p begin='6s' end='8s'>Second</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.appearance.compositing.isOpaqueSurface = true
        try view.load(ttml:data,playing:true,hostTime:0)

        _ = view.render(at:0)
        let frame = view.render(at:0.3)
        XCTAssertTrue(view.configuration.usesOpaqueCompositing)
        XCTAssertTrue(frame.groups.allSatisfy { $0.opacity >= 0.999 })
        XCTAssertGreaterThan(frame.groups[0].blur,0)
        XCTAssertGreaterThan(frame.groups[1].blur,0)
    }

    @MainActor func testScrubPreviewScrollsTheWholeStackWithoutBlur() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml:fixture,hostTime:0)
        view.synchronize(time:9.1,playing:false,seek:true,motion:.preview,hostTime:1)
        let start = view.render(at:1)
        let moving = view.render(at:1.02)
        XCTAssertLessThan(moving.groups[0].y,start.groups[0].y)
        XCTAssertNotEqual(moving.groups[3].y,start.groups[3].y,accuracy:0.001)
        XCTAssertTrue(moving.groups.allSatisfy { $0.blur < 0.001 })
        view.synchronize(time:3.1,playing:false,seek:true,motion:.preview,hostTime:1.03)
        let scrub = view.render(at:1.03), later = view.render(at:1.08)
        for i in scrub.groups.indices {
            XCTAssertNotEqual(scrub.groups[i].y,later.groups[i].y,accuracy:0.001)
            XCTAssertLessThan(scrub.groups[i].blur,0.001)
        }
    }

    func testWhitespaceAndBackwardsWordDoNotScrambleSweep() {
        let specs: [(String,Double,Double)] = [("I",1.703,1.831),(" ",0,3),("got",0.831,2.282),(" ",0,3),("three",2.282,2.573)]
        let placements = specs.enumerated().map { i,s in WordPlacement(atom:TextAtom(word:LyricWord(sourceID:"\(i)",text:s.0,range:.init(s.1,s.2))),rect:.zero,pieces:[],width:s.0 == " " ? 10 : 100,fontSize:40,fadeHeight:48) }
        let path = MaskPath(placements,fadeWidth:20)
        var previous = -Double.infinity
        for i in 1700...2600 { let p = path.position(at:Double(i)/1000); XCTAssertGreaterThanOrEqual(p,previous); previous = p }
        XCTAssertGreaterThan(path.position(at:2.1),path.position(at:1.9))
        XCTAssertEqual(path.position(at:2.6),330,accuracy:0.001)
    }

    func testAnticipationMovesForwardThroughGapWithoutLag() {
        let words = [LyricWord(sourceID:"a",text:"A",range:.init(1,2)),LyricWord(sourceID:"b",text:"B",range:.init(4,5))]
        let path = MaskPath(words.map { WordPlacement(atom:TextAtom(word:$0),rect:.zero,pieces:[],width:100,fontSize:40,fadeHeight:48) },fadeWidth:20)
        XCTAssertGreaterThan(path.anticipatedPosition(at:3.5,amount:0.12),path.anticipatedPosition(at:2.5,amount:0.12))
        for i in 100...500 { let t = Double(i)/100; XCTAssertGreaterThanOrEqual(path.anticipatedPosition(at:t,amount:0.12),path.position(at:t)) }
    }

    func testExitResetsEmphasisAndIndependentBlendChannels() throws {
        let word = LyricWord(sourceID:"a",text:"Glow",range:.init(0,4))
        let line = LyricLine(sourceID:"line",range:.init(0,4),words:[word],isWordTimed:true)
        var config = LyricsConfiguration()
        config.appearance.compositing.channelBlend = .init(inactive:.normal,current:.normal,highlight:.plusLighter)
        let layout = TextLayoutEngine().group(PreparedGroup(source:.init(main:line),main:line,background:nil),width:760,config:config,dynamic:true,hasDuet:false).main
        let node = LineNode(layout,config:config,previous:nil,now:0)
        node.update(now:0,media:1,floatTime:1,active:true,alpha:1,background:false,config:config)
        node.update(now:1,media:2,floatTime:2,active:true,alpha:1,background:false,config:config)
        let glyph = node.words[0].glyphs[0]
        let lit = try XCTUnwrap(glyph.visual)
        XCTAssertGreaterThan(lit.glowOpacity,0)
        XCTAssertEqual(lit.mode,.sweep)
        node.update(now:1.1,media:2,floatTime:2,active:false,alpha:0,background:false,config:config)
        node.update(now:2,media:2,floatTime:2,active:false,alpha:0,background:false,config:config)
        let exited = try XCTUnwrap(glyph.visual)
        XCTAssertEqual(exited.glowOpacity,0)
    }

    @MainActor func testExitCatchUpUsesWordEndBeyondTruncatedLine() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        try view.load(ttml:fixture,playing:true,hostTime:0)
        view.render(at:2.3)
        let exit = view.render(at:2.41)
        XCTAssertFalse(exit.groups[0].active)
        let half = view.render(at:2.55), complete = view.render(at:2.71)
        XCTAssertGreaterThan(half.groups[0].maskPosition,exit.groups[0].maskPosition)
        XCTAssertGreaterThan(complete.groups[0].maskPosition,half.groups[0].maskPosition)
    }

    func testExitFadeDelayRunsIndependentlyOfWordCatchUp() throws {
        let word = LyricWord(sourceID: "w", text: "Catch up", range: .init(0, 4))
        let line = LyricLine(sourceID: "l", range: .init(0, 4), words: [word], isWordTimed: true)
        var config = LyricsConfiguration()
        config.motion.exitFade = 0.28
        let layout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 760,
            config: config,
            dynamic: true,
            hasDuet: false
        ).main
        for delay in [0.0, 0.18] {
            config.motion.exitFadeDelay = delay
            let node = LineNode(layout, config: config, previous: nil, now: 0)
            let glyph = try XCTUnwrap(node.words.first?.glyphs.first)
            func update(_ now: Double, active: Bool, catchingUp: Bool, seek: Bool = false) throws -> Double {
                node.update(
                    now: now, media: 1 + now, floatTime: 1, active: active, alpha: 1,
                    background: false, config: config, seek: seek, highlightHold: catchingUp
                )
                return try XCTUnwrap(glyph.visual).activeAlpha
            }
            let playing = try update(0, active: true, catchingUp: false, seek: true)
            XCTAssertEqual(try update(0.99, active: true, catchingUp: false), playing, accuracy: 0.001)
            let exit = try update(1, active: false, catchingUp: true)
            let duringDelay = try update(1.09, active: false, catchingUp: true)
            XCTAssertEqual(exit, playing, accuracy: 0.001)
            if delay == 0 {
                XCTAssertLessThan(duringDelay, exit)
            } else {
                XCTAssertEqual(duringDelay, exit, accuracy: 0.001)
            }
            let beforeRelease = try update(1.23, active: false, catchingUp: true)
            let afterRelease = try update(1.23, active: false, catchingUp: false)
            XCTAssertLessThan(beforeRelease, exit)
            XCTAssertEqual(afterRelease, beforeRelease, accuracy: 0.001)
            XCTAssertEqual(try update(1.5, active: false, catchingUp: false), 0, accuracy: 0.001)
        }
    }

    @MainActor func testExitBlurUsesTheConfiguredDelayEvenDuringWordCatchUp() throws {
        for delay in [0.0, 0.18] {
            let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
            view.configuration.motion.exitBlurDelay = delay
            try view.load(ttml: fixture, playing: true, hostTime: 0)

            let playing = view.render(at: 2.3)
            XCTAssertTrue(playing.groups[0].active)
            XCTAssertEqual(playing.groups[0].blur, 0, accuracy: 0.001)
            let exit = view.render(at: 2.41)
            let catchingUp = view.render(at: 2.55)
            XCTAssertEqual(exit.groups[0].blur, 0, accuracy: 0.001)
            XCTAssertLessThan(catchingUp.groups[0].y, exit.groups[0].y)
            XCTAssertGreaterThan(catchingUp.groups[0].maskPosition, exit.groups[0].maskPosition)
            if delay == 0 {
                XCTAssertGreaterThan(catchingUp.groups[0].blur, 0.001)
            } else {
                XCTAssertEqual(catchingUp.groups[0].blur, 0, accuracy: 0.001)
            }
            XCTAssertGreaterThan(view.render(at: 2.66).groups[0].blur, 0.001)
        }
    }

    @MainActor func testBackingTailUsesRestAndYieldsAtPreparedCue() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml' xmlns:ttm='http://www.w3.org/ns/ttml#metadata'><body><div>
          <p begin='0s' end='3s'><span begin='0s' end='3s'>Main</span><span ttm:role='x-bg' begin='2s' end='6s'>Echo</span></p>
          <p begin='3.5s' end='5s'>Next</p><p begin='5s' end='7s'>Third</p>
        </div></body></tt>
        """.utf8)
        for leadIn in [false, true] {
            let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 420, height: 720))
            view.configuration.behavior.timing.isLeadInEnabled = leadIn
            try view.load(ttml: data, playing: true, hostTime: 0)
            let before = view.render(at: 2.8)
            XCTAssertEqual(before.timeline.focus, 0)
            let end = leadIn ? 2.9 : 3.5
            if !leadIn {
                let rest = view.render(at: 3.3)
                XCTAssertTrue(rest.groups[0].active)
                XCTAssertEqual(rest.groups[0].height, before.groups[0].height, accuracy: 0.001)
                XCTAssertEqual(rest.groups[1].y, before.groups[1].y, accuracy: 0.001)
            }
            let exit = view.render(at: end + 0.001)
            XCTAssertEqual(exit.groups[0].height, before.groups[0].height, accuracy: 0.001)
            XCTAssertEqual(exit.timeline.focus, 1)
            XCTAssertEqual(exit.timeline.highlighted, [1])
            let fading = view.render(at: end + 0.09)
            XCTAssertLessThan(fading.groups[0].height, before.groups[0].height)
            XCTAssertLessThan(fading.groups[0].backgroundSlide, -1)
            XCTAssertLessThan(fading.groups[0].backgroundScale, fading.groups[0].scale)
            let next = view.render(at: end + 0.18)
            XCTAssertLessThan(next.groups[0].height, fading.groups[0].height)
            XCTAssertLessThan(next.groups[0].backgroundScale, fading.groups[0].backgroundScale)
            let closed = view.render(at: end + 0.32)
            XCTAssertLessThan(closed.groups[0].height, next.groups[0].height)
            XCTAssertLessThan(closed.groups[0].backgroundSlide, next.groups[0].backgroundSlide)
            XCTAssertEqual(view.render(at: 5.1).timeline.focus, 2)
            view.configuration.behavior.timing.backgroundYieldsToNextLine = false
            view.synchronize(time: 3.6, playing: true, seek: true, hostTime: 6)
            let overlapping = view.render(at: 6)
            XCTAssertEqual(overlapping.timeline.focus, 0)
            XCTAssertEqual(overlapping.timeline.playing, [0, 1])
        }
    }

    @MainActor func testRowScaleAndPositionUseSameSpringAndLaunch() throws {
        for duration in [0.32, 0.65] {
            let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 393, height: 700))
            view.configuration.behavior.timing.isLeadInEnabled = false
            view.configuration.motion.springDuration = duration
            view.configuration.effects.inactiveRowScale = 0.9
            try view.load(ttml: fixture, playing: true, hostTime: 0)
            _ = view.render(at: 2.8)
            let initial = view.render(at: 3).groups
            let waiting = view.render(at: 3.02).groups
            XCTAssertEqual(waiting[1].y, initial[1].y, accuracy: 0.001)
            XCTAssertEqual(waiting[1].scale, initial[1].scale, accuracy: 0.0001)
            XCTAssertEqual(waiting[1].blur, initial[1].blur, accuracy: 0.001)
            let distance = initial[1].y - initial[0].y
            for tick in 3...72 {
                let frame = view.render(at: 3 + Double(tick) / 120)
                for row in 0...1 {
                    let travel = (initial[row].y - frame.groups[row].y) / distance
                    let scale = (frame.groups[row].scale - initial[row].scale) / (row == 0 ? -0.1 : 0.1)
                    XCTAssertEqual(scale, travel, accuracy: 0.001)
                }
            }
        }
    }

    @MainActor func testBackingTracksSlowRowAndFadesBeforeCollapse() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml' xmlns:ttm='http://www.w3.org/ns/ttml#metadata'><body><div>
          <p begin='0s' end='2s'>First</p>
          <p begin='3s' end='6s'><span begin='3s' end='6s'>Main</span><span ttm:role='x-bg' begin='3s' end='6s'>Echo</span></p>
          <p begin='6s' end='9s'>Next</p>
        </div></body></tt>
        """.utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 393, height: 700))
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml: data, playing: true, hostTime: 0)
        _ = view.render(at: 2.8)
        let start = view.render(at: 3).groups[1]
        let mid = view.render(at: 3.4).groups[1]
        let end = view.render(at: 4.5).groups[1]
        XCTAssertEqual(start.backgroundScale, 0.92, accuracy: 0.001)
        XCTAssertLessThan(mid.backgroundScale, end.backgroundScale)
        XCTAssertLessThan(mid.backgroundSlide, -1)
        XCTAssertEqual(mid.backgroundSlide / start.backgroundSlide, (end.y - mid.y) / (end.y - start.y), accuracy: 0.001)
        XCTAssertEqual((mid.backgroundScale - start.backgroundScale) / (end.backgroundScale - start.backgroundScale),
                       (mid.y - start.y) / (end.y - start.y), accuracy: 0.001)

        let config = view.configuration
        let line = TimingPolicy.prepare(try TTMLDecoder().decode(data), config)[1]
        let layout = TextLayoutEngine().group(line, width: 393, config: config, dynamic: true, hasDuet: false)
        let node = GroupNode(index: 1, layout: layout, initialY: 0, config: config, now: 0)
        node.updateBacking(expanded: true, at: 0, duration: 0.35, animated: false)
        node.updateBacking(expanded: false, at: 1, duration: 0.35, animated: true)
        node.updateBacking(expanded: false, at: 1.1, duration: 0.35, animated: true)
        XCTAssertGreaterThan(node.reveal.value(1.1), 0.7)
        XCTAssertLessThan(node.backgroundOpacity, 0.35)
        let alpha = node.backgroundOpacity
        node.updateBacking(expanded: true, at: 1.1, duration: 0.35, animated: true)
        XCTAssertEqual(node.backgroundOpacity, alpha, accuracy: 0.0001)
    }

    @MainActor func testBackgroundRevealIsContinuousAndDoesNotOvershoot() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml' xmlns:ttm='http://www.w3.org/ns/ttml#metadata'><body><div><p begin='1s' end='4s'><span begin='1s' end='4s'>Main</span><span ttm:role='x-bg' begin='1s' end='4s'>Background</span></p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml:data,playing:true,hostTime:0)
        let collapsed = view.render(at:0.9).groups[0].height
        let initial = view.render(at:1).groups[0].height
        XCTAssertEqual(initial,collapsed,accuracy:0.001)
        var previous = initial
        for i in 121...180 {
            let frame = view.render(at:Double(i)/120).groups[0]
            XCTAssertGreaterThanOrEqual(frame.height,previous)
            XCTAssertLessThanOrEqual(frame.backgroundScale, frame.scale)
            XCTAssertLessThanOrEqual(frame.backgroundSlide, 0)
            previous = frame.height
        }
        XCTAssertGreaterThan(previous,collapsed)
        view.render(at:3.99); view.render(at:4)
        for i in 481...540 {
            let height = view.render(at:Double(i)/120).groups[0].height
            XCTAssertLessThanOrEqual(height,previous); previous = height
        }
        XCTAssertEqual(previous,collapsed,accuracy:0.001)
    }
    @MainActor func testTopAlignedBackgroundActivationKeepsStaggerAndAvoidsNextRowBounceBack() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml' xmlns:ttm='http://www.w3.org/ns/ttml#metadata'>
          <body><div>
            <p begin='0s' end='1s'><span begin='0s' end='1s'>First line</span></p>
            <p begin='1s' end='4s'><span begin='1s' end='4s'>Second line</span><span ttm:role='x-bg' begin='1s' end='4s'>Background echo</span></p>
            <p begin='4s' end='6s'><span begin='4s' end='6s'>Third line</span></p>
          </div></body>
        </tt>
        """.utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.layout.focusAnchor = .top
        view.configuration.layout.focusPosition = 0.18
        view.configuration.motion.isSpringEnabled = true
        // Use a critically damped spring so any downward reversal of row 2
        // proves a moving layout target rather than elastic spring bounce.
        view.configuration.motion.customPositionSpring = .nonBouncyPosition()
        // Isolate background expansion from the independent residual velocity
        // of each entering row. Entry overlap is covered against a paired trace.
        try view.load(ttml: data, playing: false, hostTime: -4)
        _ = view.render(at: -1)
        view.synchronize(time: 0, playing: true, hostTime: 0)
        _ = view.render(at: 0)
        let beforeSwitch = view.render(at: 0.99)
        let initialRow1Y = beforeSwitch.groups[1].y
        let initialRow2Y = beforeSwitch.groups[2].y

        // Focus transitions from row 0 -> row 1 at t = 1.0s.
        _ = view.render(at: 1.0)
        // Two 120Hz frames later, row 1 is still in its stagger delay; row 2
        // must keep its stagger delay too instead of launching early ahead of row 1.
        let earlyFrame = view.render(at: 1.0 + 2.0 / 120.0)
        let row1EarlyDelta = abs(earlyFrame.groups[1].y - initialRow1Y)
        let row2EarlyDelta = abs(earlyFrame.groups[2].y - initialRow2Y)
        XCTAssertLessThanOrEqual(row2EarlyDelta, row1EarlyDelta + 0.01)

        // Advance through the full background reveal and spring settle.
        // Row 2 must move monotonically upward toward its final expanded slot
        // without overshooting into row 1's background lyric and bouncing back down.
        var previousRow2Y = initialRow2Y
        var minRow2Y = initialRow2Y
        for tick in 123...300 {
            let frame = view.render(at: Double(tick) / 120.0)
            let row2Y = frame.groups[2].y
            XCTAssertLessThanOrEqual(row2Y, previousRow2Y + 0.05)
            previousRow2Y = row2Y
            minRow2Y = min(minRow2Y, row2Y)
        }
        let settled = view.render(at: 3.5)
        XCTAssertGreaterThanOrEqual(minRow2Y, settled.groups[2].y - 0.1)
    }
    func testExitAccelerationStartsAtPlaybackRateAndFinishesOnDeadline() {
        let start = 2.0, end = 3.0, duration = 0.28
        let first = exitCatchUpTime(start:start,end:end,elapsed:0.00001,duration:duration)
        XCTAssertEqual((first-start)/0.00001,1,accuracy:0.001)
        let a = exitCatchUpTime(start:start,end:end,elapsed:0.05,duration:duration)
        let b = exitCatchUpTime(start:start,end:end,elapsed:0.1,duration:duration)
        XCTAssertGreaterThan(b-a,a-start)
        XCTAssertEqual(exitCatchUpTime(start:start,end:end,elapsed:duration,duration:duration),end)
    }

    func testInternalAdditiveInkDoesNotNeedBackdropAndKeepsColor() {
        let base = LyricsColor(0.2,0.4,0.3), high = LyricsColor(0.4,0.2,0.3)
        let normal = compositeInk(base:base,highlight:high,baseAlpha:1,highlightAlpha:0.5,mode:.normal)
        let plus = compositeInk(base:base,highlight:high,baseAlpha:1,highlightAlpha:0.5,mode:.plusLighter)
        XCTAssertEqual(plus.red,0.4,accuracy:0.0001)
        XCTAssertEqual(plus.green,0.5,accuracy:0.0001)
        XCTAssertGreaterThan(plus.red,normal.red)
        XCTAssertEqual(compositeInk(base:base,highlight:high,baseAlpha:1,highlightAlpha:0,mode:.plusLighter),base)
    }

    @MainActor func testForwardTapDuringEntryStaggersFollowers() throws {
        func makeView() throws -> LyricsView {
            let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
            view.configuration.behavior.timing.isLeadInEnabled = false
            view.configuration.motion.clickStagger = 0.06
            try view.load(ttml: fixture, playing: true, hostTime: 0)
            return view
        }
        let reference = try makeView()
        let tapped = try makeView()
        for tick in 1...60 {
            _ = reference.render(at: Double(tick) / 120)
            _ = tapped.render(at: Double(tick) / 120)
        }
        tapped.synchronize(time: 3, playing: true, seek: true, motion: .cascade, hostTime: 0.51)
        _ = tapped.render(at: 0.51)
        for (row, time) in [(1, 0.56), (2, 0.62)] {
            let original = reference.render(at: time).groups
            let moving = tapped.render(at: time).groups
            XCTAssertLessThan(moving[row].y, original[row].y - 0.1)
            XCTAssertEqual(moving[row + 1].y, original[row + 1].y, accuracy: 0.001)
        }
    }

    @MainActor func testRepeatedTapsDuringEntryDoNotWaitForAllSpringsToSettle() throws {
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.motion.clickStagger = 0.06
        try view.load(ttml: fixture, time: 9.2, playing: true, hostTime: 0)
        for tick in 1...60 { _ = view.render(at: Double(tick) / 120) }
        for (tap, row) in [2, 1, 0].enumerated() {
            let now = 0.51 + Double(tap) * 0.1
            let time = try XCTUnwrap(view.seekTime(forGroup: row))
            view.synchronize(time: time, playing: true, seek: true, motion: .cascade, hostTime: now)
            let start = view.render(at: now).groups
            let early = view.render(at: now + 0.03).groups
            XCTAssertGreaterThan(early[row].y, start[row].y)
            XCTAssertEqual(early[row + 1].y, start[row + 1].y, accuracy: 0.001)
            let later = view.render(at: now + 0.09).groups
            XCTAssertGreaterThan(later[row + 1].y, start[row + 1].y)
        }
    }

    @MainActor func testReverseSeekStartsAtDestinationAndFreezesFollowersOnRetap() throws {
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.motion.clickStagger = 0.06
        try view.load(ttml: fixture, time: 9.2, hostTime: 0)
        view.render(at: 2)
        view.synchronize(time: 3, playing: false, seek: true, motion: .cascade, hostTime: 3)
        let start = view.render(at: 3).groups
        let first = view.render(at: 3.03).groups
        XCTAssertGreaterThan(first[1].y, start[1].y)
        XCTAssertEqual(first[2].y, start[2].y, accuracy: 0.001)
        XCTAssertEqual(first[3].y, start[3].y, accuracy: 0.001)
        let second = view.render(at: 3.09).groups
        XCTAssertGreaterThan(second[2].y, start[2].y)
        XCTAssertEqual(second[3].y, start[3].y, accuracy: 0.001)
        XCTAssertGreaterThan(view.render(at: 3.15).groups[3].y, start[3].y)

        view.synchronize(time: 0, playing: false, seek: true, motion: .cascade, hostTime: 3.16)
        let next = view.render(at: 3.16).groups
        let moving = view.render(at: 3.19).groups
        XCTAssertGreaterThan(moving[0].y, next[0].y)
        for i in 1...3 { XCTAssertEqual(moving[i].y, next[i].y, accuracy: 0.001) }
    }

    @MainActor func testHighlightAdvanceChangesOnlySweepDuringPausedSeek() throws {
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        try view.load(ttml: fixture, time: 0.8, hostTime: 0)
        let config = view.configuration
        for advance in [0.15, -0.15] {
            let base = view.render(at: 2)
            view.configuration.behavior.timing.highlightAdvance = advance
            XCTAssertEqual(view.configuration.diff(from: config), [.visual])
            let adjusted = view.render(at: 2)
            XCTAssertEqual(adjusted.timeline.time, base.timeline.time)
            XCTAssertEqual(adjusted.timeline.focus, base.timeline.focus)
            XCTAssertEqual(adjusted.groups.map(\.y), base.groups.map(\.y))
            XCTAssertEqual(view.seekTime(forGroup: 1), 3)
            let delta = adjusted.groups[0].maskPosition - base.groups[0].maskPosition
            XCTAssertGreaterThan(delta * advance, 0)
            view.configuration = config
            view.synchronize(time: 0.8 + advance, playing: false, seek: true, hostTime: 2)
            XCTAssertEqual(view.render(at: 2).groups[0].maskPosition, adjusted.groups[0].maskPosition, accuracy: 0.001)
            view.synchronize(time: 0.8, playing: false, seek: true, hostTime: 2)
            view.render(at: 2)
        }
    }

    @MainActor func testDelayedSweepCatchesUpWithoutDelayingLineExit() throws {
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.configuration.behavior.timing.highlightAdvance = -0.3
        try view.load(ttml: fixture, playing: true, hostTime: 0)
        view.render(at: 2.3)
        let exit = view.render(at: 2.41)
        XCTAssertFalse(exit.groups[0].active)
        XCTAssertTrue(exit.groups[1].active)
        let middle = view.render(at: 2.55)
        let end = view.render(at: 2.71)
        XCTAssertGreaterThan(middle.groups[0].maskPosition, exit.groups[0].maskPosition)
        XCTAssertGreaterThan(end.groups[0].maskPosition, middle.groups[0].maskPosition)
        XCTAssertEqual(end.groups[0].maskPosition, view.render(at: 3.4).groups[0].maskPosition, accuracy: 0.001)
    }

    func testSweepBaselineIsRelativeToNeutralPublicSetting() throws {
        var config = LyricsConfiguration()
        XCTAssertEqual(config.behavior.timing.highlightAdvance, 0)
        XCTAssertEqual(config.effectiveSweepAdvance, -0.1, accuracy: 1e-9)
        let data = try JSONEncoder().encode(config.behavior.timing)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(fields["highlightAdvance"] as? Double, 0)
        config.behavior.timing.highlightAdvance = 0.1
        XCTAssertEqual(config.effectiveSweepAdvance, 0, accuracy: 1e-9)
        config.behavior.timing.highlightAdvance = -0.1
        XCTAssertEqual(config.effectiveSweepAdvance, -0.2, accuracy: 1e-9)
    }

    func testLegacyTimingPresetAndHighlightAdvanceLimits() throws {
        var config = LyricsConfiguration()
        config.behavior.timing.highlightAdvance = 0.13
        let data = try JSONEncoder().encode(config.behavior.timing)
        typealias Timing = LyricsConfiguration.TimingBehavior
        XCTAssertEqual(try JSONDecoder().decode(Timing.self, from: data), config.behavior.timing)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old.removeValue(forKey: "highlightAdvance")
        let legacy = try JSONSerialization.data(withJSONObject: old)
        XCTAssertEqual(try JSONDecoder().decode(Timing.self, from: legacy), Timing())
        config.behavior.timing.highlightAdvance = .nan
        XCTAssertEqual(config.resolvedHighlightAdvance, 0)
        config.behavior.timing.highlightAdvance = 50
        XCTAssertEqual(config.resolvedHighlightAdvance, 2)
    }

    @MainActor func testOffscreenAutoReturnLeadsWithVisibleEdgeAndNeverCrosses() throws {
        let rows = (0..<90).map { "<p begin='\($0 * 4)s' end='\(($0 + 1) * 4)s'>Row \($0)</p>" }.joined()
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div>\(rows)</div></body></tt>".utf8)
        for direction in [-1.0, 1.0] {
            let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 600))
            view.configuration.behavior.timing.isLeadInEnabled = false
            view.configuration.motion.clickStagger = 0.04
            try view.load(ttml: data, time: 161, playing: false, hostTime: 0)
            for tick in 1..<120 { view.render(at: Double(tick) / 60) }
            let initial = view.render(at: 2).groups
            view.scroll(by: direction * 100_000, hostTime: 2)
            view.render(at: 2)
            view.updatePointerLocation(CGPoint(x: -1, y: -1), hostTime: 2)
            for tick in 121..<180 { view.render(at: Double(tick) / 60) }
            let before = view.render(at: 5.99)
            XCTAssertFalse(before.following)
            let start = view.render(at: 6)
            XCTAssertTrue(start.following)
            let visible = start.groups.indices.filter {
                start.groups[$0].y < 600 && start.groups[$0].y + start.groups[$0].height > 0
            }
            XCTAssertFalse(visible.contains(40))
            let lead = try XCTUnwrap(direction > 0 ? visible.last : visible.first)
            let next = lead - Int(direction)
            let early = view.render(at: 6.015).groups
            XCTAssertGreaterThan(direction * (early[lead].y - start.groups[lead].y), 0.1)
            XCTAssertEqual(early[next].y, start.groups[next].y, accuracy: 0.01)
            for frame in 2...180 {
                let groups = view.render(at: 6 + Double(frame) / 120).groups
                for (a, b) in zip(groups, groups.dropFirst()) {
                    guard b.y >= a.y + a.height - 0.5 else {
                        XCTFail("Rows \(a.index), \(b.index) overlap at frame \(frame), direction \(direction)")
                        return
                    }
                }
            }
            XCTAssertEqual(view.render(at: 8).groups[40].y, initial[40].y, accuracy: 0.5)
        }
    }

    @MainActor func testManualScrollReturnsAtNextLineWithOrderedCascade() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml:fixture,playing:true,hostTime:0)
        view.render(at:2)
        view.scroll(by:140,hostTime:2); view.render(at:2)
        let before = view.render(at:2.999)
        XCTAssertFalse(before.following)
        let stillBrowsing = view.render(at:3)
        XCTAssertFalse(stillBrowsing.following)
        for i in stillBrowsing.groups.indices { XCTAssertEqual(stillBrowsing.groups[i].y,before.groups[i].y,accuracy:0.02) }
        view.updatePointerLocation(CGPoint(x: -1, y: -1), hostTime: 3)
        XCTAssertFalse(view.render(at:6.99).following)
        let start = view.render(at:7)
        XCTAssertTrue(start.following)
        for i in start.groups.indices { XCTAssertEqual(start.groups[i].y,before.groups[i].y,accuracy:0.02) }
        let moving = view.render(at:7.03)
        XCTAssertNotEqual(moving.groups[0].y,start.groups[0].y)
        XCTAssertEqual(moving.groups[3].y,start.groups[3].y,accuracy:0.02)
    }

    func testTimedSpacesHaveVisibleContinuousForwardLead() {
        let specs: [(String,Double,Double)] = [("night",0,1),(" ",0,5),("like",2,3)]
        let words = specs.enumerated().map { i,s in WordPlacement(atom:TextAtom(word:LyricWord(sourceID:"\(i)",text:s.0,range:.init(s.1,s.2))),rect:.zero,pieces:[],width:s.0 == " " ? 8 : 100,fontSize:40,fadeHeight:48) }
        let path = MaskPath(words,fadeWidth:20)
        XCTAssertGreaterThan(path.anticipatedPosition(at:1.9,amount:0.12)-path.position(at:1.9),5)
        var last = path.anticipatedPosition(at:0,amount:0.12)
        for i in 1...359 {
            let t = Double(i)/120, p = path.anticipatedPosition(at:t,amount:0.12)
            XCTAssertGreaterThan(p,last); XCTAssertGreaterThanOrEqual(p,path.position(at:t)); last = p
        }
    }

    func testHighlightSmootherNeverAddsSyntheticLeadOrLag() {
        var smoother = HighlightSmoother()
        XCTAssertEqual(smoother.sample(target:0,now:0,playing:false,reset:true,fadeWidth:48),0)
        XCTAssertEqual(smoother.sample(target:100,now:0.1,playing:true,reset:false,fadeWidth:48),100,accuracy:0.001)
        let before = smoother.value
        let duringStall = smoother.sample(target:100,now:0.2,playing:true,reset:false,fadeWidth:48)
        XCTAssertEqual(duringStall,before,accuracy:0.001)
        XCTAssertEqual(smoother.sample(target:80,now:0.3,playing:false,reset:false,fadeWidth:48),80,accuracy:0.001)
        let resumed = smoother.sample(target:80,now:1,playing:true,reset:false,fadeWidth:48)
        XCTAssertEqual(resumed,80,accuracy:0.001)
    }

    @MainActor func testPausedMaskIsExactAndDoesNotDrift() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml:fixture,time:1,hostTime:0)
        let a = view.render(at:0), b = view.render(at:100)
        XCTAssertEqual(a.groups[0].maskPosition,b.groups[0].maskPosition)
        view.synchronize(time:0,playing:false,seek:true,hostTime:100)
        XCTAssertLessThan(view.render(at:100).groups[0].maskPosition,0)
    }

    @MainActor func testColorAndMotionChangesDoNotRebuildText() throws {
        let view = makeMotionTestView(frame:CGRect(x:0,y:0,width:760,height:720))
        try view.load(ttml:fixture,hostTime:0)
        view.finishLayout(at:0)
        let layouts = view.render(at:0).layoutCount
        view.configuration.effects.glowRadiusScale = 2
        view.configuration.effects.isBlurEnabled = false
        view.configuration.appearance.compositing.channelBlend.highlight = .plusLighter
        var p = LyricsPalette.dark; p.mainActive = LyricsColor(0.3,0.7,0.5); view.configuration.appearance.palette = p
        XCTAssertEqual(view.render(at:1).layoutCount,layouts)
    }

    func testExitHighlightFadesImmediatelyAndHasNoTailAfterDeadline() throws {
        let word = LyricWord(sourceID:"w",text:"Glow",range:.init(0,4))
        let line = LyricLine(sourceID:"l",range:.init(0,4),words:[word],isWordTimed:true)
        var config = LyricsConfiguration()
        config.motion.exitFadeDelay = 0
        let layout = TextLayoutEngine().group(PreparedGroup(source:.init(main:line),main:line,background:nil),width:760,config:config,dynamic:true,hasDuet:false).main
        let node = LineNode(layout,config:config,previous:nil,now:0)
        node.update(now:0,media:2,floatTime:2,active:true,alpha:1,background:false,config:config,seek:true)
        node.update(now:1,media:2,floatTime:2,active:false,alpha:1,background:false,config:config)
        let glyph = node.words[0].glyphs[0]
        let start = try XCTUnwrap(glyph.visual).activeAlpha
        node.update(now:1.01,media:2.01,floatTime:2.01,active:false,alpha:1,background:false,config:config)
        let fading = try XCTUnwrap(glyph.visual).activeAlpha
        XCTAssertLessThan(fading,start)
        node.update(now:1.29,media:4,floatTime:4,active:false,alpha:0.5,background:false,config:config)
        let tail = try XCTUnwrap(glyph.visual).activeAlpha
        XCTAssertEqual(tail,0,accuracy:0.00001)
    }

    func testEarlySwitchPreservesEveryGlyphTransformWhileHighlightAndGlowFade() throws {
        let words = [
            LyricWord(sourceID: "a", text: "sum", range: .init(0, 0.699)),
            LyricWord(sourceID: "b", text: "mer", range: .init(0.699, 1.52))
        ]
        let line = LyricLine(sourceID: "line", range: .init(0, 0.92), words: words, isWordTimed: true)
        for emphasis in [false, true] {
            var config = LyricsConfiguration()
            config.effects.isEmphasisEnabled = emphasis
            config.motion.exitFade = 0.2
            let layout = TextLayoutEngine().group(
                PreparedGroup(source: .init(main: line), main: line, background: nil),
                width: 760, config: config, dynamic: true, hasDuet: false
            ).main
            let exiting = LineNode(layout, config: config, previous: nil, now: 0)
            let reference = LineNode(layout, config: config, previous: nil, now: 0)
            if emphasis { XCTAssertNotNil(layout.words.last?.atom.emphasis) }

            func sample(_ time: Double, pausedFor: Double = 0) throws -> GlyphVisual {
                let active = time < 0.92
                let ink = active ? time : exitCatchUpTime(start: 0.92, end: 1.52, elapsed: time - 0.92, duration: 0.28)
                exiting.update(now: time + pausedFor, media: ink, floatTime: time, active: active,
                               alpha: 1, background: false, config: config, seek: time == 0)
                reference.update(now: time + pausedFor, media: time, floatTime: time, active: true,
                                 alpha: 1, background: false, config: config, seek: time == 0)
                let actual = exiting.words.flatMap(\.glyphs).compactMap(\.visual)
                let expected = reference.words.flatMap(\.glyphs).compactMap(\.visual)
                if emphasis { XCTAssertEqual(actual.count, 6) }
                XCTAssertEqual(actual.map(\.frame), expected.map(\.frame))
                return try XCTUnwrap(actual.last)
            }
            let start = try sample(0)
            let exit = try sample(0.92)
            let afterFade = try sample(1.23)
            XCTAssertLessThan(afterFade.frame.midY, exit.frame.midY)
            if emphasis {
                XCTAssertGreaterThan(afterFade.frame.height, exit.frame.height)
                XCTAssertLessThan(afterFade.frame.minY, exit.frame.minY)
            }
            XCTAssertEqual(afterFade.glowOpacity, 0)
            XCTAssertEqual(afterFade.activeAlpha, 0)
            XCTAssertEqual(try sample(1.23, pausedFor: 1).frame.midY, afterFade.frame.midY, accuracy: 0.0001)
            let end = try sample(1.52, pausedFor: 1)
            XCTAssertLessThan(end.frame.midY, afterFade.frame.midY)
            XCTAssertEqual(try sample(4, pausedFor: 1).frame.midY, start.frame.midY, accuracy: 0.0001)
        }
    }

    func testEmphasisGlowIsZeroBeforeEmphasisAndTintedDuringIt() throws {
        let word = LyricWord(sourceID:"w",text:"Soooo",range:.init(0,5))
        let line = LyricLine(sourceID:"l",range:.init(0,5),words:[word],isWordTimed:true)
        var config = LyricsConfiguration()
        var pal = LyricsPalette.dark; pal.emphasisGlow = LyricsColor(0.2,0.8,0.6); config.appearance.palette = pal
        let layout = TextLayoutEngine().group(PreparedGroup(source:.init(main:line),main:line,background:nil),width:760,config:config,dynamic:true,hasDuet:false).main
        let node = LineNode(layout,config:config,previous:nil,now:0)
        node.update(now:0,media:0,floatTime:0,active:true,alpha:1,background:false,config:config,seek:true)
        let glyph = try XCTUnwrap(node.words.first?.glyphs.first)

        // Nothing glows before the emphasis envelope opens.
        let before = try XCTUnwrap(glyph.visual)
        XCTAssertEqual(before.glowOpacity,0,accuracy:0.0001)
        XCTAssertEqual(before.glowRadius,0,accuracy:0.0001)

        node.update(now:1.5,media:1.5,floatTime:1.5,active:true,alpha:1,background:false,config:config)
        let during = try XCTUnwrap(glyph.visual)
        XCTAssertGreaterThan(during.glowOpacity,0)
        XCTAssertGreaterThan(during.glowRadius,0)
        XCTAssertEqual(during.glowColor,pal.emphasisGlow)

        node.update(now: 1.5, media: 1.5, floatTime: 1.5, active: true, alpha: 1, background: true, config: config)
        let backingVocal = try XCTUnwrap(glyph.visual)
        XCTAssertEqual(backingVocal.glowOpacity, during.glowOpacity / 2, accuracy: 0.0001)
        XCTAssertEqual(backingVocal.glowRadius, during.glowRadius, accuracy: 0.0001)
    }

    @MainActor
    func testInactiveRowScaleShrinksOnlyTheInactiveRowsDuringPlayback() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='4s'>One</p><p begin='4s' end='8s'>Two</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        view.configuration.motion.isSpringEnabled = false
        view.configuration.effects.inactiveRowScale = 0.88
        try view.load(ttml: data, time: 1, playing: true, hostTime: 0)

        let scaled = view.render(at: 0.1)
        XCTAssertEqual(scaled.groups[0].scale, 1, accuracy: 0.001)
        XCTAssertEqual(scaled.groups[1].scale, 0.88, accuracy: 0.001)
        view.configuration.effects.isInactiveRowScaleEnabled = false
        let unscaled = view.render(at: 0.2)
        XCTAssertEqual(unscaled.groups[0].scale, 1, accuracy: 0.001)
        XCTAssertEqual(unscaled.groups[1].scale, 1, accuracy: 0.001)
    }

    @MainActor
    func testInactiveRowBrightnessIgnoresTheInactiveRowScaleSwitch() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='4s'>One</p><p begin='4s' end='8s'>Two</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        view.configuration.motion.isSpringEnabled = false
        view.configuration.effects.inactiveRowScale = 0.80
        try view.load(ttml: data, time: 1, playing: true, hostTime: 0)

        _ = view.render(at: 0.1)
        let scaledAlphas = view.groupFocusAlphas
        XCTAssertEqual(scaledAlphas[0], 1, accuracy: 0.001)
        XCTAssertEqual(scaledAlphas[1], 0, accuracy: 0.001)

        view.configuration.effects.isInactiveRowScaleEnabled = false
        let unscaled = view.render(at: 0.2)
        XCTAssertEqual(unscaled.groups[0].scale, 1, accuracy: 0.001)
        XCTAssertEqual(unscaled.groups[1].scale, 1, accuracy: 0.001)
        XCTAssertEqual(view.groupFocusAlphas, scaledAlphas)
    }

    func testLineNodeDiscardContentReleasesGlyphs() throws {
        let word = LyricWord(sourceID: "w", text: "Testing", range: .init(0, 3))
        let line = LyricLine(sourceID: "l", range: .init(0, 3), words: [word], isWordTimed: true)
        let config = LyricsConfiguration()
        let layout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 760,
            config: config,
            dynamic: true,
            hasDuet: false
        ).main
        let node = LineNode(layout, config: config, previous: nil, now: 0)
        XCTAssertTrue(node.hasContent)
        XCTAssertFalse(node.words.isEmpty)

        node.discardContent()
        XCTAssertFalse(node.hasContent)
        XCTAssertTrue(node.words.isEmpty)
        XCTAssertTrue(node.sublines.isEmpty)

        // A discarded node still owns its layout, so it can rebuild on demand.
        node.ensureContent(config: config, now: 1)
        XCTAssertTrue(node.hasContent)
        XCTAssertFalse(node.words.isEmpty)
    }

    @MainActor
    func testLyricsViewPruneTransientCachesAndLifecycleTeardown() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='3s'><span begin='0s' end='3s'>One</span></p><p begin='3s' end='6s'><span begin='3s' end='6s'>Two</span></p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        try view.load(ttml: data, playing: true, hostTime: 0)
        _ = view.render(at: 1.0)
        view.pruneTransientCaches()
        view.releaseRenderingResources()
        XCTAssertFalse(view.isDisplayUpdateRunning)
    }

    @MainActor
    func testHeightOnlyResizeDoesNotReflowText() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='3s'>First lyric line</p><p begin='3s' end='6s'>Second lyric line</p><p begin='6s' end='9s'>Third lyric line</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 393, height: 600))
        try view.load(ttml: data, time: 0.5, playing: true, hostTime: 0)
        let initial = view.render(at: 0.5)
        let initialLayouts = initial.layoutCount

        // Simulates hiding bottom controls: only height changes, width is fixed.
        view.frame = CGRect(x: 0, y: 0, width: 393, height: 760)
        #if os(macOS)
        view.layout()
        #elseif os(iOS)
        view.layoutSubviews()
        #endif
        let resized = view.render(at: 0.6)
        XCTAssertEqual(resized.layoutCount, initialLayouts, "Height-only resize must not trigger text reflow")
    }

    @MainActor
    func testTapHighlightDefaultAndLongPressSuppressesBuiltInMenu() {
        let config = LyricsConfiguration()
        #if os(iOS)
        XCTAssertTrue(config.resolvedTapHighlight)
        #else
        XCTAssertFalse(config.resolvedTapHighlight)
        #endif
        XCTAssertEqual(config.behavior.interaction.browseResumeDelay ?? -1, 4.0, accuracy: 0.001)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 393, height: 700))
        var receivedLongPress: LyricsLongPressEvent?
        view.onLongPress = { receivedLongPress = $0 }
        XCTAssertNotNil(view.onLongPress)
        XCTAssertNil(receivedLongPress)
        var receivedScroll: LyricsScrollEvent?
        view.onUserScroll = { receivedScroll = $0 }
        XCTAssertNotNil(view.onUserScroll)
        XCTAssertNil(receivedScroll)
    }

    @MainActor
    func testBrowsingKeepsBlurClearedUntilFourSecondAutoReturn() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='10s'>Line one</p><p begin='10s' end='20s'>Line two</p><p begin='20s' end='30s'>Line three</p></div></body></tt>".utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 393, height: 700))
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml: data, time: 1, playing: true, hostTime: 0)
        _ = view.render(at: 1.0)
        // User scrolls and lifts finger at t=2.0.
        view.scroll(by: 120, hostTime: 2.0)
        _ = view.render(at: 2.0)
        view.updatePointerLocation(CGPoint(x: -1, y: -1), hostTime: 2.0)
        // Still sharp at t=5.5 (3.5s after lifting finger, < 4.0s resume delay).
        let browsing = view.render(at: 5.5)
        XCTAssertFalse(browsing.following)
        XCTAssertEqual(browsing.groups[2].blur, 0, accuracy: 0.01)
        // At t=6.1 (> 4.0s after lifting finger), auto-return kicks in and blur resumes.
        let returned = view.render(at: 6.1)
        XCTAssertTrue(returned.following)
        let afterReturn = view.render(at: 6.5)
        XCTAssertGreaterThan(afterReturn.groups[2].blur, 0.5)
    }

    @MainActor
    func testBlurDepthRampsWithSignedDistanceFromFocus() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml'><body><div>
        <p begin='0s' end='5s'>Row 0</p>
        <p begin='5s' end='10s'>Row 1</p>
        <p begin='10s' end='15s'>Row 2</p>
        <p begin='15s' end='20s'>Row 3</p>
        <p begin='20s' end='25s'>Row 4</p>
        <p begin='25s' end='30s'>Row 5</p>
        </div></body></tt>
        """.utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 393, height: 760))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.effects.blurRadius = 1.5
        view.configuration.effects.blurRowStep = 0.9
        view.configuration.effects.maxBlurRadius = 4.0
        try view.load(ttml: data, time: 11, playing: true, hostTime: 0)
        // Row 2 is active (offset 0). Let blur ramps settle.
        _ = view.render(at: 0)
        let settled = view.render(at: 1.0)
        let prev = settled.groups[1].blur       // offset -1
        let active = settled.groups[2].blur     // offset 0
        let next1 = settled.groups[3].blur      // offset +1
        let next2 = settled.groups[4].blur      // offset +2
        let next3 = settled.groups[5].blur      // offset +3
        XCTAssertEqual(active, 0, accuracy: 0.001)
        XCTAssertGreaterThan(next1, 0)
        XCTAssertLessThan(next1, next2)
        XCTAssertLessThan(next2, next3)
        XCTAssertEqual(prev, next3, accuracy: 0.001)
        XCTAssertGreaterThan(prev, next1)
        XCTAssertEqual(next3, 4.0, accuracy: 0.001)
    }

    @MainActor
    func testActiveRowDeblursThroughIntermediateStepsInsteadOfHardCut() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml'><body><div>
        <p begin='0s' end='4s'>First line</p>
        <p begin='4s' end='8s'>Second line</p>
        <p begin='8s' end='12s'>Third line</p>
        </div></body></tt>
        """.utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 393, height: 760))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.effects.maxBlurRadius = 4.0
        view.configuration.effects.blurTransition = 0.40
        try view.load(ttml: data, time: 0.5, playing: true, hostTime: 0)
        // Advance until row 1 (+1 from row 0) is holding its medium blur.
        var host = 0.0
        for _ in 0..<180 {
            host += 1.0 / 60.0
            _ = view.render(at: host)
            if host >= 2.8 { break }
        }
        // Advance into row 1's activation at media=4.0 (host=3.5).
        while host < 3.52 {
            host += 1.0 / 60.0
            _ = view.render(at: host)
        }
        let earlyActive = view.render(at: host + 0.04)
        XCTAssertTrue(earlyActive.groups[1].active)
        // Row 1 must still be stepping down through intermediate blur rather than
        // hard-cutting to 0 on the very first active frame.
        XCTAssertGreaterThan(earlyActive.groups[1].blur, 0.2)
        // Once the spring-dependent de-blur ramp completes, row 1 is crisp.
        let settledActive = view.render(at: host + 0.30)
        XCTAssertEqual(settledActive.groups[1].blur, 0, accuracy: 0.01)
        view.releaseRenderingResources()
    }

    @MainActor
    func testExitingRowRegainsBlurImmediatelyUponLeavingFocus() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml'><body><div>
        <p begin='0s' end='4s'><span begin='0s' end='4s'>First line</span></p>
        <p begin='4s' end='8s'><span begin='4s' end='8s'>Second line</span></p>
        <p begin='8s' end='12s'><span begin='8s' end='12s'>Third line</span></p>
        </div></body></tt>
        """.utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 393, height: 760))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.motion.exitBlurDelay = 0
        view.configuration.effects.maxBlurRadius = 4.0
        view.configuration.effects.blurTransition = 0.40
        try view.load(ttml: data, time: 0.5, playing: true, hostTime: 0)
        var host = 0.0
        // Play through row 1 (media 4s -> 8s -> host 3.5s -> 7.5s).
        while host < 7.55 {
            host += 1.0 / 60.0
            _ = view.render(at: host)
        }
        // Within 80ms after row 1 exits focus it must already carry blur again
        // instead of waiting for a bake to land.
        let exiting = view.render(at: host + 0.08)
        XCTAssertFalse(exiting.groups[1].active)
        XCTAssertGreaterThan(exiting.groups[1].blur, 0.2)
        XCTAssertTrue(view.blurredGroupIndices.contains(1))
        view.releaseRenderingResources()
    }

    @MainActor
    func testInterludeKeepsAllFollowingRowsStillUntilNextCue() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml' xmlns:ttm='http://www.w3.org/ns/ttml#metadata'><body><div>
        <p begin='0s' end='5s'><span begin='0s' end='5s'>A long line that wraps</span><span ttm:role='x-bg' begin='1s' end='4s'>Echo</span></p>
        <p begin='12s' end='14s'>Next</p><p begin='14s' end='16s'>Second</p><p begin='16s' end='18s'>Third</p>
        </div></body></tt>
        """.utf8)
        for anchor in [LyricsFocusAnchor.top, .center, .bottom] {
            let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 420, height: 800))
            view.configuration.layout.focusAnchor = anchor
            view.configuration.behavior.timing.isLeadInEnabled = false
            view.configuration.motion.compactsInterludeSlot = false
            try view.load(ttml: data, playing: true, hostTime: 0)
            // Early enough for the rows to come to rest before the comparison.
            view.finishLayout(at: 0)
            let before = view.render(at: 4.9)
            for t in [4.99, 5, 5.03, 5.1, 5.2, 5.5, 7, 11.72, 11.8, 11.999] {
                let frame = view.render(at: t)
                for row in 1...3 {
                    XCTAssertEqual(frame.groups[row].y, before.groups[row].y, accuracy: 0.001, "at \(t), row \(row)")
                }
                if t == 7 {
                    XCTAssertNotNil(frame.interlude)
                    XCTAssertLessThan(frame.groups[0].y, before.groups[0].y)
                }
            }
            _ = view.render(at: 12)
            let next = view.render(at: 13)
            for row in 1...3 { XCTAssertLessThan(next.groups[row].y, before.groups[row].y) }
            // A seek into the marker-free handoff reconstructs the same slot.
            view.synchronize(time: 11.9, playing: true, seek: true, hostTime: 14)
            let replay = view.render(at: 14)
            XCTAssertNil(replay.interlude)
            XCTAssertEqual(replay.groups[1].y, before.groups[1].y, accuracy: 0.001)
        }
    }

    @MainActor
    func testCompactInterludeAlignsLikeOneRowThroughFadeAndSeek() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml'><body><div>
        <p begin='0s' end='3s'>A long lyric that wraps over several rows before the break</p>
        <p begin='10s' end='13s'>Next</p><p begin='13s' end='16s'>Last</p>
        </div></body></tt>
        """.utf8)
        for anchor in [LyricsFocusAnchor.top, .center, .bottom] {
            let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 350, height: 720))
            view.configuration.behavior.timing.isLeadInEnabled = false
            view.configuration.layout.focusAnchor = anchor
            view.configuration.layout.focusOffset = 17
            view.configuration.motion.isSpringEnabled = false
            view.configuration.motion.compactsInterludeSlot = true
            try view.load(ttml: data, playing: true, hostTime: 0)

            let playing = view.render(at: 2.99)
            XCTAssertNil(playing.interlude)
            let gap = view.render(at: 5)
            let dots = try XCTUnwrap(gap.interlude)
            let rowHeight = playing.groups[1].height
            XCTAssertGreaterThan(playing.groups[0].height, rowHeight)
            XCTAssertLessThan(gap.groups[0].y, playing.groups[0].y)
            let shift = playing.groups[1].y - gap.groups[1].y
            // A bottom-aligned row already ends at the focus axis.
            if anchor == .bottom { XCTAssertEqual(shift, 0, accuracy: 0.001) }
            else { XCTAssertGreaterThan(shift, 0) }
            XCTAssertEqual(playing.groups[2].y - gap.groups[2].y, shift, accuracy: 0.001)
            XCTAssertEqual(dots.y - (gap.groups[0].y + gap.groups[0].height), rowHeight / 2, accuracy: 0.001)
            XCTAssertEqual(gap.groups[1].y - dots.y, rowHeight / 2, accuracy: 0.001)

            let fade = view.render(at: 9.9)
            XCTAssertNil(fade.interlude)
            XCTAssertEqual(fade.groups[1].y, gap.groups[1].y, accuracy: 0.001)
            let next = view.render(at: 10)
            XCTAssertEqual(dots.y, next.groups[1].y + rowHeight / 2, accuracy: 0.001)
            view.synchronize(time: 5, playing: true, seek: true, hostTime: 11)
            let replay = view.render(at: 11)
            XCTAssertEqual(try XCTUnwrap(replay.interlude).y, dots.y, accuracy: 0.001)
            XCTAssertEqual(replay.groups[1].y, gap.groups[1].y, accuracy: 0.001)
        }
    }

    @MainActor
    func testCompactInterludeDoesNotMoveShortRowsOrOverrideInlineMode() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml'><body><div>
        <p begin='0s' end='3s'>Short</p><p begin='10s' end='13s'>Next</p>
        </div></body></tt>
        """.utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 390, height: 720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.motion.isSpringEnabled = false
        view.configuration.motion.compactsInterludeSlot = true
        try view.load(ttml: data, playing: true, hostTime: 0)
        let playing = view.render(at: 2)
        let compact = view.render(at: 5)
        XCTAssertEqual(compact.groups[1].y, playing.groups[1].y, accuracy: 0.001)
        view.configuration.motion.focusesInterludeSlot = false
        let inline = view.render(at: 5.1)
        XCTAssertNotNil(inline.interlude)
        XCTAssertEqual(inline.groups[0].y, playing.groups[0].y, accuracy: 0.001)
        XCTAssertGreaterThan(inline.groups[1].y, playing.groups[1].y)
    }

    @MainActor
    func testCompactInterludeMovesBothEdgesTogetherAndCentersDotsDuringSpring() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml' xmlns:ttm='http://www.w3.org/ns/ttml#metadata'><body><div>
        <p begin='0s' end='3s'><span begin='0s' end='3s'>A long lyric that wraps over several rows</span><span ttm:role='x-bg' begin='1s' end='3s'>Echo</span></p>
        <p begin='10s' end='13s'>Next</p>
        </div></body></tt>
        """.utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 350, height: 720))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.layout.focusAnchor = .center
        view.configuration.motion.compactsInterludeSlot = true
        try view.load(ttml: data, playing: true, hostTime: 0)
        let before = view.render(at: 2.9)
        _ = view.render(at: 3)
        for time in [3.02, 3.08, 3.2, 3.4, 5] {
            let frame = view.render(at: time)
            let dots = try XCTUnwrap(frame.interlude)
            let upper = frame.groups[0]
            let lower = frame.groups[1]
            XCTAssertLessThan(upper.y, before.groups[0].y)
            XCTAssertLessThan(lower.y, before.groups[1].y)
            XCTAssertEqual(dots.y - (upper.y + upper.height), lower.y - dots.y, accuracy: 0.001)
            if time == 5 {
                XCTAssertEqual(lower.y - dots.y, lower.height / 2, accuracy: 0.001)
            }
        }
    }

    @MainActor
    func testInterludeStaysCenteredBetweenRowsDuringTheFocusSpring() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml'><body><div>
        <p begin='0s' end='3s'>The upper line wraps at this viewport width</p>
        <p begin='10s' end='13s'>下一行</p>
        </div></body></tt>
        """.utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 350, height: 680))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.behavior.timing.preservesCompletedParallelHighlight = false
        view.configuration.effects.inactiveRowScale = 0.88
        try view.load(ttml: data, time: 1, playing: true, hostTime: 0)
        _ = view.render(at: 1.5)
        _ = view.render(at: 2)
        for time in [2.08, 2.14, 2.27, 2.6, 3.2] {
            let frame = view.render(at: time)
            let dots = try XCTUnwrap(frame.interlude)
            let upperBottom = frame.groups[0].y + frame.groups[0].height
            let lowerTop = frame.groups[1].y
            XCTAssertEqual(dots.y - upperBottom, lowerTop - dots.y, accuracy: 0.001)
        }
    }

    @MainActor
    func testFocusInterludeSlotPromotesMidSongInterludeToActiveAnchor() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml'><body><div>
        <p begin='0s' end='2s'>First long lyric line that completes before the instrumental break</p>
        <p begin='9s' end='12s'>Next line after interlude</p>
        </div></body></tt>
        """.utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 393, height: 700))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.behavior.timing.preservesCompletedParallelHighlight = false
        view.configuration.motion.isSpringEnabled = false
        view.configuration.effects.isBlurEnabled = false
        view.configuration.layout.focusAnchor = .top
        view.configuration.layout.focusPosition = 0.075
        view.configuration.layout.focusOffset = 0
        view.configuration.motion.focusesInterludeSlot = true
        view.configuration.motion.compactsInterludeSlot = false
        try view.load(ttml: data, time: 0.5, playing: true, hostTime: 0)

        let playing = view.render(at: 0.5)
        let alignY = Double(view.bounds.height) * view.configuration.resolvedFocusPosition
        XCTAssertEqual(playing.groups[0].y, alignY, accuracy: 0.5)

        // Check the 20 ms pre-exit lookahead right before row 0 finishes:
        // row 1 must NEVER move downward before the stack shifts up.
        let preExit = view.render(at: 1.49) // media = 1.99s
        XCTAssertLessThanOrEqual(preExit.groups[1].y, playing.groups[1].y + 0.01)

        // Enter the mid-song interlude: row 0 must scroll UP out of the focus
        // slot, and the interlude dots must occupy the top focus slot directly
        // above row 1.
        let inGap = view.render(at: 4.0)
        let dots = try XCTUnwrap(inGap.interlude)
        XCTAssertLessThan(inGap.groups[0].y, playing.groups[0].y - 20)
        XCTAssertEqual(inGap.groups[1].y, playing.groups[1].y, accuracy: 0.001)
        XCTAssertEqual(dots.y, alignY + playing.groups[0].height / 2, accuracy: 0.5)

        // The marker vanishes before the cue; its slot must survive until then.
        let postGapBeforeLine1 = view.render(at: 8.35) // media = 8.85s
        XCTAssertNil(postGapBeforeLine1.interlude)
        XCTAssertEqual(postGapBeforeLine1.groups[0].y, inGap.groups[0].y, accuracy: 0.5)
        XCTAssertEqual(postGapBeforeLine1.groups[1].y, playing.groups[1].y, accuracy: 0.001)

        // When row 1 starts singing, it stays cleanly at `alignY` with zero bounce.
        let nextPlaying = view.render(at: 9.0)
        XCTAssertNil(nextPlaying.interlude)
        XCTAssertEqual(nextPlaying.groups[0].y, inGap.groups[0].y, accuracy: 0.5)
        XCTAssertEqual(nextPlaying.groups[1].y, alignY, accuracy: 0.5)

        // Seeking back into an already-played interlude must reset the marker's
        // high-water clock so the dots replay smoothly instead of freezing.
        _ = view.synchronize(time: 3.0, playing: true, seek: true, motion: .immediate, hostTime: 10.0)
        let replayedStart = try XCTUnwrap(view.render(at: 10.0).interlude)
        let replayedLater = try XCTUnwrap(view.render(at: 13.0).interlude)
        XCTAssertLessThan(replayedStart.walk[2], 0.5)
        XCTAssertGreaterThan(replayedLater.walk[1], replayedStart.walk[1])
    }

    @MainActor
    func testFocusInterludeSlotWorksWithCenterAlignmentForIntroAndMidSongInterludes() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml'><body><div>
        <p begin='6s' end='8s'>First long lyric line that wraps across multiple rows before the instrumental break</p>
        <p begin='15s' end='18s'>Next line after interlude</p>
        </div></body></tt>
        """.utf8)
        let view = makeMotionTestView(frame: CGRect(x: 0, y: 0, width: 420, height: 700))
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.behavior.timing.preservesCompletedParallelHighlight = false
        view.configuration.motion.isSpringEnabled = false
        view.configuration.effects.isBlurEnabled = false
        view.configuration.layout.focusAnchor = .center
        view.configuration.layout.focusPosition = 0.27
        view.configuration.layout.focusOffset = 0
        view.configuration.motion.focusesInterludeSlot = true
        view.configuration.motion.compactsInterludeSlot = false
        try view.load(ttml: data, time: 0.5, playing: true, hostTime: 0)

        let alignY = Double(view.bounds.height) * view.configuration.resolvedFocusPosition
        let markerHeight = view.configuration.resolvedFontSize(for: view.bounds.width)
        let markerMargin = markerHeight * 0.4

        // Intro interlude with `.center` anchor: dots sit at `alignY` and row 0
        // starts cleanly below the marker margin without overlapping.
        let intro = view.render(at: 0.5)
        let introDots = try XCTUnwrap(intro.interlude)
        XCTAssertEqual(introDots.y, alignY, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(
            intro.groups[0].y,
            introDots.y + markerHeight / 2 + markerMargin - 0.5
        )

        // Playing row 0: centered at `alignY`.
        let playing = view.render(at: 6.5) // media = 7.0s
        XCTAssertEqual(playing.groups[0].y + playing.groups[0].height / 2, alignY, accuracy: 0.5)

        // Enter mid-song interlude: row 0 moves UP out of focus, dots take `alignY`,
        // and row 1 retains its original position.
        let inGap = view.render(at: 10.0) // media = 10.5s
        let midDots = try XCTUnwrap(inGap.interlude)
        XCTAssertEqual(midDots.y, alignY, accuracy: 0.5)
        XCTAssertLessThan(inGap.groups[0].y, playing.groups[0].y - 20)
        XCTAssertEqual(inGap.groups[1].y, playing.groups[1].y, accuracy: 0.001)

        // Exit interlude into the 0.25 s handoff window before row 1 starts:
        // Neither row moves until the next cue.
        let postGap = view.render(at: 14.35) // media = 14.85s
        XCTAssertNil(postGap.interlude)
        XCTAssertLessThanOrEqual(postGap.groups[0].y, inGap.groups[0].y + 0.5)
        XCTAssertEqual(postGap.groups[1].y, playing.groups[1].y, accuracy: 0.001)
        let next = view.render(at: 14.5)
        XCTAssertEqual(next.groups[1].y + next.groups[1].height / 2, alignY, accuracy: 0.5)
    }

    @MainActor
    func testBackgroundVocalHighlightIsSofterThanMainAcrossWindowAndOpaqueSurfaces() throws {
        let words = [
            LyricWord(sourceID: "bg-0", text: "Oh", range: .init(0, 1)),
            LyricWord(sourceID: "bg-1", text: "yeah", range: .init(1, 2))
        ]
        let line = LyricLine(sourceID: "bg", range: .init(0, 2), words: words, isWordTimed: true, isBackground: true)
        let prepared = PreparedGroup(source: .init(main: line), main: line, background: nil)

        // Window (non-opaque) surface used by macOS main panel and iOS.
        var windowConfig = LyricsConfiguration()
        windowConfig.appearance.compositing.isOpaqueSurface = false
        XCTAssertLessThan(LyricsPalette.dark.backgroundKaraokeOpacity, 0.65)
        let windowLayout = TextLayoutEngine().group(prepared, width: 420, config: windowConfig, dynamic: true, hasDuet: false).main
        let mainWindow = LineNode(windowLayout, config: windowConfig, previous: nil, now: 0)
        let bgWindow = LineNode(windowLayout, config: windowConfig, previous: nil, now: 0)
        mainWindow.update(now: 0, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: false, config: windowConfig, seek: true)
        bgWindow.update(now: 0, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: true, config: windowConfig, seek: true)
        let mainVisual = try XCTUnwrap(mainWindow.words.first?.glyphs.first?.visual)
        let bgVisual = try XCTUnwrap(bgWindow.words.first?.glyphs.first?.visual)
        let mainLitAlpha = mainVisual.activeAlpha + mainVisual.baseAlpha * (1 - mainVisual.activeAlpha)
        let bgLitAlpha = bgVisual.activeAlpha + bgVisual.baseAlpha * (1 - bgVisual.activeAlpha)
        XCTAssertEqual(mainLitAlpha, 1.0, accuracy: 0.001)
        XCTAssertEqual(bgLitAlpha, LyricsPalette.dark.backgroundKaraokeOpacity, accuracy: 0.001)

        // Opaque surface (macOS fullscreen / custom skins).
        var opaqueConfig = LyricsConfiguration()
        opaqueConfig.appearance.compositing.isOpaqueSurface = true
        let opaqueLayout = TextLayoutEngine().group(prepared, width: 420, config: opaqueConfig, dynamic: true, hasDuet: false).main
        let bgOpaque = LineNode(opaqueLayout, config: opaqueConfig, previous: nil, now: 0)
        bgOpaque.update(now: 0, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: true, config: opaqueConfig, seek: true)
        let bgOpaqueVisual = try XCTUnwrap(bgOpaque.words.first?.glyphs.first?.visual)
        XCTAssertEqual(bgOpaqueVisual.activeAlpha, LyricsPalette.dark.backgroundKaraokeOpacity, accuracy: 0.001)
    }

    func testSublineGlyphsStayBelowMainGlyphsInLineSpace() throws {
        var line = LyricLine(
            sourceID: "l",
            range: .init(0, 2),
            words: [LyricWord(sourceID: "w", text: "太陽", range: .init(0, 2))]
        )
        line.translations = [LyricTextLayer(language: "zh-Hans", text: "Sun")]
        let config = LyricsConfiguration()
        let layout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 760,
            config: config,
            dynamic: false,
            hasDuet: false
        ).main
        let node = LineNode(layout, config: config, previous: nil, now: 0)
        node.update(now: 0, media: 1, floatTime: 1, active: true, alpha: 1, background: false, config: config)

        let mainVisuals = node.words.flatMap(\.glyphs).compactMap(\.visual)
        let sublineVisuals = node.sublines.compactMap(\.visual)
        XCTAssertFalse(mainVisuals.isEmpty)
        XCTAssertFalse(sublineVisuals.isEmpty)
        let mainBottom = try XCTUnwrap(mainVisuals.map(\.frame.maxY).max())
        let sublineTop = try XCTUnwrap(sublineVisuals.map(\.frame.minY).min())
        XCTAssertGreaterThan(sublineTop, mainBottom)
        XCTAssertEqual(glyphVisuals(of: node).count, mainVisuals.count + sublineVisuals.count)
    }
}
