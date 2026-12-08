#if os(macOS)
import AppKit
import CoreImage
#endif
import NaturalLanguage
import XCTest
@testable import MelismaKit

final class BehaviorRegressionTests: XCTestCase {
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

    @MainActor func testBlurTransitionsAndPointerExitDeadline() throws {
        let view = LyricsView(frame:CGRect(x:0,y:0,width:760,height:720)); view.automaticDisplayUpdates = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml:fixture,playing:true,hostTime:0)
        let before = view.render(at:2.9)
        XCTAssertGreaterThan(before.groups[1].blur,1.2)
        let transition = view.render(at:3.01)
        XCTAssertGreaterThan(transition.groups[1].blur,1.2)
        let settled = view.render(at:3.6)
        XCTAssertEqual(settled.groups[1].blur,0,accuracy:0.001)
        XCTAssertGreaterThan(settled.groups[0].blur,1.2)
        view.synchronize(time:3.6,playing:false,hostTime:3.6)
        view.setPointerInside(true,hostTime:3.6); view.render(at:3.6)
        XCTAssertTrue(view.render(at:4.2).groups.allSatisfy { $0.blur < 0.001 })
        view.setPointerInside(false,hostTime:4.2)
        view.render(at:4.2)
        XCTAssertGreaterThan(view.render(at:4.3).groups[0].blur,0)
        XCTAssertGreaterThan(view.render(at:4.8).groups[0].blur,1.2)
    }

    @MainActor func testAllParallelRowsStaySharpWhenTTMLRangesOverlap() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='4s'><span begin='0s' end='4s'>Main</span></p><p begin='2s' end='6s'><span begin='2s' end='6s'>Background</span></p><p begin='4.5s' end='7.5s'><span begin='4.5s' end='7.5s'>Next</span></p></div></body></tt>".utf8)
        let view = LyricsView(frame:CGRect(x:0,y:0,width:760,height:720)); view.automaticDisplayUpdates = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml:data,playing:true,hostTime:0)
        let frame = view.render(at:3)
        XCTAssertEqual(frame.timeline.focus,0)
        XCTAssertEqual(frame.groups[0].blur,0,accuracy:0.001)
        // Blur transitions are intentionally eased; once the overlap has
        // settled, every concurrently highlighted row is sharp.
        let settled = view.render(at:3.6)
        XCTAssertEqual(settled.groups[0].blur,0,accuracy:0.001)
        XCTAssertEqual(settled.groups[1].blur,0,accuracy:0.001)
        view.render(at:4)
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
        let view = LyricsView(frame:CGRect(x:0,y:0,width:760,height:720)); view.automaticDisplayUpdates = false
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
        let view = LyricsView(frame:CGRect(x:0,y:0,width:760,height:720))
        view.automaticDisplayUpdates = false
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
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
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
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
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
            let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
            view.automaticDisplayUpdates = false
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

    @MainActor func testLoadEntryContinuesIndependentlyWhenIntroInterludeIsVisible() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='8s' end='10s'>First</p><p begin='15s' end='17s'>Second</p></div></body></tt>".utf8)
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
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
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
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

        let animated = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        animated.automaticDisplayUpdates = false
        animated.configuration.behavior.timing.isLeadInEnabled = false
        animated.configuration.effects.isBlurEnabled = false
        try animated.load(ttml: data, time: 0, playing: true, hostTime: 0)

        _ = animated.render(at: 0)
        let entrySamples = stride(from: 0.15, through: 1.5, by: 0.05).map {
            animated.render(at: $0).groups[0].y
        }

        let reference = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        reference.automaticDisplayUpdates = false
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
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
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
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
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

        let reference = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        reference.automaticDisplayUpdates = false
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
        let layers = LineLayers(layout,cache:GlyphCache(),scale:2,config:config,previous:nil,now:0)

        layers.update(now:0,media:1,floatTime:1,active:false,alpha:0,background:false,config:config,seek:true)
        let glyph = try XCTUnwrap(layers.words.first?.glyphs.first)
        XCTAssertEqual(glyph.baseOpacity,1,accuracy:0.0001)
        XCTAssertEqual(glyph.highlightOpacity,0,accuracy:0.0001)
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
        let layers = LineLayers(layout, cache: GlyphCache(), scale: 2, config: config, previous: nil, now: 0)

        layers.update(now: 0.35, media: 0.35, floatTime: 0.35, active: true, alpha: 1, background: false, config: config)

        // A discrete word is composed with one opacity value. Its gradient
        // boundary is pushed beyond the glyph instead of sweeping through it.
        for word in layers.words {
            let glyph = try XCTUnwrap(word.glyphs.first)
            XCTAssertGreaterThan(glyph.gradient.endPoint.x, 0.99)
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
            let layers = LineLayers(layout, cache: GlyphCache(), scale: 2, config: config, previous: nil, now: 0)

            // Establish the line highlight, then sample after its short line
            // transition has settled so the assertion isolates word timing.
            layers.update(now: 0, media: 0, floatTime: 0, active: true, alpha: 1, background: false, config: config)
            layers.update(now: 0.5, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: false, config: config)

            let glyphs = try layers.words.map { try XCTUnwrap($0.glyphs.first) }
            let opacities = glyphs.map { $0.baseOpacity + $0.highlightOpacity }
            XCTAssertGreaterThan(opacities[0], opacities[1] + 0.05)
            if fullscreen {
                // Opaque surfaces keep the unsung word solid in the inactive colour.
                XCTAssertEqual(glyphs[1].baseOpacity, 1, accuracy: 0.0001)
                XCTAssertEqual(glyphs[1].highlightOpacity, 0, accuracy: 0.0001)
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
        let layers = LineLayers(layout, cache: GlyphCache(), scale: 2, config: config, previous: nil, now: 0)

        layers.update(now: 0, media: 0, floatTime: 0, active: true, alpha: 1, background: false, config: config)
        layers.update(now: 0.5, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: false, config: config)
        let sweeping = try XCTUnwrap(layers.words.first?.glyphs.first).highlightOpacity
        XCTAssertLessThan(sweeping, 0.9)

        // The first word is still mid-sweep when the row leaves. It keeps that
        // amount and fades from there rather than jumping to fully lit.
        layers.update(now: 0.5, media: 0.5, floatTime: 0.5, active: false, alpha: 1, background: false, config: config)
        layers.update(now: 0.51, media: 0.51, floatTime: 0.51, active: false, alpha: 1, background: false, config: config)
        let exiting = try XCTUnwrap(layers.words.first?.glyphs.first).highlightOpacity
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
        let layers = LineLayers(layout, cache: GlyphCache(), scale: 2, config: config, previous: nil, now: 0)

        layers.update(now: 0, media: 0, floatTime: 0, active: true, alpha: 1, background: false, config: config)
        layers.update(now: 0.5, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: false, config: config)

        // Words on a second row must not inherit a row-local cursor compared
        // against the line-wide logical x, which left them on the inactive side.
        XCTAssertGreaterThan(Set(layers.words.map { $0.placement.rect.minY }).count, 1)
        for word in layers.words {
            for glyph in word.glyphs {
                XCTAssertGreaterThan(glyph.gradient.startPoint.x, 0.99)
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
        let layers = LineLayers(layout, cache: GlyphCache(), scale: 2, config: config, previous: nil, now: 0)

        layers.update(now: 0, media: 0, floatTime: 0, active: true, alpha: 1, background: false, config: config)
        layers.update(now: 0.5, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: false, config: config)
        let glyph = try XCTUnwrap(layers.words.first?.glyphs.first)
        XCTAssertGreaterThan(glyph.gradient.endPoint.x, 0.99)
        XCTAssertGreaterThan(glyph.baseOpacity + glyph.highlightOpacity, 0.28)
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
        let layers = LineLayers(layout, cache: GlyphCache(), scale: 2, config: config, previous: nil, now: 0)

        layers.update(now: 0, media: 0, floatTime: 0, active: true, alpha: 1, background: false, config: config, seek: true)
        let start = try XCTUnwrap(layers.words.first?.glyphs.first).root.position.y
        layers.update(now: 0.5, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: false, config: config)
        let moving = try XCTUnwrap(layers.words.first?.glyphs.first).root.position.y
        XCTAssertEqual(moving, start, accuracy: 0.0001)
        XCTAssertGreaterThanOrEqual(layers.renderedCursor, 1e8)

        layers.update(now: 4.5, media: 4.5, floatTime: 4.5, active: true, alpha: 1, background: false, config: config)
        let settled = try XCTUnwrap(layers.words.first?.glyphs.first).root.position.y
        XCTAssertEqual(settled, start, accuracy: 0.0001)
    }

    func testDiscreteHighlightKeepsEmphasisFloatAndGlow() throws {
        let word = LyricWord(sourceID: "word", text: "Soooo", range: .init(0, 4))
        let line = LyricLine(sourceID: "line", range: .init(0, 4), words: [word], isWordTimed: true)
        let prepared = PreparedGroup(source: .init(main: line), main: line, background: nil)

        func sample(_ mode: LyricsHighlightMode) throws -> (CGPoint, Float) {
            var config = LyricsConfiguration()
            config.effects.highlightMode = mode
            let layout = TextLayoutEngine().group(
                prepared,
                width: 760,
                config: config,
                dynamic: true,
                hasDuet: false
            ).main
            let layers = LineLayers(
                layout,
                cache: GlyphCache(),
                scale: 2,
                config: config,
                previous: nil,
                now: 0
            )
            layers.update(
                now: 0,
                media: 1,
                floatTime: 1,
                active: true,
                alpha: 1,
                background: false,
                config: config
            )
            layers.update(
                now: 1,
                media: 2,
                floatTime: 2,
                active: true,
                alpha: 1,
                background: false,
                config: config
            )
            let glyph = try XCTUnwrap(layers.words.first?.glyphs.first)
            return (glyph.root.position, glyph.glow.opacity)
        }

        let smooth = try sample(.smooth)
        let discrete = try sample(.discrete)
        XCTAssertEqual(discrete.0.y, smooth.0.y, accuracy: 0.001)
        XCTAssertEqual(discrete.1, smooth.1, accuracy: 0.001)
        XCTAssertGreaterThan(discrete.1, 0)
    }

    @MainActor func testFullscreenLineTimedRowsStayOpaqueAndCanBlur() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='2s' end='4s'>First</p><p begin='6s' end='8s'>Second</p></div></body></tt>".utf8)
        let view = LyricsView(frame:CGRect(x:0,y:0,width:760,height:720)); view.automaticDisplayUpdates = false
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
        let view = LyricsView(frame:CGRect(x:0,y:0,width:760,height:720)); view.automaticDisplayUpdates = false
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
        XCTAssertEqual(path.position(at:2.6),320,accuracy:0.001)
    }

    func testAnticipationMovesForwardThroughGapWithoutLag() {
        let words = [LyricWord(sourceID:"a",text:"A",range:.init(1,2)),LyricWord(sourceID:"b",text:"B",range:.init(4,5))]
        let path = MaskPath(words.map { WordPlacement(atom:TextAtom(word:$0),rect:.zero,pieces:[],width:100,fontSize:40,fadeHeight:48) },fadeWidth:20)
        XCTAssertGreaterThan(path.anticipatedPosition(at:3.5,amount:0.12),path.anticipatedPosition(at:2.5,amount:0.12))
        for i in 100...500 { let t = Double(i)/100; XCTAssertGreaterThanOrEqual(path.anticipatedPosition(at:t,amount:0.12),path.position(at:t)) }
    }

    func testExitResetsEmphasisAndIndependentBlendChannels() {
        let word = LyricWord(sourceID:"a",text:"Glow",range:.init(0,4))
        let line = LyricLine(sourceID:"line",range:.init(0,4),words:[word],isWordTimed:true)
        var config = LyricsConfiguration()
        config.appearance.compositing.channelBlend = .init(inactive:.normal,current:.normal,highlight:.plusLighter)
        let layout = TextLayoutEngine().group(PreparedGroup(source:.init(main:line),main:line,background:nil),width:760,config:config,dynamic:true,hasDuet:false).main
        let layers = LineLayers(layout,cache:GlyphCache(),scale:2,config:config,previous:nil,now:0)
        layers.update(now:0,media:1,floatTime:1,active:true,alpha:1,background:false,config:config)
        layers.update(now:1,media:2,floatTime:2,active:true,alpha:1,background:false,config:config)
        let glyph = layers.words[0].glyphs[0]
        XCTAssertGreaterThan(glyph.glow.opacity,0)
        XCTAssertEqual(glyph.gradient.colors?.count,9)
        layers.update(now:1.1,media:2,floatTime:2,active:false,alpha:0,background:false,config:config)
        layers.update(now:2,media:2,floatTime:2,active:false,alpha:0,background:false,config:config)
        XCTAssertEqual(glyph.glow.opacity,0)
        XCTAssertEqual(glyph.root.transform.m11,1,accuracy:0.001)
    }

    @MainActor func testExitCatchUpUsesWordEndBeyondTruncatedLine() throws {
        let view = LyricsView(frame:CGRect(x:0,y:0,width:760,height:720)); view.automaticDisplayUpdates = false
        try view.load(ttml:fixture,playing:true,hostTime:0)
        view.render(at:2.3)
        let exit = view.render(at:2.41)
        XCTAssertFalse(exit.groups[0].active)
        let half = view.render(at:2.55), complete = view.render(at:2.71)
        XCTAssertGreaterThan(half.groups[0].maskPosition,exit.groups[0].maskPosition)
        XCTAssertGreaterThan(complete.groups[0].maskPosition,half.groups[0].maskPosition)
    }

    func testExitCatchUpFadesHighlightDuringCatchUp() throws {
        let word = LyricWord(sourceID:"w",text:"Catch up",range:.init(0,4))
        let line = LyricLine(sourceID:"l",range:.init(0,4),words:[word],isWordTimed:true)
        let config = LyricsConfiguration()
        let layout = TextLayoutEngine().group(
            PreparedGroup(source:.init(main:line),main:line,background:nil),
            width:760,
            config:config,
            dynamic:true,
            hasDuet:false
        ).main
        let layers = LineLayers(layout,cache:GlyphCache(),scale:2,config:config,previous:nil,now:0)
        layers.update(now:0,media:1,floatTime:1,active:true,alpha:1,background:false,config:config,seek:true)
        let glyph = try XCTUnwrap(layers.words.first?.glyphs.first)
        let fadeDuration = 0.42

        layers.update(now:1,media:1,floatTime:1,active:false,alpha:1,background:false,config:config,highlightHold:true,highlightCatchUpProgress:0,highlightFadeDuration:fadeDuration)
        let initial = glyph.highlightOpacity
        layers.update(now:1.14,media:2,floatTime:1.14,active:false,alpha:1,background:false,config:config,highlightHold:true,highlightCatchUpProgress:0.33,highlightFadeDuration:fadeDuration)
        let duringCatchUp = glyph.highlightOpacity
        XCTAssertLessThan(duringCatchUp,initial)
        XCTAssertGreaterThanOrEqual(duringCatchUp,0.55)
        layers.update(now:1.27,media:2.1,floatTime:1.27,active:false,alpha:1,background:false,config:config,highlightHold:true,highlightCatchUpProgress:0.64,highlightFadeDuration:fadeDuration)
        XCTAssertGreaterThanOrEqual(glyph.highlightOpacity,0.55)

        layers.update(now:1.28,media:2.1,floatTime:1.28,active:false,alpha:1,background:false,config:config)
        XCTAssertLessThan(glyph.highlightOpacity,duringCatchUp)
        layers.update(now:1.6,media:4,floatTime:1.6,active:false,alpha:1,background:false,config:config)
        XCTAssertEqual(glyph.highlightOpacity,0,accuracy:0.001)
    }

    @MainActor func testExitCatchUpStaysSharpBeforeBlurReturns() throws {
        let view = LyricsView(frame:CGRect(x:0,y:0,width:760,height:720)); view.automaticDisplayUpdates = false
        try view.load(ttml:fixture,playing:true,hostTime:0)
        view.render(at:2.3)
        let exit = view.render(at:2.41)
        let catchUp = view.render(at:2.55)
        view.render(at:2.71)
        let afterCatchUp = view.render(at:3.1)

        XCTAssertEqual(exit.groups[0].blur,0,accuracy:0.001)
        XCTAssertEqual(catchUp.groups[0].blur,0,accuracy:0.001)
        XCTAssertGreaterThan(afterCatchUp.groups[0].blur,0.001)
    }

    @MainActor func testBackgroundRevealIsContinuousAndDoesNotOvershoot() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml' xmlns:ttm='http://www.w3.org/ns/ttml#metadata'><body><div><p begin='1s' end='4s'><span begin='1s' end='4s'>Main</span><span ttm:role='x-bg' begin='1s' end='4s'>Background</span></p></div></body></tt>".utf8)
        let view = LyricsView(frame:CGRect(x:0,y:0,width:760,height:720)); view.automaticDisplayUpdates = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml:data,playing:true,hostTime:0)
        let collapsed = view.render(at:0.9).groups[0].height
        let initial = view.render(at:1).groups[0].height
        XCTAssertEqual(initial,collapsed,accuracy:0.001)
        var previous = initial
        for i in 121...180 {
            let frame = view.render(at:Double(i)/120).groups[0]
            XCTAssertGreaterThanOrEqual(frame.height,previous)
            XCTAssertTrue((0.9...1).contains(frame.backgroundScale))
            XCTAssertEqual(frame.backgroundSlide,0)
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
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.layout.focusAnchor = .top
        view.configuration.layout.focusPosition = 0.18
        view.configuration.motion.isSpringEnabled = true
        // Use a critically damped spring so any downward reversal of row 2
        // proves a moving layout target rather than elastic spring bounce.
        view.configuration.motion.customPositionSpring = .nonBouncyPosition()
        try view.load(ttml: data, playing: true, hostTime: 0)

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

    @MainActor func testManualScrollReturnsAtNextLineWithOrderedCascade() throws {
        let view = LyricsView(frame:CGRect(x:0,y:0,width:760,height:720)); view.automaticDisplayUpdates = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml:fixture,playing:true,hostTime:0)
        view.render(at:2)
        view.scroll(by:140,hostTime:2); view.render(at:2)
        let before = view.render(at:2.999)
        XCTAssertFalse(before.following)
        let stillBrowsing = view.render(at:3)
        XCTAssertFalse(stillBrowsing.following)
        for i in stillBrowsing.groups.indices { XCTAssertEqual(stillBrowsing.groups[i].y,before.groups[i].y,accuracy:0.02) }
        view.setPointerInside(false,hostTime:3)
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
        let view = LyricsView(frame:CGRect(x:0,y:0,width:760,height:720)); view.automaticDisplayUpdates = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml:fixture,time:1,hostTime:0)
        let a = view.render(at:0), b = view.render(at:100)
        XCTAssertEqual(a.groups[0].maskPosition,b.groups[0].maskPosition)
        view.synchronize(time:0,playing:false,seek:true,hostTime:100)
        XCTAssertLessThan(view.render(at:100).groups[0].maskPosition,0)
    }

    @MainActor func testColorAndMotionChangesDoNotRebuildText() throws {
        let view = LyricsView(frame:CGRect(x:0,y:0,width:760,height:720)); view.automaticDisplayUpdates = false
        try view.load(ttml:fixture,hostTime:0)
        let layouts = view.render(at:0).layoutCount
        view.configuration.effects.glowRadiusScale = 2
        view.configuration.effects.isBlurEnabled = false
        view.configuration.appearance.compositing.channelBlend.highlight = .plusLighter
        var p = LyricsPalette.dark; p.mainActive = LyricsColor(0.3,0.7,0.5); view.configuration.appearance.palette = p
        XCTAssertEqual(view.render(at:1).layoutCount,layouts)
    }

    func testExitHighlightFadesImmediatelyAndHasNoTailAfterDeadline() {
        let word = LyricWord(sourceID:"w",text:"Glow",range:.init(0,4))
        let line = LyricLine(sourceID:"l",range:.init(0,4),words:[word],isWordTimed:true)
        let config = LyricsConfiguration()
        let layout = TextLayoutEngine().group(PreparedGroup(source:.init(main:line),main:line,background:nil),width:760,config:config,dynamic:true,hasDuet:false).main
        let layers = LineLayers(layout,cache:GlyphCache(),scale:2,config:config,previous:nil,now:0)
        layers.update(now:0,media:2,floatTime:2,active:true,alpha:1,background:false,config:config,seek:true)
        layers.update(now:1,media:2,floatTime:2,active:false,alpha:1,background:false,config:config)
        let glyph = layers.words[0].glyphs[0], start = layers.words[0].glyphs[0].highlightOpacity
        layers.update(now:1.01,media:2.01,floatTime:2.01,active:false,alpha:1,background:false,config:config)
        XCTAssertLessThan(glyph.highlightOpacity,start)
        layers.update(now:1.29,media:4,floatTime:4,active:false,alpha:0.5,background:false,config:config)
        XCTAssertEqual(glyph.highlightOpacity,0,accuracy:0.00001)
    }

    func testLineExitLetsEmphasisFloatDescendIndependentlyFromHighlightFade() throws {
        let word = LyricWord(sourceID:"w",text:"Soooo",range:.init(0,2))
        let line = LyricLine(sourceID:"l",range:.init(0,8),words:[word],isWordTimed:true)
        let config = LyricsConfiguration()
        let layout = TextLayoutEngine().group(
            PreparedGroup(source:.init(main:line),main:line,background:nil),
            width:760,
            config:config,
            dynamic:true,
            hasDuet:false
        ).main
        let layers = LineLayers(layout,cache:GlyphCache(),scale:2,config:config,previous:nil,now:0)

        // Establish the word's upward float before the line leaves.
        layers.update(now:0,media:1,floatTime:1,active:true,alpha:1,background:false,config:config,seek:true)

        // The exit sample keeps the emphasized word at its apex while the
        // line fade begins. Later host-time samples must move it down slowly;
        // they must not use the accelerated mask media time as the float
        // clock.
        layers.update(now:1,media:1.5,floatTime:1.5,active:false,alpha:1,background:false,config:config)
        let exitY = try XCTUnwrap(layers.words.first?.glyphs.first).root.position.y
        layers.update(now:1.25,media:1.75,floatTime:1.25,active:false,alpha:1,background:false,config:config)
        let duringFadeY = try XCTUnwrap(layers.words.first?.glyphs.first).root.position.y
        layers.update(now:3.5,media:3.5,floatTime:-0.5,active:false,alpha:1,background:false,config:config)
        let lateY = try XCTUnwrap(layers.words.first?.glyphs.first).root.position.y

        XCTAssertGreaterThan(duringFadeY,exitY)
        XCTAssertGreaterThan(lateY,duringFadeY)
    }

    #if os(macOS)
    func testEmphasisGlowUsesTintedGlyphSourceAndBlurFilter() {
        let word = LyricWord(sourceID:"w",text:"Soooo",range:.init(0,5))
        let line = LyricLine(sourceID:"l",range:.init(0,5),words:[word],isWordTimed:true)
        var config = LyricsConfiguration()
        var pal = LyricsPalette.dark; pal.emphasisGlow = LyricsColor(0.2,0.8,0.6); config.appearance.palette = pal
        let layout = TextLayoutEngine().group(PreparedGroup(source:.init(main:line),main:line,background:nil),width:760,config:config,dynamic:true,hasDuet:false).main
        let layers = LineLayers(layout,cache:GlyphCache(),scale:2,config:config,previous:nil,now:0)
        layers.update(now:1,media:1,floatTime:1,active:true,alpha:1,background:false,config:config,seek:true)
        let glyph = try! XCTUnwrap(layers.words.first?.glyphs.first)
        let names = glyph.glow.filters?.compactMap { ($0 as? CIFilter)?.name } ?? []
        XCTAssertTrue(names.contains("CIColorMonochrome"))
        XCTAssertTrue(names.contains("CIGaussianBlur"))
        XCTAssertNil(glyph.glow.mask)
        XCTAssertEqual((glyph.glow.compositingFilter as? CIFilter)?.name, "CIAdditionCompositing")
    }
    #endif

    func testGroupLayersTeardownAndUnbakeBlurReleasesResources() throws {
        let word = LyricWord(sourceID: "w", text: "Testing", range: .init(0, 3))
        let line = LyricLine(sourceID: "l", range: .init(0, 3), words: [word], isWordTimed: true)
        let config = LyricsConfiguration()
        let groupLayout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 760,
            config: config,
            dynamic: true,
            hasDuet: false
        )
        let group = GroupLayers(
            index: 0,
            layout: groupLayout,
            initialY: 0,
            cache: GlyphCache(),
            scale: 2,
            config: config,
            now: 0
        )
        XCTAssertFalse(group.root.sublayers?.isEmpty ?? true)
        group.teardown()
        XCTAssertNil(group.root.contents)
        #if os(macOS)
        XCTAssertNil(group.root.filters)
        XCTAssertNil(group.root.compositingFilter)
        XCTAssertNil(group.blurFilter)
        #endif
        XCTAssertTrue(group.root.sublayers?.isEmpty ?? true)
        XCTAssertFalse(group.isBlurBaked)
    }

    @MainActor
    func testGroupLayersBakesBlurAsynchronouslyAndCanUnbakeIt() async throws {
        let word = LyricWord(sourceID: "w", text: "Testing", range: .init(0, 3))
        let line = LyricLine(sourceID: "l", range: .init(0, 3), words: [word], isWordTimed: true)
        let config = LyricsConfiguration()
        let groupLayout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 320,
            config: config,
            dynamic: true,
            hasDuet: false
        )
        let group = GroupLayers(
            index: 0,
            layout: groupLayout,
            initialY: 0,
            cache: GlyphCache(),
            scale: 2,
            config: config,
            now: 0
        )
        group.root.bounds = CGRect(x: 0, y: 0, width: 320, height: groupLayout.expandedHeight)
        group.main.ensureContent(cache: GlyphCache(), scale: 2, config: config, now: 0)

        #if os(macOS)
        let context = CIContext(options: [.cacheIntermediates: false])
        XCTAssertTrue(group.bakeBlur(radius: 3, scale: 2, context: context))
        #elseif os(iOS)
        XCTAssertTrue(group.bakeBlur(radius: 3, scale: 2))
        #endif
        XCTAssertTrue(group.isBlurBakePending)
        XCTAssertFalse(group.isBlurBaked)
        XCTAssertNil(group.root.contents)

        // Cancellation invalidates the in-flight result; a replacement request
        // must remain pending even if the old worker finishes first.
        group.unbakeBlur()
        XCTAssertFalse(group.isBlurBakePending)
        XCTAssertFalse(group.isBlurBaked)
        XCTAssertNil(group.root.contents)
        group.root.backgroundColor = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        #if os(macOS)
        XCTAssertTrue(group.bakeBlur(radius: 3, scale: 2, context: context))
        #elseif os(iOS)
        XCTAssertTrue(group.bakeBlur(radius: 3, scale: 2))
        #endif
        XCTAssertTrue(group.isBlurBakePending)

        // The first blur in a process compiles GPU kernels, which can take
        // seconds on a simulator.
        let deadline = Date().addingTimeInterval(15)
        while group.isBlurBakePending && Date() < deadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertFalse(group.isBlurBakePending, "The background bake did not finish in time")
        XCTAssertTrue(group.isBlurBaked)
        let contents = try XCTUnwrap(group.root.contents)
        let cfContents = contents as CFTypeRef
        XCTAssertEqual(CFGetTypeID(cfContents), CGImage.typeID)
        let image = unsafeBitCast(cfContents, to: CGImage.self)
        let center = try XCTUnwrap(pixelComponents(of: image, x: image.width / 2, y: image.height / 2))
        XCTAssertGreaterThan(center.red, 0.8)
        XCTAssertLessThan(center.green, 0.2)

        group.unbakeBlur()
        XCTAssertFalse(group.isBlurBaked)
        XCTAssertNil(group.root.contents)
        group.teardown()
    }

    @MainActor
    func testLyricsViewPruneTransientCachesAndLifecycleTeardown() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='3s'><span begin='0s' end='3s'>One</span></p><p begin='3s' end='6s'><span begin='3s' end='6s'>Two</span></p></div></body></tt>".utf8)
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
        try view.load(ttml: data, playing: true, hostTime: 0)
        _ = view.render(at: 1.0)
        view.pruneTransientCaches()
        view.releaseRenderingResources()
        XCTAssertFalse(view.isDisplayUpdateRunning)
    }

    @MainActor
    func testHeightOnlyResizeDoesNotReflowText() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='3s'>First lyric line</p><p begin='3s' end='6s'>Second lyric line</p><p begin='6s' end='9s'>Third lyric line</p></div></body></tt>".utf8)
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 393, height: 600))
        view.automaticDisplayUpdates = false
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

    #if os(iOS)
    @MainActor
    func testProgressiveBlurLadderAnimatesIntermediateStages() async throws {
        let word = LyricWord(sourceID: "w", text: "Blur ramp", range: .init(0, 3))
        let line = LyricLine(sourceID: "l", range: .init(0, 3), words: [word], isWordTimed: true)
        let config = LyricsConfiguration()
        let groupLayout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 320,
            config: config,
            dynamic: true,
            hasDuet: false
        )
        let group = GroupLayers(
            index: 0, layout: groupLayout, initialY: 0,
            cache: GlyphCache(), scale: 2, config: config, now: 0
        )
        group.root.bounds = CGRect(x: 0, y: 0, width: 320, height: groupLayout.expandedHeight)
        group.main.ensureContent(cache: GlyphCache(), scale: 2, config: config, now: 0)
        group.updateBlurPresentation(radius: 3.0, now: 0)
        XCTAssertTrue(group.bakeBlur(radius: 3.0, scale: 2, animateRevealDuration: 0.4, now: 0))
        let deadline = Date().addingTimeInterval(15)
        while group.isBlurBakePending && Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertFalse(group.isBlurBakePending, "The background bake did not finish in time")
        XCTAssertTrue(group.hasBlurLadder)
        // Midway through reveal: progressive overlay layer must be active.
        group.updateBlurPresentation(radius: 3.0, now: 0.15)
        XCTAssertFalse(group.blurOverlay.isHidden)
        XCTAssertTrue(group.isBlurBaked)
        // After reveal completes: settled directly on root.contents.
        group.updateBlurPresentation(radius: 3.0, now: 0.5)
        XCTAssertTrue(group.blurOverlay.isHidden)
        XCTAssertNotNil(group.root.contents)
        group.teardown()
    }
    #endif

    @MainActor
    func testTapHighlightDefaultAndLongPressSuppressesBuiltInMenu() {
        let config = LyricsConfiguration()
        #if os(iOS)
        XCTAssertTrue(config.resolvedTapHighlight)
        #else
        XCTAssertFalse(config.resolvedTapHighlight)
        #endif
        XCTAssertEqual(config.behavior.interaction.browseResumeDelay ?? -1, 4.0, accuracy: 0.001)
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 393, height: 700))
        view.automaticDisplayUpdates = false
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
    func testSetRasterizedAppliesDisplayScaleFromInitialNaN() {
        let word = LyricWord(sourceID: "w", text: "Crisp", range: .init(0, 3))
        let line = LyricLine(sourceID: "l", range: .init(0, 3), words: [word], isWordTimed: true)
        let config = LyricsConfiguration()
        let groupLayout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 320, config: config, dynamic: true, hasDuet: false
        )
        let group = GroupLayers(
            index: 0, layout: groupLayout, initialY: 0,
            cache: GlyphCache(), scale: 3, config: config, now: 0
        )
        group.setRasterized(true, scale: 3)
        XCTAssertTrue(group.root.shouldRasterize)
        XCTAssertEqual(group.root.rasterizationScale, 3, accuracy: 0.001)
        group.teardown()
    }

    #if os(macOS)
    @MainActor
    func testMacOSBlurredRowsNeverEnableLayerRasterizationAndBakeOffMainDuringPlayback() async throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml'><body><div>
          <p begin='0s' end='6s'><span begin='0s' end='6s'>First line playing</span></p>
          <p begin='6s' end='12s'><span begin='6s' end='12s'>Second line settled blurred</span></p>
          <p begin='12s' end='18s'><span begin='12s' end='18s'>Third line settled blurred</span></p>
        </div></body></tt>
        """.utf8)
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 720, height: 600))
        view.automaticDisplayUpdates = false
        view.configuration.effects.isBlurEnabled = true
        view.configuration.effects.bakesSettledBlur = false
        view.configuration.performance.renderScale = 0.5
        try view.load(ttml: data, time: 1.0, playing: true, hostTime: 0)
        // Settle springs and blur transitions during live playback with baking disabled.
        for step in 0..<180 {
            _ = view.render(at: Double(step) * (1.0 / 60.0))
        }
        let liveFrame = view.render(at: 3.0)
        let blurredIndices = Set(liveFrame.groups.filter { $0.blur > 0.01 }.map(\.index))
        XCTAssertFalse(blurredIndices.isEmpty)
        let rasterizedWhileBlurred = Set(view.rasterizedGroupIndices).intersection(blurredIndices)
        XCTAssertTrue(
            rasterizedWhileBlurred.isEmpty,
            "Blurred macOS rows must never enable CALayer.shouldRasterize (causes -1/rasterizationScale pixel shift), got \(rasterizedWhileBlurred)"
        )

        // With bakesSettledBlur enabled, settled inactive rows bake off-main-thread
        // even while playing, removing live WindowServer CIGaussianBlur work.
        view.configuration.effects.bakesSettledBlur = true
        let deadline = Date().addingTimeInterval(5)
        var t = 3.02
        while view.blurBakedGroupIndices.isEmpty && Date() < deadline {
            _ = view.render(at: t)
            t += 1.0 / 60.0
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertFalse(view.blurBakedGroupIndices.isEmpty, "Settled blurred rows should bake during macOS playback")
        XCTAssertTrue(
            Set(view.rasterizedGroupIndices).intersection(blurredIndices).isEmpty,
            "Baked blurred rows must stay unrasterized"
        )
        view.releaseRenderingResources()
    }

    @MainActor
    func testMacOSBakeBlurDoesNotDoubleApplyRootOpacity() async throws {
        let word = LyricWord(sourceID: "w", text: "Opacity", range: .init(0, 3))
        let line = LyricLine(sourceID: "l", range: .init(0, 3), words: [word], isWordTimed: true)
        let config = LyricsConfiguration()
        let groupLayout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 320, config: config, dynamic: true, hasDuet: false
        )
        let context = CIContext(options: [.cacheIntermediates: false])
        func bakePeakRed(rootOpacity: Float) async throws -> Double {
            let group = GroupLayers(
                index: 0, layout: groupLayout, initialY: 0,
                cache: GlyphCache(), scale: 2, config: config, now: 0
            )
            defer { group.teardown() }
            group.root.bounds = CGRect(x: 0, y: 0, width: 320, height: groupLayout.expandedHeight)
            group.root.backgroundColor = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
            group.root.opacity = rootOpacity
            group.main.ensureContent(cache: GlyphCache(), scale: 2, config: config, now: 0)
            XCTAssertTrue(group.bakeBlur(radius: 2, scale: 2, context: context))
            let deadline = Date().addingTimeInterval(10)
            while group.isBlurBakePending && Date() < deadline {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            XCTAssertTrue(group.isBlurBaked)
            let image = unsafeBitCast(try XCTUnwrap(group.root.contents) as CFTypeRef, to: CGImage.self)
            return try XCTUnwrap(pixelComponents(of: image, x: image.width / 2, y: image.height / 2)).red
        }
        let fullOpacityRed = try await bakePeakRed(rootOpacity: 1.0)
        let halfOpacityRed = try await bakePeakRed(rootOpacity: 0.5)
        XCTAssertEqual(halfOpacityRed, fullOpacityRed, accuracy: 0.05, "Baked bitmap must be snapshotted at opacity 1.0 so root.opacity is applied once")
    }

    @MainActor
    func testMacOSScaledAncestorIsolatesContentLayerAndLeavesUnitScaleUntouched() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='5s'>First</p><p begin='5s' end='10s'>Second</p></div></body></tt>".utf8)
        let rootLayer = CALayer()
        rootLayer.bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
        let scaledParent = CALayer()
        scaledParent.bounds = CGRect(x: 0, y: 0, width: 760, height: 600)
        scaledParent.transform = CATransform3DMakeScale(0.78, 0.78, 1)
        rootLayer.addSublayer(scaledParent)

        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 600))
        view.automaticDisplayUpdates = false
        try view.load(ttml: data, time: 0.5, playing: false, hostTime: 0)

        // Unscaled (1:1) host leaves content isolation off.
        _ = view.render(at: 0.5)
        XCTAssertFalse(view.isContentScaledFilterIsolationActive)

        // Attach under a 0.78x scaled ancestor (like SwiftUI `.scaleEffect`).
        scaledParent.addSublayer(view.layer!)
        _ = view.render(at: 0.6)
        XCTAssertTrue(view.isContentScaledFilterIsolationActive)
        XCTAssertTrue(view.rasterizedGroupIndices.isEmpty)

        // Restore to 1:1 scale -> isolation turns cleanly back off.
        scaledParent.transform = CATransform3DIdentity
        _ = view.render(at: 0.7)
        XCTAssertFalse(view.isContentScaledFilterIsolationActive)
        view.layer?.removeFromSuperlayer()
        view.releaseRenderingResources()
    }
    #endif

    @MainActor
    func testBrowsingKeepsBlurClearedUntilFourSecondAutoReturn() throws {
        let data = Data("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='10s'>Line one</p><p begin='10s' end='20s'>Line two</p><p begin='20s' end='30s'>Line three</p></div></body></tt>".utf8)
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 393, height: 700))
        view.automaticDisplayUpdates = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml: data, time: 1, playing: true, hostTime: 0)
        _ = view.render(at: 1.0)
        // User scrolls and lifts finger at t=2.0.
        view.scroll(by: 120, hostTime: 2.0)
        _ = view.render(at: 2.0)
        view.setPointerInside(false, hostTime: 2.0)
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

    #if os(iOS)
    @MainActor
    func testTieredBlurDepthMatchesSignedDistanceFromFocus() throws {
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
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 393, height: 760))
        view.automaticDisplayUpdates = false
        view.configuration.behavior.timing.isLeadInEnabled = false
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
        XCTAssertEqual(prev, next2, accuracy: 0.001)
        XCTAssertEqual(next3, 4.0, accuracy: 0.001)
    }

    @MainActor
    func testBlurLayersFollowMainScaleWithoutMismatch() async throws {
        let word = LyricWord(sourceID: "w", text: "Aligned blur", range: .init(0, 3))
        let line = LyricLine(sourceID: "l", range: .init(0, 3), words: [word], isWordTimed: true)
        let config = LyricsConfiguration()
        let groupLayout = TextLayoutEngine().group(
            PreparedGroup(source: .init(main: line), main: line, background: nil),
            width: 320,
            config: config,
            dynamic: true,
            hasDuet: false
        )
        let group = GroupLayers(
            index: 0, layout: groupLayout, initialY: 0,
            cache: GlyphCache(), scale: 2, config: config, now: 0
        )
        let bounds = CGRect(x: 0, y: 0, width: 320, height: groupLayout.expandedHeight)
        group.setPresentation(position: .zero, opacity: 1, bounds: bounds, hidden: false, hoverFrame: .zero, hoverHidden: true)
        group.main.ensureContent(cache: GlyphCache(), scale: 2, config: config, now: 0)
        let anchorInRoot = CGPoint(x: 32, y: bounds.height / 2)
        group.main.setPresentation(anchor: CGPoint(x: 0, y: 0.5), position: anchorInRoot, scale: 0.97)
        group.setBlurScalePresentation(anchorInRoot: anchorInRoot, scale: 0.97)
        group.updateBlurPresentation(radius: 3.0, now: 0)
        XCTAssertTrue(group.bakeBlur(radius: 3.0, scale: 1.0))
        let deadline = Date().addingTimeInterval(15)
        while group.isBlurBakePending && Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertFalse(group.isBlurBakePending, "The background bake did not finish in time")
        XCTAssertTrue(group.isBlurBaked)
        // At 0.97 scale, settled blur renders on `blurBack` with the exact same
        // anchor and scale transform as `main.root` instead of unscaled `root.contents`.
        XCTAssertNil(group.root.contents)
        XCTAssertFalse(group.blurBack.isHidden)
        XCTAssertEqual(group.blurBack.transform.m11, 0.97, accuracy: 0.0005)
        XCTAssertEqual(group.blurBack.position.x, anchorInRoot.x, accuracy: 0.5)
        XCTAssertEqual(group.blurBack.position.y, anchorInRoot.y, accuracy: 0.5)
        // Scaling back to 1.0 updates the existing blur layers with zero re-bake.
        group.setBlurScalePresentation(anchorInRoot: anchorInRoot, scale: 1.0)
        group.updateBlurPresentation(radius: 3.0, now: 0.1)
        XCTAssertEqual(group.blurBack.transform.m11, 1.0, accuracy: 0.0005)
        XCTAssertNotNil(group.root.contents)
        group.teardown()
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
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 393, height: 760))
        view.automaticDisplayUpdates = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.effects.maxBlurRadius = 4.0
        view.configuration.effects.blurTransition = 0.40
        try view.load(ttml: data, time: 0.5, playing: true, hostTime: 0)
        // Advance until row 1 (+1 from row 0) is baked at medium blur.
        var host = 0.0
        for _ in 0..<180 {
            host += 1.0 / 60.0
            _ = view.render(at: host)
            let waitUntil = Date().addingTimeInterval(2.0)
            while view.hasPendingBlurBake && Date() < waitUntil {
                RunLoop.main.run(until: Date().addingTimeInterval(0.005))
            }
            if view.blurBakedGroupIndices.contains(1) && host >= 2.8 { break }
        }
        XCTAssertTrue(view.blurBakedGroupIndices.contains(1), "Row 1 should be baked before becoming active")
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
        // After the ~180ms de-blur ramp completes, row 1 is completely crisp.
        let settledActive = view.render(at: host + 0.30)
        XCTAssertEqual(settledActive.groups[1].blur, 0, accuracy: 0.01)
        view.releaseRenderingResources()
    }

    @MainActor
    func testExitingRowReusesWarmBlurLadderImmediatelyUponLeavingFocus() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml'><body><div>
        <p begin='0s' end='4s'><span begin='0s' end='4s'>First line</span></p>
        <p begin='4s' end='8s'><span begin='4s' end='8s'>Second line</span></p>
        <p begin='8s' end='12s'><span begin='8s' end='12s'>Third line</span></p>
        </div></body></tt>
        """.utf8)
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 393, height: 760))
        view.automaticDisplayUpdates = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.effects.maxBlurRadius = 4.0
        view.configuration.effects.blurTransition = 0.40
        try view.load(ttml: data, time: 0.5, playing: true, hostTime: 0)
        var host = 0.0
        // Let row 1 bake while it is upcoming (+1).
        for _ in 0..<180 {
            host += 1.0 / 60.0
            _ = view.render(at: host)
            let waitUntil = Date().addingTimeInterval(2.0)
            while view.hasPendingBlurBake && Date() < waitUntil {
                RunLoop.main.run(until: Date().addingTimeInterval(0.005))
            }
            if view.blurBakedGroupIndices.contains(1) && host >= 2.8 { break }
        }
        XCTAssertTrue(view.blurBakedGroupIndices.contains(1))
        // Play through row 1 (media 4s -> 8s -> host 3.5s -> 7.5s).
        while host < 7.55 {
            host += 1.0 / 60.0
            _ = view.render(at: host)
        }
        // Within 80ms after row 1 exits focus, it must already be showing
        // progressive blur from its retained ladder instead of waiting ~0.7s.
        let exiting = view.render(at: host + 0.08)
        XCTAssertFalse(exiting.groups[1].active)
        XCTAssertGreaterThan(exiting.groups[1].blur, 0.2)
        XCTAssertTrue(view.blurBakedGroupIndices.contains(1), "Exiting row should reuse its warm blur ladder immediately")
        view.releaseRenderingResources()
    }
    #endif

    @MainActor
    func testFocusInterludeSlotPromotesMidSongInterludeToActiveAnchor() throws {
        let data = Data("""
        <tt xmlns='http://www.w3.org/ns/ttml'><body><div>
        <p begin='0s' end='2s'>First long lyric line that completes before the instrumental break</p>
        <p begin='9s' end='12s'>Next line after interlude</p>
        </div></body></tt>
        """.utf8)
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 393, height: 700))
        view.automaticDisplayUpdates = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.behavior.timing.preservesCompletedParallelHighlight = false
        view.configuration.motion.isSpringEnabled = false
        view.configuration.effects.isBlurEnabled = false
        view.configuration.layout.focusAnchor = .top
        view.configuration.layout.focusPosition = 0.075
        view.configuration.layout.focusOffset = 0
        view.configuration.motion.focusesInterludeSlot = true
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
        XCTAssertLessThan(inGap.groups[1].y, playing.groups[1].y - 1)
        let markerHeight = view.configuration.resolvedFontSize(for: view.bounds.width)
        let markerMargin = markerHeight * 0.4
        XCTAssertEqual(dots.y, alignY + markerMargin + markerHeight / 2, accuracy: 0.5)
        XCTAssertEqual(inGap.groups[1].y, alignY + markerHeight + markerMargin * 2, accuracy: 0.5)

        // During the 0.25 s window after `interlude.range.end` (media = 8.75..9.0)
        // and before row 1 starts singing, row 0 must NOT drop back down and
        // row 1 must move strictly upward into `alignY`.
        let postGapBeforeLine1 = view.render(at: 8.35) // media = 8.85s
        XCTAssertNil(postGapBeforeLine1.interlude)
        XCTAssertEqual(postGapBeforeLine1.groups[0].y, inGap.groups[0].y, accuracy: 0.5)
        XCTAssertEqual(postGapBeforeLine1.groups[1].y, alignY, accuracy: 0.5)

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
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 420, height: 700))
        view.automaticDisplayUpdates = false
        view.configuration.behavior.timing.isLeadInEnabled = false
        view.configuration.behavior.timing.preservesCompletedParallelHighlight = false
        view.configuration.motion.isSpringEnabled = false
        view.configuration.effects.isBlurEnabled = false
        view.configuration.layout.focusAnchor = .center
        view.configuration.layout.focusPosition = 0.27
        view.configuration.layout.focusOffset = 0
        view.configuration.motion.focusesInterludeSlot = true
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
        // and row 1 moves upward (never pushed down).
        let inGap = view.render(at: 10.0) // media = 10.5s
        let midDots = try XCTUnwrap(inGap.interlude)
        XCTAssertEqual(midDots.y, alignY, accuracy: 0.5)
        XCTAssertLessThan(inGap.groups[0].y, playing.groups[0].y - 20)
        XCTAssertLessThan(inGap.groups[1].y, playing.groups[1].y)

        // Exit interlude into the 0.25 s handoff window before row 1 starts:
        // row 0 stays up (no downward bounce) and row 1 centers at `alignY`.
        let postGap = view.render(at: 14.35) // media = 14.85s
        XCTAssertNil(postGap.interlude)
        XCTAssertLessThanOrEqual(postGap.groups[0].y, inGap.groups[0].y + 0.5)
        XCTAssertEqual(postGap.groups[1].y + postGap.groups[1].height / 2, alignY, accuracy: 0.5)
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
        let mainWindow = LineLayers(windowLayout, cache: GlyphCache(), scale: 2, config: windowConfig, previous: nil, now: 0)
        let bgWindow = LineLayers(windowLayout, cache: GlyphCache(), scale: 2, config: windowConfig, previous: nil, now: 0)
        mainWindow.update(now: 0, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: false, config: windowConfig, seek: true)
        bgWindow.update(now: 0, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: true, config: windowConfig, seek: true)
        let mainGlyph = try XCTUnwrap(mainWindow.words.first?.glyphs.first)
        let bgGlyph = try XCTUnwrap(bgWindow.words.first?.glyphs.first)
        let mainLitAlpha = mainGlyph.highlightOpacity + mainGlyph.baseOpacity * (1 - mainGlyph.highlightOpacity)
        let bgLitAlpha = bgGlyph.highlightOpacity + bgGlyph.baseOpacity * (1 - bgGlyph.highlightOpacity)
        XCTAssertEqual(mainLitAlpha, 1.0, accuracy: 0.001)
        XCTAssertEqual(bgLitAlpha, LyricsPalette.dark.backgroundKaraokeOpacity, accuracy: 0.001)

        // Opaque surface (macOS fullscreen / custom skins).
        var opaqueConfig = LyricsConfiguration()
        opaqueConfig.appearance.compositing.isOpaqueSurface = true
        let opaqueLayout = TextLayoutEngine().group(prepared, width: 420, config: opaqueConfig, dynamic: true, hasDuet: false).main
        let bgOpaque = LineLayers(opaqueLayout, cache: GlyphCache(), scale: 2, config: opaqueConfig, previous: nil, now: 0)
        bgOpaque.update(now: 0, media: 0.5, floatTime: 0.5, active: true, alpha: 1, background: true, config: opaqueConfig, seek: true)
        let bgOpaqueGlyph = try XCTUnwrap(bgOpaque.words.first?.glyphs.first)
        XCTAssertEqual(bgOpaqueGlyph.highlightOpacity, LyricsPalette.dark.backgroundKaraokeOpacity, accuracy: 0.001)
    }
}
