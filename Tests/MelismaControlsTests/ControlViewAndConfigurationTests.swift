import CoreGraphics
import QuartzCore
import XCTest
@testable import MelismaControls

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

#if canImport(SwiftUI)
import SwiftUI
#endif

@MainActor
final class ControlViewAndConfigurationTests: XCTestCase {
    // MARK: - Metrics & Configuration

    func testControlMetricsPresetsClampingAndScaling() {
        #if os(iOS)
        XCTAssertEqual(ControlMetrics.regular.hitSize, 44)
        XCTAssertEqual(ControlMetrics.regular.playSymbolSize, 22)
        XCTAssertEqual(ControlMetrics.regular.skipSymbolSize, 38)
        XCTAssertEqual(ControlMetrics.regular.spacing, 16)
        #else
        XCTAssertEqual(ControlMetrics.regular.hitSize, 36)
        XCTAssertEqual(ControlMetrics.regular.playSymbolSize, 20)
        XCTAssertEqual(ControlMetrics.regular.skipSymbolSize, 35)
        XCTAssertEqual(ControlMetrics.regular.spacing, 12)
        #endif

        XCTAssertEqual(ControlMetrics.compact.hitSize, 26)
        XCTAssertEqual(ControlMetrics.compact.playSymbolSize, 18)
        XCTAssertEqual(ControlMetrics.compact.skipSymbolSize, 28)
        XCTAssertEqual(ControlMetrics.large.hitSize, 48)
        XCTAssertEqual(ControlMetrics.large.skipSymbolSize, 46)

        var invalid = ControlMetrics(
            hitSize: .nan,
            playSymbolSize: -10,
            skipSymbolSize: .infinity,
            spacing: -5,
            hitSlop: -.infinity
        )
        XCTAssertEqual(invalid.hitSize, ControlMetrics.regular.hitSize)
        XCTAssertEqual(invalid.playSymbolSize, 1)
        XCTAssertEqual(invalid.skipSymbolSize, ControlMetrics.regular.skipSymbolSize)
        XCTAssertEqual(invalid.spacing, 0)
        XCTAssertEqual(invalid.hitSlop, ControlMetrics.regular.hitSlop)

        invalid.hitSize = 0
        invalid.spacing = .nan
        XCTAssertEqual(invalid.hitSize, 1)
        XCTAssertEqual(invalid.spacing, ControlMetrics.regular.spacing)

        let scaledUp = ControlMetrics.compact.scaled(by: 1.5)
        XCTAssertEqual(scaledUp.hitSize, 39, accuracy: 1e-6)
        XCTAssertEqual(scaledUp.playSymbolSize, 27, accuracy: 1e-6)
        XCTAssertEqual(scaledUp.skipSymbolSize, 42, accuracy: 1e-6)
        XCTAssertEqual(scaledUp.spacing, 18, accuracy: 1e-6)
        XCTAssertEqual(scaledUp.hitSlop, 12, accuracy: 1e-6)

        // Small scale factor clamps hitSlop to >= 4 pt.
        let scaledTiny = ControlMetrics.compact.scaled(by: 0.25)
        XCTAssertEqual(scaledTiny.hitSlop, 4, accuracy: 1e-6)
        XCTAssertEqual(ControlMetrics.compact.scaled(by: .nan), ControlMetrics.compact)
    }

    func testMotionConfigurationClamping() {
        let motion = ControlMotionConfiguration(
            playPausePressScale: 0.01,
            skipPressScale: 3.0,
            pressOpacity: .nan,
            symbolHandoffDelay: 1.0,
            actionCommitDelay: -2.0
        )
        XCTAssertEqual(motion.playPausePressScale, 0.2, accuracy: 1e-6)
        XCTAssertEqual(motion.skipPressScale, 1.0, accuracy: 1e-6)
        XCTAssertEqual(motion.pressOpacity, 0.88, accuracy: 1e-6)
        XCTAssertEqual(motion.symbolHandoffDelay, 0.15, accuracy: 1e-6)
        XCTAssertEqual(motion.actionCommitDelay, 0.0, accuracy: 1e-6)
    }

    // MARK: - Dynamic Color & Blend Mode

