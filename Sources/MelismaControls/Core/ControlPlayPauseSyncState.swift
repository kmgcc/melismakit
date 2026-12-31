import Foundation

/// Action produced when external host playback state is written to `PlayPauseButtonView`.
internal enum PlayPauseExternalSyncAction: Equatable, Sendable {
    case ignore
    case updateImmediate(isPlaying: Bool)
    case transitionAnimated(fromIsPlaying: Bool, toIsPlaying: Bool, generation: UInt64)
}

/// Deterministic state machine arbitrating local optimistic Play/Pause handoffs,
/// rapid press/reversal interruptions, and external host source-of-truth updates.
internal struct ControlPlayPauseSyncState: Equatable, Sendable {
    /// Logical playing state currently displayed (or animating into view).
    private(set) var displayedIsPlaying: Bool
    /// Most recent playing state supplied by the external host.
    private(set) var externalIsPlaying: Bool
    /// Monotonically increasing generation counter invalidating stale settling timers.
    private(set) var activeGeneration: UInt64 = 0
    /// A press or animated handoff is unsettled; this must never gate a new host transition.
    private(set) var hasUnsettledHandoff: Bool = false
    /// Whether a pointer or touch press is currently active.
    private(set) var isPressing: Bool = false

    init(isPlaying: Bool) {
        self.displayedIsPlaying = isPlaying
        self.externalIsPlaying = isPlaying
    }

    /// Begins a user press, taking ownership and invalidating any pending handoff completion.
    mutating func beginPress() -> (generation: UInt64, interruptedLocalAnimation: Bool) {
        let interrupted = hasUnsettledHandoff
        activeGeneration &+= 1
        isPressing = true
        hasUnsettledHandoff = true
        return (activeGeneration, interrupted)
    }

    /// Cancels an active user press and reports whether external state changed while holding.
    mutating func cancelPress() -> (displayedIsPlaying: Bool, syncedToExternal: Bool) {
        activeGeneration &+= 1
        isPressing = false
        hasUnsettledHandoff = false
        if displayedIsPlaying != externalIsPlaying {
            displayedIsPlaying = externalIsPlaying
            return (displayedIsPlaying, true)
        }
        return (displayedIsPlaying, false)
    }

    /// Commits a local user toggle (pointer release or accessibility activation).
    mutating func commitLocalToggle() -> (generation: UInt64, fromIsPlaying: Bool, toIsPlaying: Bool) {
        let from = displayedIsPlaying
        displayedIsPlaying.toggle()
        activeGeneration &+= 1
        isPressing = false
        hasUnsettledHandoff = true
        return (activeGeneration, from, displayedIsPlaying)
    }

    /// Called when a scheduled local handoff settling window elapses.
    ///
    /// Returns the reconciled host `isPlaying` value if the host rejected or reverted
    /// the optimistic toggle; otherwise returns `nil`.
    mutating func finishLocalAnimation(generation: UInt64) -> Bool? {
        guard generation == activeGeneration, !isPressing else {
            return nil
        }
        hasUnsettledHandoff = false
        if displayedIsPlaying != externalIsPlaying {
            displayedIsPlaying = externalIsPlaying
            return externalIsPlaying
        }
        return nil
    }

    /// Applies an external `isPlaying` write from the host.
    mutating func applyExternalState(
        _ newValue: Bool,
        animated: Bool
    ) -> PlayPauseExternalSyncAction {
        let changedAtHost = externalIsPlaying != newValue
        externalIsPlaying = newValue

        // A repeated host snapshot (including the old value during an optimistic tap) is
        // not a new command. A *changed* value is authoritative even mid-spring/mid-press.
        guard changedAtHost, newValue != displayedIsPlaying else {
            return .ignore
        }

        let from = displayedIsPlaying
        displayedIsPlaying = newValue
        activeGeneration &+= 1

        if animated {
            hasUnsettledHandoff = true
            return .transitionAnimated(
                fromIsPlaying: from,
                toIsPlaying: newValue,
                generation: activeGeneration
            )
        } else {
            hasUnsettledHandoff = false
            return .updateImmediate(isPlaying: newValue)
        }
    }

    /// Resets transient local animation flags on view dismantle or window detachment.
    mutating func resetToExternalTruth() {
        activeGeneration &+= 1
        isPressing = false
        hasUnsettledHandoff = false
        displayedIsPlaying = externalIsPlaying
    }
}
