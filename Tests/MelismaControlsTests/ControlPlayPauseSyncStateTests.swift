import XCTest
@testable import MelismaControls

final class ControlPlayPauseSyncStateTests: XCTestCase {
    func testScenarioAAndDNormalToggleAndHostWriteback() {
        var state = ControlPlayPauseSyncState(isPlaying: false)

        let press = state.beginPress()
        XCTAssertFalse(press.interruptedLocalAnimation)
        XCTAssertTrue(state.isPressing)

        let commit = state.commitLocalToggle()
        XCTAssertFalse(commit.fromIsPlaying)
        XCTAssertTrue(commit.toIsPlaying)
        XCTAssertTrue(state.displayedIsPlaying)
        XCTAssertTrue(state.hasUnsettledHandoff)

        // Scenario D: host confirms matching playback state during local animation.
        XCTAssertEqual(state.applyExternalState(true, animated: false), .ignore)
        XCTAssertTrue(state.externalIsPlaying)

        // Settling timer completes cleanly with no reconciliation needed.
        XCTAssertNil(state.finishLocalAnimation(generation: commit.generation))
        XCTAssertFalse(state.hasUnsettledHandoff)
        XCTAssertTrue(state.displayedIsPlaying)
    }

    func testScenarioBPressDuringHandoffInvalidatesPreviousGeneration() {
        var state = ControlPlayPauseSyncState(isPlaying: false)
        _ = state.beginPress()
        let firstCommit = state.commitLocalToggle()

        // User presses again inside the 40ms handoff gap.
        let secondPress = state.beginPress()
        XCTAssertTrue(secondPress.interruptedLocalAnimation)
        XCTAssertGreaterThan(secondPress.generation, firstCommit.generation)

        // Stale timer from first commit must be ignored.
        XCTAssertNil(state.finishLocalAnimation(generation: firstCommit.generation))
        XCTAssertTrue(state.isPressing)
    }

    func testScenarioCRapidReversalsTrackStateCleanly() {
        var state = ControlPlayPauseSyncState(isPlaying: false)

        // First tap: false -> true
        _ = state.beginPress()
        let first = state.commitLocalToggle()
        XCTAssertEqual(first.toIsPlaying, true)

        // Second tap immediately: true -> false
        let secondPress = state.beginPress()
        XCTAssertTrue(secondPress.interruptedLocalAnimation)
        let second = state.commitLocalToggle()
        XCTAssertEqual(second.fromIsPlaying, true)
        XCTAssertEqual(second.toIsPlaying, false)

        // Third tap immediately: false -> true
        _ = state.beginPress()
        let third = state.commitLocalToggle()
        XCTAssertEqual(third.fromIsPlaying, false)
        XCTAssertEqual(third.toIsPlaying, true)

        // Only third generation closes the local window.
        XCTAssertNil(state.finishLocalAnimation(generation: first.generation))
        XCTAssertNil(state.finishLocalAnimation(generation: second.generation))
        XCTAssertTrue(state.hasUnsettledHandoff)

        _ = state.applyExternalState(true, animated: false)
        XCTAssertNil(state.finishLocalAnimation(generation: third.generation))
        XCTAssertFalse(state.hasUnsettledHandoff)
        XCTAssertTrue(state.displayedIsPlaying)
    }

    func testScenarioEHostRejectsToggleReconcilesAtWindowEnd() {
        var state = ControlPlayPauseSyncState(isPlaying: false)
        _ = state.beginPress()
        let commit = state.commitLocalToggle()
        XCTAssertTrue(state.displayedIsPlaying)

        // Host keeps external state as false (e.g. empty queue / failed start).
        XCTAssertEqual(state.applyExternalState(false, animated: false), .ignore)

        // Protection window finishes -> reconciles back to external truth (false).
        let reconciled = state.finishLocalAnimation(generation: commit.generation)
        XCTAssertEqual(reconciled, false)
        XCTAssertFalse(state.displayedIsPlaying)
        XCTAssertFalse(state.hasUnsettledHandoff)
    }

    func testScenarioFIdleExternalUpdatesImmediateAndAnimated() {
        var state = ControlPlayPauseSyncState(isPlaying: false)

        // Same value is no-op.
        XCTAssertEqual(state.applyExternalState(false, animated: false), .ignore)

        // Immediate update.
        XCTAssertEqual(state.applyExternalState(true, animated: false), .updateImmediate(isPlaying: true))
        XCTAssertTrue(state.displayedIsPlaying)
        XCTAssertFalse(state.hasUnsettledHandoff)

        // Animated update.
        let action = state.applyExternalState(false, animated: true)
        guard case let .transitionAnimated(from, to, generation) = action else {
            return XCTFail("Expected transitionAnimated, got \(action)")
        }
        XCTAssertTrue(from)
        XCTAssertFalse(to)
        XCTAssertTrue(state.hasUnsettledHandoff)
        XCTAssertNil(state.finishLocalAnimation(generation: generation))
        XCTAssertFalse(state.hasUnsettledHandoff)
    }

    func testChangedHostStateWhilePressingUpdatesImmediatelyAndCancelDoesNotUndoIt() {
        var state = ControlPlayPauseSyncState(isPlaying: false)
        _ = state.beginPress()

        // Host switches to playing while the user is still holding the button.
        XCTAssertEqual(state.applyExternalState(true, animated: false), .updateImmediate(isPlaying: true))
        XCTAssertTrue(state.displayedIsPlaying)

        // User drags out to cancel -> reconciles to latest external truth.
        let cancelled = state.cancelPress()
        XCTAssertFalse(cancelled.syncedToExternal)
        XCTAssertTrue(cancelled.displayedIsPlaying)
        XCTAssertTrue(state.displayedIsPlaying)
        XCTAssertFalse(state.isPressing)
        XCTAssertFalse(state.hasUnsettledHandoff)
    }

    func testRealHostEdgesRetargetBeforeSettleButEchoesDoNotRestart() {
        var state = ControlPlayPauseSyncState(isPlaying: false)
        _ = state.beginPress()
        let tap = state.commitLocalToggle()
        XCTAssertEqual(state.applyExternalState(false, animated: true), .ignore)
        XCTAssertEqual(state.applyExternalState(true, animated: true), .ignore)
        XCTAssertEqual(state.activeGeneration, tap.generation)
        for target in [false, true, false] {
            let old = state.activeGeneration
            guard case let .transitionAnimated(from, to, generation) =
                state.applyExternalState(target, animated: true) else {
                return XCTFail("A changed host state must not wait for an old handoff")
            }
            XCTAssertEqual(from, !target)
            XCTAssertEqual(to, target)
            XCTAssertEqual(state.displayedIsPlaying, target)
            XCTAssertNil(state.finishLocalAnimation(generation: old))
            XCTAssertEqual(state.activeGeneration, generation)
            XCTAssertTrue(state.hasUnsettledHandoff)
        }
        XCTAssertNil(state.finishLocalAnimation(generation: state.activeGeneration))
        XCTAssertFalse(state.hasUnsettledHandoff)
        XCTAssertEqual(state.displayedIsPlaying, state.externalIsPlaying)
    }
}