    func testControlColorDynamicLightDarkAndHighContrastResolution() {
        #if os(macOS)
        let light = NSAppearance(named: .aqua)!
        let dark = NSAppearance(named: .darkAqua)!
        let hcLight = NSAppearance(named: .accessibilityHighContrastAqua)!
        let hcDark = NSAppearance(named: .accessibilityHighContrastDarkAqua)!

        let primaryLight = ControlColor.primary.resolvedCGColor(for: light)
        let primaryDark = ControlColor.primary.resolvedCGColor(for: dark)
        XCTAssertNotEqual(primaryLight, primaryDark)

        // Semantic primary/secondary/tertiary resolve cleanly under normal and high-contrast modes.
        let primaryHC = ControlColor.primary.resolvedCGColor(for: hcLight)
        let secondaryLight = ControlColor.secondary.resolvedCGColor(for: light)
        let secondaryDark = ControlColor.secondary.resolvedCGColor(for: dark)
        let tertiaryLight = ControlColor.tertiary.resolvedCGColor(for: light)
        let tertiaryDark = ControlColor.tertiary.resolvedCGColor(for: dark)
        XCTAssertNotEqual(secondaryLight, secondaryDark)
        XCTAssertNotEqual(tertiaryLight, tertiaryDark)
        XCTAssertGreaterThanOrEqual(primaryHC.alpha, primaryLight.alpha)

        let dynamicProvider = ControlColor(NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? .white : .black
        })
        let dynamicLight = dynamicProvider.resolvedCGColor(for: light)
        let dynamicDark = dynamicProvider.resolvedCGColor(for: dark)
        let dynamicHCLight = dynamicProvider.resolvedCGColor(for: hcLight)
        let dynamicHCDark = dynamicProvider.resolvedCGColor(for: hcDark)
        XCTAssertNotEqual(dynamicLight, dynamicDark)
        XCTAssertEqual(dynamicHCLight, dynamicLight)
        XCTAssertEqual(dynamicHCDark, dynamicDark)

        let pair = ControlColor.dynamic(
            light: .srgb(red: 0.1, green: 0.2, blue: 0.3, alpha: 1),
            dark: .srgb(red: 0.9, green: 0.8, blue: 0.7, alpha: 1)
        )
        let pairLight = pair.resolvedCGColor(for: light)
        let pairDark = pair.resolvedCGColor(for: dark)
        let pairHCDark = pair.resolvedCGColor(for: hcDark)
        XCTAssertEqual(pairLight.components?[0] ?? -1, 0.1, accuracy: 1e-4)
        XCTAssertEqual(pairDark.components?[0] ?? -1, 0.9, accuracy: 1e-4)
        XCTAssertEqual(pairHCDark.components?[0] ?? -1, 0.9, accuracy: 1e-4)

        let p3 = ControlColor.displayP3(red: 0.5, green: 0.25, blue: 0.75, alpha: 0.8)
            .resolvedCGColor(for: light)
        XCTAssertEqual(p3.colorSpace?.name as String?, CGColorSpace.displayP3 as String)
        XCTAssertEqual(p3.alpha, 0.8, accuracy: 1e-4)

        let white = ControlColor.white(0.75, alpha: 0.5).resolvedCGColor(for: light)
        XCTAssertEqual(white.components?[0] ?? -1, 0.75, accuracy: 1e-4)
        XCTAssertEqual(white.alpha, 0.5, accuracy: 1e-4)

