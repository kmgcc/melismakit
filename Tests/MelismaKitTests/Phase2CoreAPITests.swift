import SwiftUI
import XCTest
@testable import MelismaKit

/// Phase 2 verification tests for 1.0 configuration ergonomics, Codable round-trip,
/// runtime ID stability, SwiftUI controller/player zero-redraw guarantees, and Reduce Motion.
final class Phase2CoreAPITests: XCTestCase {
    func testLegacyTimingDefaultsToYieldingAndSwitchInvalidatesTimeline() throws {
        let original = LyricsConfiguration()
        let data = try JSONEncoder().encode(original.behavior.timing)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old.removeValue(forKey: "backgroundYieldsToNextLine")
        let decoded = try JSONDecoder().decode(LyricsConfiguration.TimingBehavior.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertTrue(decoded.backgroundYieldsToNextLine)
        var changed = original
        changed.behavior.timing.backgroundYieldsToNextLine = false
        XCTAssertTrue(changed.diff(from: original).contains(.timeline))
    }

    func testPreDelayPresetPreservesExistingSettings() throws {
        var original = LyricsConfiguration()
        original.motion.exitFade = 0.52
        original.effects.glowRadiusScale = 2
        let encoded = try JSONEncoder().encode(original)
        var preset = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var motion = try XCTUnwrap(preset["motion"] as? [String: Any])
        motion.removeValue(forKey: "compactsInterludeSlot")
        motion.removeValue(forKey: "exitFadeDelay")
        motion.removeValue(forKey: "exitBlurDelay")
        motion["exitFadeLead"] = 0.32
        preset["motion"] = motion
        var effects = try XCTUnwrap(preset["effects"] as? [String: Any])
        for field in ["blurRowStep", "glowSourceRadius", "glowReach", "glowExposure", "glowTransition", "glowFalloff", "isInactiveRowScaleEnabled", "inactiveRowScale"] {
            effects.removeValue(forKey: field)
        }
        preset["effects"] = effects

        let data = try JSONSerialization.data(withJSONObject: preset)
        let decoded = try JSONDecoder().decode(LyricsConfiguration.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func testLegacyGlowPresetCarriesTheExposureAndRelativeHazeForward() throws {
        let defaults = LyricsConfiguration.Effects()
        let encoded = try JSONEncoder().encode(defaults)
        var effects = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        for field in ["inactiveRowScale", "glowSourceRadius", "glowReach", "glowExposure"] {
            effects.removeValue(forKey: field)
        }
        effects["glowIntensity"] = 2.0
        effects["glowHaze"] = 0.0

        let data = try JSONSerialization.data(withJSONObject: effects)
        let decoded = try JSONDecoder().decode(LyricsConfiguration.Effects.self, from: data)
        XCTAssertEqual(decoded.glowExposure, 2.5, accuracy: 0.0001)
        XCTAssertEqual(decoded.glowReach, 54 * (1.5 / 2.62), accuracy: 0.0001)
        XCTAssertLessThan(decoded.glowSourceRadius, defaults.glowSourceRadius)
        XCTAssertEqual(decoded.inactiveRowScale, defaults.inactiveRowScale)
    }

    func testLinkedGlowDefaultsAndSpread() throws {
        var config = LyricsConfiguration()
        XCTAssertEqual(config.resolvedGlowExposure, 5)
        XCTAssertEqual(config.resolvedGlowSourceRadius, 0.5)
        XCTAssertEqual(config.resolvedGlowReach, 120)
        XCTAssertEqual(config.resolvedGlowTransition, 3)
        XCTAssertEqual(config.resolvedGlowFalloff, 2.6)
        let encoded = try JSONEncoder().encode(config.effects)
        var preset = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(Set(preset.keys.filter { $0.hasPrefix("glow") }), ["glowExposure", "glowRadiusScale"])
        preset["glowReach"] = 150
        let migrated = try JSONDecoder().decode(LyricsConfiguration.Effects.self, from: JSONSerialization.data(withJSONObject: preset))
        XCTAssertEqual(migrated.glowReach, 150)
        var previous = 0.0
        for step in 1...60 {
            config.effects.glowRadiusScale = Double(step) / 20
            let intensity = config.glowIntensity(atDistance: 10)
            XCTAssertGreaterThan(intensity, previous)
            XCTAssertEqual(config.glowIntensity(atDistance: 0), 5)
            previous = intensity
        }
        XCTAssertEqual(config.resolvedGlowReach, 200)
        config.effects.glowRadiusScale = .nan
        XCTAssertEqual(config.resolvedGlowRadiusScale, 1)
    }

    func testInactiveRowScaleClampsToShrinkRange() {
        var config = LyricsConfiguration()
        XCTAssertEqual(config.resolvedInactiveRowScale, 0.98)
        XCTAssertTrue(config.effects.isInactiveRowScaleEnabled)

        config.effects.inactiveRowScale = 1.4
        XCTAssertEqual(config.resolvedInactiveRowScale, 1.0)
        config.effects.inactiveRowScale = 0.2
        XCTAssertEqual(config.resolvedInactiveRowScale, 0.80)
    }

    func testConfigurationCodableRoundTripCoversAllGroups() throws {
        var config = LyricsConfiguration()
        config.typography.fontFamily = "Inter"
        config.typography.cjkFontFamily = "Noto Sans CJK SC"
        config.typography.fontSize = 42
        config.typography.fontWeight = .css(650)
        config.typography.secondaryFontFamily = "SF Pro"
        config.typography.secondaryFontSize = 22
        config.typography.secondaryFontWeight = .medium

        config.layout.focusPosition = 0.28
        config.layout.focusAnchor = .top
        config.layout.focusOffset = 12
        config.layout.horizontalPadding = 24
        config.layout.lineWrapping = .balanced
        config.layout.hidesPassedLines = true
        config.layout.alwaysPostpositionsBackground = true
        config.layout.interludeDotScale = 1.6

        config.appearance.palette = .light
        config.appearance.backdropColor = LyricsColor(0.1, 0.2, 0.3, alpha: 0.9, displayP3: true)
        config.appearance.contentOpacity = 0.92
        config.appearance.inactiveRowOpacity = 0.75
        config.appearance.compositing = LyricsCompositing(
            renderPass: .highlight,
            isOpaqueSurface: true,
            surfaceBlendMode: .plusLighter,
            channelBlend: LyricsChannelBlend(inactive: .normal, current: .plusLighter, highlight: .plusDarker)
        )

        config.motion.isSpringEnabled = true
        config.motion.springDuration = 0.6
        config.motion.springBounce = 0.45
        config.motion.dynamicSpringDuration = false
        config.motion.customPositionSpring = SpringParameters(mass: 1.2, damping: 18, stiffness: 110, isSoft: false)
        config.motion.clickStagger = 0.04
        config.motion.backgroundTransition = 0.4
        config.motion.focusesInterludeSlot = false
        config.motion.compactsInterludeSlot = true
        config.motion.exitFade = 0.32
        config.motion.catchUpMinimum = 0.14
        config.motion.catchUpMaximum = 0.35

        config.effects.highlightMode = .discrete
        config.effects.wordFadeWidth = 0.7
        config.effects.forcesLineTiming = true
        config.effects.isBlurEnabled = false
        config.effects.blurRadius = 3.0
        config.effects.maxBlurRadius = 6.0
        config.effects.blurTransition = 0.5
        config.effects.bakesSettledBlur = false
        config.effects.isInactiveRowScaleEnabled = false
        config.effects.inactiveRowScale = 0.86
        config.effects.isEmphasisEnabled = false
        config.effects.isGlowEnabled = false
        config.effects.glowRadiusScale = 1.5
        config.effects.glowExposure = 0.90

        config.content.showsTranslation = false
        config.content.showsRomanization = false
        config.content.showsRuby = false
        config.content.preferredTranslationLanguage = "ja"
        config.content.preferredRomanizationLanguage = "ja-Latn"
        config.content.obscenityFilter = .partial
        config.content.obscenityMaskCharacter = "•"
        config.content.footerText = "Lyrics by Artist"

        config.behavior.timing.isLeadInEnabled = false
        config.behavior.timing.advanceStrategy = .conservative
        config.behavior.timing.trackOffset = 0.4
        config.behavior.timing.highlightAdvance = 0.15
        config.behavior.timing.seekOffset = -0.2
        config.behavior.timing.leadIn = 0.5
        config.behavior.timing.nearSwitchGap = 0.2
        config.behavior.timing.bridgeShortGap = 1.8
        config.behavior.timing.backgroundYieldsToNextLine = false
        config.behavior.timing.preservesCompletedParallelHighlight = false
        config.behavior.timing.highlightAnticipation = 0.08

        config.behavior.interaction.browseResumeDelay = nil
        config.behavior.interaction.pointerExitDelay = 1.2
        config.behavior.interaction.showsHoverBackground = true
        config.behavior.interaction.showsTapHighlight = true

        config.behavior.outro.autoHide = false
        config.behavior.outro.minimumDuration = 15
        config.behavior.outro.hideDelay = 3
        config.behavior.outro.fadeDuration = 1.2

        config.performance.cacheBudgetBytes = 12 * 1024 * 1024
        config.performance.overscan = 450
        config.performance.renderScale = 0.75
        config.performance.fpsCap = 60

        let encoded = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(LyricsConfiguration.self, from: encoded)
        XCTAssertEqual(decoded, config)
    }

    func testConfigurationClampsInvalidAndNonFiniteInputs() {
        var config = LyricsConfiguration()
        config.typography.fontSize = .nan
        config.typography.fontWeight = .css(9999)
        config.layout.focusPosition = 5.0
        config.layout.horizontalPadding = -20
        config.layout.interludeDotScale = 100
        config.appearance.contentOpacity = -1
        config.motion.springDuration = 0.01
        config.motion.springBounce = 99
        config.effects.blurRadius = -5
        config.effects.maxBlurRadius = 1
        config.behavior.timing.trackOffset = 999
        config.behavior.timing.bridgeShortGap = 99
        config.behavior.outro.fadeDuration = 0.001
        config.performance.cacheBudgetBytes = 10
        config.performance.renderScale = 0.01

        XCTAssertEqual(config.resolvedFontSize(for: 390), 30)
        XCTAssertEqual(config.resolvedFontSize(for: 760), 36)
        XCTAssertEqual(config.resolvedFontSize(for: 1200), 44)
        XCTAssertEqual(config.resolvedFontWeight.resolvedCSSWeight, 900)
        XCTAssertEqual(config.resolvedFocusPosition, 1.0)
        XCTAssertEqual(config.resolvedHorizontalPadding(for: 760), 0)
        XCTAssertEqual(config.resolvedInterludeDotScale, 3.0)
        XCTAssertEqual(config.resolvedContentOpacity, 0)
        XCTAssertEqual(config.resolvedSpringDuration, 0.2)
        XCTAssertEqual(config.resolvedSpringBounce, 3.25)
        XCTAssertEqual(config.resolvedBlurRadius, 0)
        XCTAssertEqual(config.resolvedMaxBlurRadius, 1)
        XCTAssertEqual(config.resolvedTrackOffset, 20)
        XCTAssertEqual(config.resolvedBridgeShortGap, 3.5)
        XCTAssertEqual(config.resolvedOutroFadeDuration, 0.05)
        XCTAssertEqual(config.resolvedCacheBudgetBytes, 512 * 1024)
        XCTAssertEqual(config.resolvedRenderScale, 0.35)
    }

    func testDefaultPaletteAdaptsAutomaticallyToDarkAndLightAppearance() {
        let config = LyricsConfiguration()
        XCTAssertNil(config.appearance.palette)
        XCTAssertEqual(config.resolvedPalette(isDarkAppearance: true), .dark)
        XCTAssertEqual(config.resolvedPalette(isDarkAppearance: false), .light)
        XCTAssertNotEqual(LyricsPalette.dark.mainActive, LyricsPalette.light.mainActive)
    }

    @MainActor
    func testRuntimeIDsAreDeterministicAndDisambiguateDuplicateAndMissingSourceIDs() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: LyricLine(sourceID: "dup", range: .init(0, 2), words: [
                LyricWord(sourceID: "w", text: "One ", range: .init(0, 1)),
                LyricWord(sourceID: "w", text: "Two", range: .init(1, 2)),
            ])),
            LyricGroup(main: LyricLine(sourceID: "dup", range: .init(2, 4), words: [
                LyricWord(sourceID: nil, text: "Three", range: .init(2, 4)),
            ])),
            LyricGroup(main: LyricLine(sourceID: nil, range: .init(4, 6), words: [
                LyricWord(sourceID: nil, text: "Four", range: .init(4, 6)),
            ])),
        ])

