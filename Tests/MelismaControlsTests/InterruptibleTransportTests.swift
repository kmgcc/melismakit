import CoreGraphics
import QuartzCore
import XCTest
@testable import MelismaControls

@MainActor
final class InterruptibleTransportTests: XCTestCase {
    private func configuration(reduced: Bool = false) -> ControlConfiguration {
        var config = ControlConfiguration.standard
        config.motion.actionCommitDelay = 0
        config.motion.reduceMotionBehavior = reduced ? .forceReduced : .ignore
        return config
    }

    func testMediaKeyReversalDuringHandoffUsesVisiblePoseWithoutAnotherDelay() throws {
        let bar = TransportControlsView(configuration: configuration())
        let button = bar.playPauseButton
        // Drive the layer clock explicitly; no wall-clock sleeps or timing thresholds.
        button.stageLayer.speed = 0
        button.stageLayer.timeOffset = 10
        bar.setPlaying(true, animated: true)
        button.stageLayer.timeOffset = 10.12
        let now = button.playLayer.convertTime(CACurrentMediaTime(), from: nil)
        let visible = ControlSymbolMotion.sample(.opacity, on: button.playLayer, at: now)
        let outgoing = ControlSymbolMotion.sample(.opacity, on: button.pauseLayer, at: now)

        bar.setPlaying(false, animated: true)
        XCTAssertFalse(bar.isPlaying)
        XCTAssertFalse(button.syncState.displayedIsPlaying)
        let incoming = try XCTUnwrap(button.playLayer.animation(forKey: "symbol.opacity") as? CASpringAnimation)
        let exiting = try XCTUnwrap(button.pauseLayer.animation(forKey: "symbol.opacity") as? CASpringAnimation)
        XCTAssertEqual(try XCTUnwrap(incoming.fromValue as? NSNumber).doubleValue, visible.value, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(exiting.fromValue as? NSNumber).doubleValue, outgoing.value, accuracy: 0.0001)
        XCTAssertEqual(incoming.beginTime, now, accuracy: 0.0001)
        XCTAssertNotEqual(incoming.fillMode, .backwards)

        // A duplicate SwiftUI writeback is not another command.
        let generation = button.syncState.activeGeneration
        bar.setPlaying(false, animated: true)
        XCTAssertEqual(button.syncState.activeGeneration, generation)
        button.stageLayer.timeOffset = 10.15
        bar.setPlaying(true, animated: false)
        XCTAssertTrue(button.syncState.displayedIsPlaying)
        XCTAssertNil(button.pauseLayer.animation(forKey: "symbol.opacity"))
    }

    func testBackwardsFilledGapNeverFlashesInvisibleGlyphOnSecondCommand() throws {
        for reduced in [false, true] {
            let button = PlayPauseButtonView(configuration: configuration(reduced: reduced))
            button.stageLayer.speed = 0
            button.stageLayer.timeOffset = 20
            button.setPlaying(true, animated: true)
            button.setPlaying(false, animated: true)
            let pause = try XCTUnwrap(button.pauseLayer.animation(forKey: "symbol.opacity") as? CASpringAnimation)
            XCTAssertEqual(try XCTUnwrap(pause.fromValue as? NSNumber).doubleValue, 0, accuracy: 0.001)
            XCTAssertEqual(try XCTUnwrap(pause.toValue as? NSNumber).doubleValue, 0, accuracy: 0.001)
            let play = try XCTUnwrap(button.playLayer.animation(forKey: "symbol.opacity") as? CASpringAnimation)
            XCTAssertGreaterThan(try XCTUnwrap(play.fromValue as? NSNumber).doubleValue, 0.99)
            XCTAssertNotEqual(play.fillMode, .backwards)
            XCTAssertFalse(button.syncState.displayedIsPlaying)
        }
    }