        #if canImport(SwiftUI)
        XCTAssertEqual(ControlColor(Color.primary), ControlColor(Color.primary))
        let swiftUILight = ControlColor(Color.primary).resolvedCGColor(for: light)
        let swiftUIDark = ControlColor(Color.primary).resolvedCGColor(for: dark)
        XCTAssertNotEqual(swiftUILight, swiftUIDark)
        #endif
        #endif
    }

    func testBlendModePublicMappingAndDisabledFallback() {
        XCTAssertEqual(ControlBlendMode.allCases.count, 18)
        #if os(macOS)
        XCTAssertNil(ControlBlendMode.normal.publicCoreImageFilterName)
        XCTAssertEqual(ControlBlendMode.plusLighter.publicCoreImageFilterName, "CIAdditionCompositing")
        XCTAssertNil(ControlBlendMode.plusDarker.publicCoreImageFilterName)
        XCTAssertEqual(ControlBlendMode.screen.publicCoreImageFilterName, "CIScreenBlendMode")

        var config = ControlConfiguration.standard
        config.style.blendMode = .plusLighter
        let button = PlayPauseButtonView(isPlaying: false, isEnabled: true, configuration: config)
        XCTAssertNotNil(button.stageLayer.compositingFilter)

        button.isEnabled = false
        XCTAssertNil(button.stageLayer.compositingFilter)
        #endif
    }

    func testIndependentTransportSpringGroups() {
        let defaults = ControlMotionConfiguration.standard
        XCTAssertEqual(ControlMotionConfiguration.tuned(), defaults)
        for delta in [-0.20, 0.20] {
            func shifted(_ spring: ControlSpringParameters) -> ControlSpringParameters {
                .init(duration: spring.duration + delta, bounce: spring.bounce + delta)
            }
            let play = ControlMotionConfiguration.tuned(playPause: shifted(defaults.symbolEnter))
            XCTAssertEqual(play.skipPress ?? play.press, defaults.press)
            XCTAssertEqual(play.skipCancel ?? play.cancel, defaults.cancel)
            XCTAssertEqual(play.skipRelease, defaults.skipRelease)
            XCTAssertEqual(play.skipRelay, defaults.skipRelay)
            XCTAssertEqual(play.symbolExit.bounce, defaults.symbolExit.bounce + delta, accuracy: 1e-6)

            let skip = ControlMotionConfiguration.tuned(skipRelease: shifted(defaults.skipRelease))
            XCTAssertEqual(skip.press, defaults.press)
            XCTAssertEqual(skip.cancel, defaults.cancel)
            XCTAssertEqual(skip.symbolEnter, defaults.symbolEnter)
            XCTAssertEqual(skip.skipRelay, defaults.skipRelay)
            XCTAssertEqual((skip.skipPress ?? skip.press).duration / defaults.press.duration,
                           skip.skipRelease.duration / defaults.skipRelease.duration, accuracy: 1e-6)
            XCTAssertEqual((skip.skipCancel ?? skip.cancel).bounce, defaults.cancel.bounce + delta, accuracy: 1e-6)

            var relay = defaults
            relay.skipRelay = shifted(defaults.skipRelay)
            XCTAssertEqual(ControlMotionConfiguration.tuned(skipRelay: relay.skipRelay), relay)
        }
    }

    func testOptionalPressHighlightFollowsButtonSpringsAndCancellation() throws {
        let play = PlayPauseButtonView(isPlaying: false) {}
        XCTAssertNil(play.support.highlightLayer)
        var config = ControlConfiguration.standard
        config.style.showsPressHighlight = true
        config.motion.reduceMotionBehavior = .ignore
        config.motion.press.duration = 0.27
        config.motion.symbolEnter.duration = 0.54
        play.configuration = config
        let point = CGPoint(x: config.metrics.hitSize / 2, y: config.metrics.hitSize / 2)
        let circle = try XCTUnwrap(play.support.highlightLayer)
        XCTAssertEqual(circle.position, play.stageLayer.position)
        XCTAssertEqual(circle.cornerRadius * 2, circle.bounds.width)
        XCTAssertEqual(circle.bounds.width, config.metrics.hitSize)
        XCTAssertLessThanOrEqual(circle.bounds.width, config.metrics.hitSize + config.metrics.spacing)
        XCTAssertEqual(circle.opacity, 0)
        play.simulatePointerDown(at: point)
        XCTAssertEqual(circle.opacity, 1)
        let press = try XCTUnwrap(circle.animation(forKey: "press.opacity") as? CASpringAnimation)
        XCTAssertEqual(press.duration, ControlSpring(parameters: config.motion.press).coreAnimationSettlingDuration(), accuracy: 0.001)
        play.simulatePointerUp(at: point)
        XCTAssertEqual(circle.opacity, 0)
        let release = try XCTUnwrap(circle.animation(forKey: "press.opacity") as? CASpringAnimation)
        let fade = ControlSpringParameters(duration: config.motion.symbolEnter.duration * 1.65, bounce: 0)
        XCTAssertEqual(release.duration, ControlSpring(parameters: fade).coreAnimationSettlingDuration(), accuracy: 0.001)
        play.simulatePointerDown(at: point)
        play.simulatePointerMoved(to: CGPoint(x: -100, y: -100))
        XCTAssertEqual(circle.opacity, 0)
        play.configuration.style.showsPressHighlight = false
        XCTAssertNil(play.support.highlightLayer)
        XCTAssertNil(circle.superlayer)

        for direction in [SkipDirection.previous, .next] {
            let skip = SkipButtonView(direction: direction, configuration: config) {}
            let highlight = try XCTUnwrap(skip.support.highlightLayer)
            XCTAssertEqual(highlight.bounds, circle.bounds)
            skip.simulatePointerDown(at: point)
            XCTAssertEqual(highlight.opacity, 1)
            skip.simulatePointerUp(at: point)
            XCTAssertEqual(highlight.opacity, 0)
            skip.simulatePointerDown(at: point)
            skip.isEnabled = false
            XCTAssertEqual(highlight.opacity, 0)
            skip.prepareForDismantle()
            XCTAssertNil(highlight.animationKeys())
        }
    }

    // MARK: - PlayPauseButtonView Behavior

    func testPlayPauseButton40msHandoffRapidReversalAndSlopCancel() {
        var motion = ControlMotionConfiguration.standard
        motion.actionCommitDelay = 0
        motion.symbolHandoffDelay = 0.04
        motion.reduceMotionBehavior = .ignore

        var toggleCount = 0
        let config = ControlConfiguration(motion: motion)
        let button = PlayPauseButtonView(isPlaying: false, configuration: config) {
            toggleCount += 1
        }

        #if os(macOS)
        XCTAssertTrue(button.isFlipped)
        #endif
        XCTAssertEqual(button.intrinsicContentSize, CGSize(width: config.metrics.hitSize, height: config.metrics.hitSize))
        XCTAssertEqual(button.playLayer.opacity, 1)
        XCTAssertEqual(button.pauseLayer.opacity, 0)

        // Press and release inside bounds triggers 40ms handoff with fillMode = .backwards.
        let center = CGPoint(x: config.metrics.hitSize / 2, y: config.metrics.hitSize / 2)
        XCTAssertEqual(button.simulatePointerDown(at: center), .beginPress)
        XCTAssertEqual(button.simulatePointerUp(at: center), .commitAction)

        XCTAssertEqual(toggleCount, 1)
        XCTAssertTrue(button.syncState.displayedIsPlaying)
        XCTAssertEqual(button.playLayer.opacity, 0)
        XCTAssertEqual(button.pauseLayer.opacity, 1)

        let enterScaleAnim = button.pauseLayer.animation(forKey: "symbol.scale") as? CASpringAnimation
        XCTAssertNotNil(enterScaleAnim)
        XCTAssertEqual(enterScaleAnim?.fillMode, .backwards)
        XCTAssertGreaterThan(enterScaleAnim?.beginTime ?? 0, 0)

        // The stage takes the press; both glyphs keep their handoff under it.
        XCTAssertEqual(button.simulatePointerDown(at: center), .beginPress)
        let pressAnim = button.stageLayer.animation(forKey: "symbol.scale") as? CASpringAnimation
        XCTAssertNotNil(pressAnim)
        XCTAssertNotEqual(pressAnim?.fillMode, .backwards)
        XCTAssertEqual(button.pauseLayer.animation(forKey: "symbol.scale")?.beginTime, enterScaleAnim?.beginTime)
        XCTAssertEqual(button.playLayer.opacity, 0)

        // Rapid reversal release flips back to play symbol.
        XCTAssertEqual(button.simulatePointerUp(at: center), .commitAction)
        XCTAssertEqual(toggleCount, 2)
        XCTAssertFalse(button.syncState.displayedIsPlaying)
        XCTAssertEqual(button.playLayer.opacity, 1)
        XCTAssertEqual(button.pauseLayer.opacity, 0)

        // Dragging past 8pt slop cancels press and never fires onToggle.
        XCTAssertEqual(button.simulatePointerDown(at: center), .beginPress)
        XCTAssertEqual(button.simulatePointerMoved(to: CGPoint(x: config.metrics.hitSize + 10, y: center.y)), .cancelPress)
        XCTAssertEqual(button.simulatePointerMoved(to: center), .none)
        XCTAssertEqual(button.simulatePointerUp(at: center), .none)
        XCTAssertEqual(toggleCount, 2)
    }

    func testPlayPauseReduceMotionSkipsBackwardsHandoffDelay() {
        var motion = ControlMotionConfiguration.standard
        motion.actionCommitDelay = 0
        motion.reduceMotionBehavior = .forceReduced

        let button = PlayPauseButtonView(
            isPlaying: false,
            configuration: ControlConfiguration(motion: motion)
        )
        XCTAssertTrue(button.isReduceMotionActive)

        let center = CGPoint(x: button.bounds.midX, y: button.bounds.midY)
        _ = button.simulatePointerDown(at: center)
        _ = button.simulatePointerUp(at: center)

        // In reduced motion, entering layer fades in immediately without .backwards scale delay.
        XCTAssertNil(button.pauseLayer.animation(forKey: "symbol.scale"))
        let enterOpacity = button.pauseLayer.animation(forKey: "symbol.opacity") as? CASpringAnimation
        XCTAssertNotNil(enterOpacity)
        XCTAssertLessThanOrEqual(enterOpacity?.beginTime ?? .infinity, button.pauseLayer.convertTime(CACurrentMediaTime(), from: nil))
        XCTAssertNotEqual(enterOpacity?.fillMode, .backwards)
    }

    func testDelayedActionCommitCancelsWhenDisabled() {
        var motion = ControlMotionConfiguration.standard
        motion.actionCommitDelay = 0.03
        motion.reduceMotionBehavior = .ignore

        var fired = false
        let button = PlayPauseButtonView(
            isPlaying: false,
            configuration: ControlConfiguration(motion: motion)
        ) {
            fired = true
        }

        let center = CGPoint(x: button.bounds.midX, y: button.bounds.midY)
        _ = button.simulatePointerDown(at: center)
        _ = button.simulatePointerUp(at: center)
        XCTAssertEqual(button.support.pendingActionCommitCount, 1)

        // Disabling before the 30ms window elapses cancels the pending action.
        button.isEnabled = false
        XCTAssertEqual(button.support.pendingActionCommitCount, 0)

        let exp = expectation(description: "wait past delay")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { exp.fulfill() }
        wait(for: [exp], timeout: 1.0)
        XCTAssertFalse(fired)
    }

    func testPlayPauseVoiceOverMetadataAndAccessibleActivation() {
        var config = ControlConfiguration.standard
        config.motion.actionCommitDelay = 0
        config.accessibilityLabels = ControlAccessibilityLabels(
            play: "Play Music",
            pause: "Pause Music",
            previous: "Back",
            next: "Forward"
        )

        var toggled = 0
        let button = PlayPauseButtonView(isPlaying: false, configuration: config) {
            toggled += 1
        }

        #if os(macOS)
        XCTAssertTrue(button.isAccessibilityElement())
        XCTAssertEqual(button.accessibilityRole(), .button)
        XCTAssertEqual(button.accessibilityLabel(), "Play Music")
        XCTAssertTrue(button.isAccessibilityEnabled())

        XCTAssertTrue(button.accessibilityPerformPress())
        XCTAssertEqual(toggled, 1)
        XCTAssertEqual(button.accessibilityLabel(), "Pause Music")

        button.isEnabled = false
        XCTAssertFalse(button.isAccessibilityEnabled())
        XCTAssertFalse(button.accessibilityPerformPress())
        XCTAssertEqual(toggled, 1)
        #elseif os(iOS)
        XCTAssertTrue(button.isAccessibilityElement)
        XCTAssertEqual(button.accessibilityLabel, "Play Music")
        XCTAssertTrue(button.accessibilityTraits.contains(.button))
        XCTAssertFalse(button.accessibilityTraits.contains(.notEnabled))

        XCTAssertTrue(button.accessibilityActivate())
        XCTAssertEqual(toggled, 1)
        XCTAssertEqual(button.accessibilityLabel, "Pause Music")

        button.isEnabled = false
        XCTAssertTrue(button.accessibilityTraits.contains(.notEnabled))
        XCTAssertFalse(button.accessibilityActivate())
        XCTAssertEqual(toggled, 1)
        #endif
    }

    // MARK: - SkipButtonView Behavior

    func testSkipReboundCompletesQuickTapWithoutRepressingHeldButton() throws {
        let motion = ControlMotionConfiguration.standard
        let spring = ControlSpring(parameters: motion.skipRelease)
        let target = Double(motion.skipPressScale)
        for start in [1.0, 0.97, target] {
            let animation = spring.skipRebound(from: start, pressedScale: target)
            let scales = try XCTUnwrap(animation.values as? [Double])
            XCTAssertEqual(scales.first, start)
            XCTAssertEqual(scales.last, 1)
            XCTAssertEqual(try XCTUnwrap(scales.min()), target, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(scales.max()), 1.02, accuracy: 0.01)
            if start == target {
                XCTAssertGreaterThan(scales[1], start)
            } else {
                XCTAssertLessThan(scales[1], start)
            }
        }
        for direction in SkipDirection.allCases {
            let arrows = SkipRelayGeometry.poses(progress: 0.5, stageSize: 46, direction: direction)
            XCTAssertTrue(arrows.allSatisfy { $0.opacity > 0 })
            XCTAssertLessThan(arrows[2].scale, arrows[0].scale)
        }
    }

    func testSkipButtonRelayDirectionRapidTapAndReduceMotion() {
        var motion = ControlMotionConfiguration.standard
        motion.actionCommitDelay = 0
        motion.reduceMotionBehavior = .ignore

        var triggerCount = 0
        let config = ControlConfiguration(motion: motion)
        let button = SkipButtonView(direction: .next, configuration: config) {
            triggerCount += 1
        }

        let center = CGPoint(x: button.bounds.midX, y: button.bounds.midY)

        // Rapid 3 consecutive taps fire all 3 callbacks and keep all 3 arrow relays valid.
        for _ in 0..<3 {
            XCTAssertEqual(button.simulatePointerDown(at: center), .beginPress)
            XCTAssertEqual(button.simulatePointerUp(at: center), .commitAction)
        }
        XCTAssertEqual(triggerCount, 3)

        for arrow in button.arrowLayers {
            let pathAnim = arrow.animation(forKey: "relay.path") as? CAKeyframeAnimation
            let opacityAnim = arrow.animation(forKey: "relay.opacity") as? CAKeyframeAnimation
            XCTAssertNotNil(pathAnim)
            XCTAssertNotNil(opacityAnim)
            XCTAssertGreaterThanOrEqual(pathAnim?.values?.count ?? 0, 3)
            XCTAssertEqual(pathAnim?.values?.count, opacityAnim?.values?.count)
            XCTAssertEqual(pathAnim?.calculationMode, .linear)
        }

        // Switching direction clears stale relay keyframes and updates accessibility label.
        button.direction = .previous
        for arrow in button.arrowLayers {
            XCTAssertNil(arrow.animation(forKey: "relay.path"))
            XCTAssertNotNil(arrow.path)
        }
        #if os(macOS)
        XCTAssertEqual(button.accessibilityLabel(), config.accessibilityLabels.previous)
        #elseif os(iOS)
        XCTAssertEqual(button.accessibilityLabel, config.accessibilityLabels.previous)
        #endif

        // Reduce Motion skips path relay keyframes.
        var reducedConfig = config
        reducedConfig.motion.reduceMotionBehavior = .forceReduced
        button.configuration = reducedConfig
        button.triggerRelayAnimation()
        for arrow in button.arrowLayers {
            XCTAssertNil(arrow.animation(forKey: "relay.path"))
        }
    }

    // MARK: - TransportControlsView

    func testTransportControlsLayoutAndIndependentSkipEnablement() {
        let metrics = ControlMetrics(hitSize: 40, playSymbolSize: 22, skipSymbolSize: 38, spacing: 14)
        var config = ControlConfiguration(metrics: metrics)
        config.motion.actionCommitDelay = 0

        var events: [String] = []
        let controls = TransportControlsView(
            isPlaying: false,
            isEnabled: true,
            canSkipPrevious: false,
            canSkipNext: true,
            configuration: config,
            onPrevious: { events.append("prev") },
            onPlayPause: { events.append("playPause") },
            onNext: { events.append("next") }
        )

        XCTAssertEqual(
            controls.intrinsicContentSize,
            CGSize(width: 40 * 3 + 14 * 2, height: 40)
        )
        XCTAssertFalse(controls.previousButton.isEnabled)
        XCTAssertTrue(controls.playPauseButton.isEnabled)
        XCTAssertTrue(controls.nextButton.isEnabled)

        // Previous disabled, Play/Pause and Next enabled.
        XCTAssertFalse(controls.previousButton.triggerAccessibleActivation())
        XCTAssertTrue(controls.playPauseButton.triggerAccessibleActivation())
        XCTAssertTrue(controls.nextButton.triggerAccessibleActivation())
        XCTAssertEqual(events, ["playPause", "next"])

        // Enable previous, disable master.
        controls.canSkipPrevious = true
        XCTAssertTrue(controls.previousButton.isEnabled)

        controls.isEnabled = false
        XCTAssertFalse(controls.previousButton.isEnabled)
        XCTAssertFalse(controls.playPauseButton.isEnabled)
        XCTAssertFalse(controls.nextButton.isEnabled)

        controls.isEnabled = true
        controls.canSkipNext = false
        XCTAssertTrue(controls.previousButton.isEnabled)
        XCTAssertTrue(controls.playPauseButton.isEnabled)
        XCTAssertFalse(controls.nextButton.isEnabled)

        controls.setPlaying(true, animated: false)
        XCTAssertTrue(controls.isPlaying)
    }

    func testExternalFeedbackDefaultsAndLayerSeparation() throws {
        let defaults = ControlConfiguration.standard
        XCTAssertTrue(defaults.motion.animatesExternalStateChanges)
        XCTAssertFalse(defaults.style.showsPressHighlight)
        XCTAssertFalse(defaults.style.showsExternalPressHighlight)

        // Default external feedback animates button body only (no highlight layer created, no callbacks fired).
        var events: [String] = []
        var config = ControlConfiguration.standard
        config.motion.actionCommitDelay = 0
        config.motion.reduceMotionBehavior = .ignore

        let controls = TransportControlsView(
            isPlaying: false,
            configuration: config,
            onPrevious: { events.append("prev") },
            onPlayPause: { events.append("playPause") },
            onNext: { events.append("next") }
        )

        controls.triggerFeedback(.next)
        XCTAssertNil(controls.nextButton.support.highlightLayer)
        XCTAssertNotNil(controls.nextButton.containerLayer.animation(forKey: "press.scale") as? CAKeyframeAnimation)
        for arrow in controls.nextButton.arrowLayers {
            XCTAssertNotNil(arrow.animation(forKey: "relay.path") as? CAKeyframeAnimation)
        }
        XCTAssertTrue(events.isEmpty)

        controls.triggerFeedback(.playPause)
        XCTAssertNil(controls.playPauseButton.support.highlightLayer)
        XCTAssertNotNil(controls.playPauseButton.stageLayer.animation(forKey: "symbol.scale") as? CAKeyframeAnimation)
        XCTAssertTrue(events.isEmpty)

        // Enabling only showsPressHighlight must not flash highlight on external triggers.
        config.style.showsPressHighlight = true
        config.style.showsExternalPressHighlight = false
        controls.configuration = config
        let prevHighlight = try XCTUnwrap(controls.previousButton.support.highlightLayer)
        controls.triggerFeedback(.previous)
        XCTAssertNil(prevHighlight.animation(forKey: "press.opacity"))
        XCTAssertNotNil(controls.previousButton.containerLayer.animation(forKey: "press.scale"))

        // Enabling only showsExternalPressHighlight flashes highlight on external triggers but not pointer presses.
        config.style.showsPressHighlight = false
        config.style.showsExternalPressHighlight = true
        controls.configuration = config
        let nextHighlight = try XCTUnwrap(controls.nextButton.support.highlightLayer)
        let center = CGPoint(x: config.metrics.hitSize / 2, y: config.metrics.hitSize / 2)
        controls.nextButton.simulatePointerDown(at: center)
        XCTAssertNil(nextHighlight.animation(forKey: "press.opacity"))
        controls.nextButton.simulatePointerCancel()

        controls.triggerFeedback(.next)
        let pulse = try XCTUnwrap(nextHighlight.animation(forKey: "press.opacity") as? CAKeyframeAnimation)
        XCTAssertEqual(nextHighlight.opacity, 0)
        XCTAssertEqual(pulse.values?.count, 3)

        // External animated setPlaying pulses highlight only when showsExternalPressHighlight is enabled.
        let playHighlight = try XCTUnwrap(controls.playPauseButton.support.highlightLayer)
        controls.setPlaying(true, animated: true)
        XCTAssertNotNil(playHighlight.animation(forKey: "press.opacity") as? CAKeyframeAnimation)
        XCTAssertTrue(events.isEmpty)

        // Explicit includesHighlight: true works even when both style flags are false.
        config.style.showsPressHighlight = false
        config.style.showsExternalPressHighlight = false
        controls.configuration = config
        XCTAssertNil(controls.nextButton.support.highlightLayer)
        controls.nextButton.triggerPressFeedback(includesHighlight: true)
        let explicitHighlight = try XCTUnwrap(controls.nextButton.support.highlightLayer)
        XCTAssertNotNil(explicitHighlight.animation(forKey: "press.opacity") as? CAKeyframeAnimation)

        // Disabled button ignores external press feedback.
        controls.canSkipPrevious = false
        controls.previousButton.containerLayer.removeAllAnimations()
        controls.triggerFeedback(.previous)
        XCTAssertNil(controls.previousButton.containerLayer.animation(forKey: "press.scale"))
    }

    func testExternalFeedbackReduceMotionAndSwiftUIConfig() {
        var config = ControlConfiguration.standard
        config.motion.reduceMotionBehavior = .forceReduced

        let skip = SkipButtonView(direction: .next, configuration: config)
        skip.triggerPressFeedback()
        XCTAssertNil(skip.containerLayer.animation(forKey: "press.scale"))
        XCTAssertNotNil(skip.containerLayer.animation(forKey: "press.opacity") as? CAKeyframeAnimation)
        for arrow in skip.arrowLayers {
            XCTAssertNil(arrow.animation(forKey: "relay.path"))
        }

        let play = PlayPauseButtonView(isPlaying: false, configuration: config)
        play.triggerPressFeedback()
        XCTAssertNil(play.stageLayer.animation(forKey: "symbol.scale"))
        XCTAssertNotNil(play.stageLayer.animation(forKey: "symbol.opacity") as? CAKeyframeAnimation)

        // ControlFeedbackEvent equality distinguishes consecutive identical actions.
        let first = ControlFeedbackEvent.next()
        let second = ControlFeedbackEvent.next()
        XCTAssertEqual(first.action, .next)
        XCTAssertNotEqual(first, second)

        // SwiftUI coordinator respects animatesExternalStateChanges opt-out and initial mount.
        let swiftUIView = PlayPauseButtonView(isPlaying: false, configuration: config)
        swiftUIView.updateFromSwiftUI(
            isPlaying: true,
            isEnabled: true,
            configuration: config,
            reduceMotion: true,
            colorAnimated: false,
            animateStateChange: false
        )
        XCTAssertNil(swiftUIView.pauseLayer.animation(forKey: "symbol.opacity"))

        swiftUIView.updateFromSwiftUI(
            isPlaying: false,
            isEnabled: true,
            configuration: config,
            reduceMotion: true,
            colorAnimated: false,
            animateStateChange: true
        )
        XCTAssertNotNil(swiftUIView.playLayer.animation(forKey: "symbol.opacity"))
    }

    // MARK: - Memory Safety & SwiftUI Bridge

    func testNativeViewsDeallocateWithoutRetainCycles() {
        weak var weakPlayPause: PlayPauseButtonView?
        weak var weakSkip: SkipButtonView?
        weak var weakTransport: TransportControlsView?

        autoreleasepool {
            let play = PlayPauseButtonView(isPlaying: false) {}
            let skip = SkipButtonView(direction: .next) {}
            let transport = TransportControlsView(onPrevious: {}, onPlayPause: {}, onNext: {})

            weakPlayPause = play
            weakSkip = skip
            weakTransport = transport

            play.setPlaying(true, animated: true)
            skip.triggerRelayAnimation()
            transport.setPlaying(true, animated: false)
        }

        XCTAssertNil(weakPlayPause)
        XCTAssertNil(weakSkip)
        XCTAssertNil(weakTransport)
    }

    #if canImport(SwiftUI) && os(macOS)
    func testSwiftUIWrappersMountAndDismantleCleanly() {
        let host = NSHostingView(
            rootView: TransportControls(
                isPlaying: false,
                isEnabled: true,
                canSkipPrevious: true,
                canSkipNext: false,
                configuration: .compact,
                onPrevious: {},
                onPlayPause: {},
                onNext: {}
            )
        )
        host.frame = CGRect(x: 0, y: 0, width: 120, height: 40)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
        XCTAssertGreaterThan(host.fittingSize.height, 0)
    }
    #endif
}