        let viewA = LyricsView(frame: CGRect(x: 0, y: 0, width: 600, height: 600))
        viewA.automaticDisplayUpdates = false
        viewA.install(document: doc, hostTime: 0)

        let viewB = LyricsView(frame: CGRect(x: 0, y: 0, width: 600, height: 600))
        viewB.automaticDisplayUpdates = false
        viewB.install(document: doc, hostTime: 0)

        // Identical installs yield identical runtime IDs.
        XCTAssertEqual(viewA.preparedRuntimeLineIDs, viewB.preparedRuntimeLineIDs)
        XCTAssertEqual(viewA.preparedRuntimeWordIDs, viewB.preparedRuntimeWordIDs)
        // Duplicate and missing sourceIDs remain strictly unique.
        XCTAssertEqual(Set(viewA.preparedRuntimeLineIDs).count, 3)
        XCTAssertEqual(Set(viewA.preparedRuntimeWordIDs[0]).count, 2)
    }

    @MainActor
    func testReduceMotionDisablesSpringBounceAndVerticalFloat() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: LyricLine(range: .init(0, 4), words: [
                LyricWord(text: "Soooo", range: .init(0, 4)),
            ], isWordTimed: true)),
            LyricGroup(main: LyricLine(range: .init(4, 8), words: [
                LyricWord(text: "Next", range: .init(4, 8)),
            ], isWordTimed: true)),
        ])

        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 760, height: 720))
        view.automaticDisplayUpdates = false
        view.reduceMotionOverride = true
        view.install(document: doc, time: 0, playing: true, hostTime: 0)

        let f0 = view.render(at: 0)
        // Under Reduce Motion, load entry animation is skipped and inactive scale stays 1.0.
        XCTAssertEqual(f0.groups[0].scale, 1.0, accuracy: 0.0001)
        XCTAssertEqual(f0.groups[1].scale, 1.0, accuracy: 0.0001)
        XCTAssertLessThan(f0.groups[0].y, 720)

        // Interlude breathing stays steady at scale 0.7 under Reduce Motion.
        let steady = interludeSample(elapsed: 1.5, duration: 6.0, reduceMotion: true)
        XCTAssertEqual(steady.scale, 0.7, accuracy: 0.0001)
    }

    @MainActor
    func testPlaybackRateInterpolatesAcrossSamplesSeeksAndReattachment() {
        let controller = LyricsController()
        controller.install(document: LyricsDocument(groups: []), time: 4, playing: true, hostTime: 10)
        controller.synchronize(time: 4, playing: true, rate: 0.5, hostTime: 10)
        let view = LyricsView(frame: .zero)
        view.automaticDisplayUpdates = false
        controller.attach(view)
        func predicted(_ host: Double) -> Double {
            view.synchronize(time: .nan, playing: true, hostTime: host)
        }
        XCTAssertEqual(predicted(10.5), 4.25, accuracy: 0.0001)
        controller.synchronize(time: 4.25, playing: true, rate: 2, hostTime: 10.5)
        XCTAssertEqual(predicted(10.75), 4.75, accuracy: 0.0001)
        controller.synchronize(time: 5.25, playing: true, rate: 2, hostTime: 11)
        XCTAssertEqual(predicted(11.25), 5.75, accuracy: 0.0001)
        controller.synchronize(time: 2, playing: true, rate: 1.25, seek: true, hostTime: 12)
        controller.detach(view)
        controller.attach(view)
        XCTAssertEqual(predicted(12.4), 2.5, accuracy: 0.0001)
        controller.synchronize(time: 2.5, playing: false, rate: 1.25, hostTime: 12.4)
        XCTAssertEqual(predicted(15), 2.5, accuracy: 0.0001)
    }

    @MainActor
    func testLegacyHiddenMainSettingIsIgnored() throws {
        let data = try JSONEncoder().encode(LyricsCompositing())
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy["hidesActiveMainLine"] = true
        let config = try JSONDecoder().decode(LyricsCompositing.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertEqual(config, LyricsCompositing())
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(config), as: UTF8.self).contains("hidesActiveMainLine"))
    }

    @MainActor
    func testLyricsControllerBuffersBeforeAttachAndForwardsZeroRedrawSync() {
        let controller = LyricsController()
        let doc = LyricsDocument(groups: [
            LyricGroup(main: LyricLine(range: .init(0, 5), text: "Buffered line")),
        ])

        // Install before any LyricsView attaches.
        controller.install(document: doc, mediaDuration: 45, time: 2.5, playing: true, hostTime: 10)
        XCTAssertEqual(controller.document, doc)
        XCTAssertEqual(controller.mediaDuration, 45)

        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 600, height: 600))
        view.automaticDisplayUpdates = false
        controller.attach(view)

        XCTAssertEqual(view.document, doc)
        XCTAssertEqual(view.mediaDuration, 45)
        let synced = controller.synchronize(time: 3.0, playing: true, hostTime: 11)
        XCTAssertEqual(synced, 3.0, accuracy: 0.001)

        controller.setMediaDuration(60)
        XCTAssertEqual(view.mediaDuration, 60)

        controller.detach(view)
    }

    func testDeclarativeDocumentFastKeyMatchesSameStorageInO1() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: LyricLine(range: .init(0, 2), text: "Hello")),
            LyricGroup(main: LyricLine(range: .init(2, 4), text: "World")),
        ])
        let copy = doc
        XCTAssertEqual(LyricsDocumentFastKey(doc), LyricsDocumentFastKey(copy))
    }

    @MainActor
    func testSwiftUILyricsPlayerInitializersAndFluentModifiersCompile() {
        let doc = LyricsDocument(groups: [
            LyricGroup(main: LyricLine(range: .init(0, 3), text: "Hello")),
        ])
        let controller = LyricsController()
        let declarative = LyricsPlayer(document: doc, time: 1.0, isPlaying: true, mediaDuration: 30)
            .onLineTap { _ in }
            .onLongPress { _ in }
            .onUserScroll { _ in }
            .onOutroStateChange { _ in }
            .contextMenuItems(copyTitle: "Copy") { _ in [] }
        let controlled = LyricsPlayer(controller: controller, configuration: LyricsConfiguration())
            .onLineTap { _ in }
        XCTAssertNotNil(declarative)
        XCTAssertNotNil(controlled)
    }

    func testDefaultPalettesMatch10TunedDefaults() {
        XCTAssertEqual(LyricsPalette().mainInactive.alpha, 0.36, accuracy: 0.0001)
        XCTAssertEqual(LyricsPalette().secondary.alpha, 0.37, accuracy: 0.0001)
        XCTAssertEqual(LyricsPalette.dark.mainInactive.alpha, 0.36, accuracy: 0.0001)
        XCTAssertEqual(LyricsPalette.dark.secondary.alpha, 0.37, accuracy: 0.0001)
        XCTAssertEqual(LyricsPalette.light.secondary.alpha, LyricsPalette.light.mainInactive.alpha, accuracy: 0.0001)
    }

    @MainActor
    func testMaskCursorNeverMovesBackwardAcrossShortWordAndEarlyExit() throws {
        let ttml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
          <body dur="03:30.000">
            <div>
              <p begin="03:22.810" end="03:23.740" ttm:agent="v1" itunes:key="L69"><span begin="03:22.810" end="03:23.010">Cause</span> <span begin="03:23.010" end="03:23.360">above</span> <span begin="03:23.360" end="03:23.500">the</span> <span begin="03:23.500" end="03:23.740">rain</span></p>
              <p begin="03:23.740" end="03:25.090" ttm:agent="v1" itunes:key="L70"><span begin="03:23.740" end="03:24.150">Above</span> <span begin="03:24.150" end="03:24.210">the</span> <span begin="03:24.210" end="03:25.090">clouds</span></p>
              <p begin="03:25.120" end="03:25.840" ttm:agent="v1" itunes:key="L71"><span begin="03:25.120" end="03:25.180">It</span> <span begin="03:25.180" end="03:25.590">always</span> <span begin="03:25.590" end="03:25.840">bright</span></p>
            </div>
          </body>
        </tt>
        """
        let doc = try TTMLDecoder().decode(Data(ttml.utf8))
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 920, height: 700))
        view.automaticDisplayUpdates = false
        view.configuration = LyricsConfiguration()
        view.install(document: doc, mediaDuration: 210, time: 203.0, playing: true, hostTime: 10.0)

        var started = false
        var previousMask: Double = -.infinity
        var backwardDrop: (t: Double, active: Bool, prev: Double, cur: Double)?
        for step in 0...140 {
            let dt = Double(step) * (1.0 / 60.0)
            let frame = view.render(at: 10.0 + dt)
            let g1 = frame.groups[1]
            if g1.active { started = true }
            guard started else { continue }
            if g1.maskPosition < previousMask - 0.5 {
                backwardDrop = (203.0 + dt, g1.active, previousMask, g1.maskPosition)
                break
            }
            previousMask = max(previousMask, g1.maskPosition)
        }
        XCTAssertNil(backwardDrop, "Mask cursor moved backward: \(String(describing: backwardDrop))")
    }
}