    func testLocalAndRemoteButtonsOverlapWithoutCancellingOrCallingEachOther() throws {
        var actions: [String] = []
        let bar = TransportControlsView(isPlaying: true, configuration: configuration(),
            onPrevious: { actions.append("previous") }, onPlayPause: { actions.append("pause") },
            onNext: { actions.append("next") })
        let play = bar.playPauseButton, next = bar.nextButton, previous = bar.previousButton
        let point = CGPoint(x: play.bounds.midX, y: play.bounds.midY)
        XCTAssertEqual(play.simulatePointerDown(at: point), .beginPress)
        XCTAssertEqual(previous.simulatePointerDown(at: point), .beginPress)
        XCTAssertEqual(play.simulatePointerUp(at: point), .commitAction)
        bar.setPlaying(false, animated: true) // confirm the local action
        let morph = try XCTUnwrap(play.playLayer.animation(forKey: "symbol.opacity"))
        XCTAssertEqual(next.simulatePointerDown(at: point), .beginPress)
        bar.triggerFeedback(.next) // remote skip while finger is still pressing
        XCTAssertNotNil(next.arrowLayers[0].animation(forKey: "relay.path"))
        XCTAssertEqual(next.simulatePointerUp(at: point), .commitAction)
        XCTAssertEqual(previous.simulatePointerUp(at: point), .commitAction)
        XCTAssertEqual(morph.beginTime, play.playLayer.animation(forKey: "symbol.opacity")?.beginTime)
        XCTAssertNotNil(previous.arrowLayers[0].animation(forKey: "relay.path"))
        XCTAssertNotNil(next.arrowLayers[0].animation(forKey: "relay.path"))
        bar.triggerFeedback(.playPause)
        XCTAssertEqual(morph.beginTime, play.playLayer.animation(forKey: "symbol.opacity")?.beginTime)
        XCTAssertNotNil(play.stageLayer.animation(forKey: "symbol.scale"))
        XCTAssertEqual(actions, ["pause", "next", "previous"])
        #if os(iOS)
        XCTAssertFalse(play.isExclusiveTouch)
        XCTAssertFalse(previous.isExclusiveTouch)
        XCTAssertFalse(next.isExclusiveTouch)
        #endif
    }

    func testRetriggeredArrowRelayStartsAtExactlyTheInterruptedFrame() throws {
        let spring = ControlSpring(parameters: configuration().motion.skipRelay)
        for direction in SkipDirection.allCases {
            var flight = SkipRelayTransition(spring: spring, size: 44, direction: direction, at: 0, interrupting: nil)
            for elapsed in [0.01, 0.025, 0.12, 0.08] {
                let time = flight.startedAt + elapsed
                let pose = try XCTUnwrap(flight.sample(at: time))
                flight = SkipRelayTransition(spring: spring, size: 44, direction: direction,
                                             at: time, interrupting: pose)
                XCTAssertEqual(flight.frames.first, pose)
                XCTAssertEqual(flight.frames.last?.filter { $0.opacity > 0.99 }.count, 2)
                XCTAssertTrue(flight.frames.flatMap { $0 }.allSatisfy {
                    $0.x.isFinite && $0.scale >= 0.001 && (0...1).contains($0.opacity)
                })
            }
        }
    }

    func testDisableAndDismantleSettleAtHostTruthNotOldOptimisticTarget() {
        var config = configuration()
        config.motion.actionCommitDelay = 0.03
        let play = PlayPauseButtonView(configuration: config)
        let point = CGPoint(x: play.bounds.midX, y: play.bounds.midY)
        play.simulatePointerDown(at: point)
        play.simulatePointerUp(at: point)
        XCTAssertTrue(play.syncState.displayedIsPlaying)
        play.isEnabled = false
        XCTAssertFalse(play.syncState.displayedIsPlaying)
        XCTAssertEqual(play.playLayer.opacity, 1)
        XCTAssertEqual(play.support.pendingActionCommitCount, 0)
        XCTAssertNil(play.stageLayer.animation(forKey: "symbol.scale"))
        // No animated or stale glyph is left behind for a subsequent SwiftUI mount.
        play.prepareForDismantle()
        XCTAssertNil(play.pauseLayer.animation(forKey: "symbol.opacity"))
        play.setPlaying(true, animated: true)
        XCTAssertTrue(play.syncState.displayedIsPlaying)
        XCTAssertNil(play.pauseLayer.animation(forKey: "symbol.opacity"))
    }
}
