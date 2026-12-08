// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import Foundation
import MelismaModel

/// Pure source-time long instrumental outro detector and smooth fade/reveal state machine.
///
/// Guarantees:
/// - Uses ONLY source `reliableLyricEndTime` (never visual advance, lead-in, bridge gaps,
///   open lines `end == nil`, or repair-estimated lines `isEndEstimated == true`).
/// - Host-supplied `mediaDuration` takes priority over `document.mediaDuration`.
/// - Emits edge-triggered `LyricsOutroState` changes only when state actually changes.
struct OutroController {
    private(set) var state = LyricsOutroState()
    private(set) var opacity: Double = 1.0

    private var opacityFrom: Double = 1.0
    private var opacityTarget: Double = 1.0
    private var transitionStart: Double = 0
    private var transitionDuration: Double = 0
    private var isTransitioning: Bool = false

    /// Upward exit travel. Same motion scale as the lyric position spring, so the
    /// last row leaves with the row movement the viewer already knows instead of
    /// easing away like a fader.
    private var exitTrack = SpringTrack(0, OutroController.exitSpring(duration: 0.5))
    private var lastUpdateHost: Double = 0

    /// Resolved exit travel duration from the last update, so browse-driven returns and
    /// the seek placement use the same timing as the running spring.
    private var exitDuration: Double = 0.5

    /// True if user manually scrolled/browsed during an outro fade-out or hidden state.
    private var revealedByUser: Bool = false

    /// Resolved qualifying outro range in pure source time (`reliableLyricEndTime ..< effectiveMediaDuration`).
    private(set) var qualifyingOutroRange: LyricRange?

    /// Normalized exit travel (`0` in place ... `1` fully moved out of the viewport).
    /// Always `0` under Reduce Motion, where the outro only fades.
    private(set) var exitProgress: Double = 0

    /// Critically damped spring whose settle time is the configured exit duration:
    /// `4.74 / ω` is where a critically damped response has covered 95% of its travel.
    /// Starting from rest means the rows accelerate out of the frame and then decelerate
    /// into rest without overshooting.
    static func exitSpring(duration: Double) -> SpringParameters {
        let settle = min(1.5, max(0.2, duration.isFinite ? duration : 0.5))
        let omega = settleTimeFactor / settle
        let mass = 0.9
        return SpringParameters(mass: mass, damping: 2 * mass * omega, stiffness: mass * omega * omega, isSoft: true)
    }

    /// Normalized travel of a critically damped spring at `elapsed` seconds.
    static func exitTravelProgress(elapsed: Double, duration: Double) -> Double {
        guard elapsed > 0, elapsed.isFinite else { return 0 }
        let settle = min(1.5, max(0.2, duration.isFinite ? duration : 0.5))
        let omega = settleTimeFactor / settle
        let x = 1 - (1 + omega * elapsed) * exp(-omega * elapsed)
        return min(1, max(0, x))
    }

    /// A calmer spring for bringing the content back when the user browses into a
    /// hidden outro; the return is informative rather than dramatic.
    static let exitReturnSpring = SpringParameters(mass: 0.9, damping: 19.8, stiffness: 108, isSoft: true)

    /// `ωt` at which a critically damped response reaches 95% of its target.
    private static let settleTimeFactor = 4.744

    /// Travel progress at which the content has faded out and left the viewport. Shared
    /// with the view's exit opacity curve, which reaches zero at the same point.
    static let exitCompleteProgress = 0.95

    mutating func reset() {
        state = LyricsOutroState()
        opacity = 1.0
        opacityFrom = 1.0
        opacityTarget = 1.0
        transitionStart = 0
        transitionDuration = 0
        isTransitioning = false
        exitTrack.snap(0, at: 0)
        exitProgress = 0
        lastUpdateHost = 0
        revealedByUser = false
        qualifyingOutroRange = nil
    }

    /// Recomputes whether the current document + mediaDuration + outro config has a qualifying long outro.
    /// Does NOT reload the document or interrupt layout.
    mutating func recomputeQualification(
        document: LyricsDocument?,
        hostMediaDuration: Double?,
        config: LyricsConfiguration
    ) {
        guard config.behavior.outro.autoHide,
              let document,
              !document.isEmpty else {
            qualifyingOutroRange = nil
            return
        }
        let effectiveDuration = Self.effectiveMediaDuration(document: document, hostOverride: hostMediaDuration)
        guard let effectiveDuration,
              effectiveDuration.isFinite,
              effectiveDuration > 0,
              let reliableEnd = document.reliableLyricEndTime,
              reliableEnd.isFinite else {
            qualifyingOutroRange = nil
            return
        }
        let outroLength = effectiveDuration - reliableEnd
        if outroLength >= config.resolvedOutroMinimumDuration {
            qualifyingOutroRange = LyricRange(start: reliableEnd, end: effectiveDuration)
        } else {
            qualifyingOutroRange = nil
        }
    }

    static func effectiveMediaDuration(document: LyricsDocument?, hostOverride: Double?) -> Double? {
        if let hostOverride, hostOverride.isFinite, hostOverride > 0 {
            return hostOverride
        }
        if let docDuration = document?.mediaDuration, docDuration.isFinite, docDuration > 0 {
            return docDuration
        }
        return nil
    }

    /// Call when the user starts or performs manual browsing/scrolling.
    mutating func handleUserBrowse(now: Double, reduceMotion: Bool) {
        if state.visibility == .fadingOut || state.visibility == .hidden || opacityTarget < 1.0 {
            revealedByUser = true
            beginTransition(to: 1.0, now: now, duration: reduceMotion ? 0.15 : 0.25)
            updateExit(target: 0, now: now, reduceMotion: reduceMotion, snap: false)
        }
    }

    /// Call when manual browsing ends (auto-resume or `followCurrentLyrics()`).
    mutating func clearUserReveal() {
        revealedByUser = false
    }

    var isAnimating: Bool {
        isTransitioning || !exitTrack.settled(lastUpdateHost)
    }

    /// Advances the exit spring toward `target` (`0` in place, `1` fully out).
    private mutating func updateExit(
        target: Double,
        now: Double,
        reduceMotion: Bool,
        snap: Bool
    ) {
        if reduceMotion {
            exitTrack.snap(0, at: now)
        } else if snap {
            exitTrack.snap(target, at: now)
        } else {
            exitTrack.retarget(
                target,
                at: now,
                parameters: target > 0 ? Self.exitSpring(duration: exitDuration) : Self.exitReturnSpring
            )
            exitTrack.resolve(now)
        }
        lastUpdateHost = now
        exitProgress = min(1, max(0, exitTrack.value(now)))
    }

    /// Advances the outro state machine and opacity curve for the current frame.
    /// Returns the new `LyricsOutroState` ONLY when it changed from the previous reported state.
    @discardableResult
    mutating func update(
        mediaTime: Double,
        hostTime: Double,
        isPlaying: Bool,
        isSeek: Bool,
        isBrowsing: Bool,
        timelinePhase: LyricsPlaybackPhase,
        config: LyricsConfiguration,
        reduceMotion: Bool
    ) -> LyricsOutroState? {
        let previousState = state
        exitDuration = config.resolvedOutroExitDuration

        // Advance any active opacity transition first.
        if isTransitioning {
            if transitionDuration <= 0.0001 {
                opacity = opacityTarget
                isTransitioning = false
            } else {
                let elapsed = max(0, hostTime - transitionStart)
                let t = min(1, elapsed / transitionDuration)
                // Smooth cubic ease-out for calm visual transitions.
                let eased = 1 - pow(1 - t, 3)
                opacity = opacityFrom + (opacityTarget - opacityFrom) * eased
                if t >= 1 {
                    opacity = opacityTarget
                    isTransitioning = false
                }
            }
        }

        guard let range = qualifyingOutroRange, config.behavior.outro.autoHide else {
            // Auto-hide disabled or no qualifying long outro: smoothly recover to visible if faded.
            revealedByUser = false
            if opacityTarget < 1.0 || opacity < 0.999 {
                let dur = isSeek ? 0 : (reduceMotion ? 0.15 : 0.25)
                if opacityTarget != 1.0 {
                    beginTransition(to: 1.0, now: hostTime, duration: dur)
                }
            }
            updateExit(target: 0, now: hostTime, reduceMotion: reduceMotion, snap: isSeek)
            let nextState = LyricsOutroState(phase: timelinePhase, visibility: .visible, outroRange: nil)
            state = nextState
            return nextState != previousState ? nextState : nil
        }

        let lyricEnd = range.start
        let hideDelay = config.resolvedOutroHideDelay
        let fadeDuration = reduceMotion ? min(0.25, config.resolvedOutroFadeDuration) : config.resolvedOutroFadeDuration
        // The exit is the last row's own ending: it begins the moment that row's
        // highlight lands (`lyricEnd`), with `hideDelay` as an explicit extra hold.
        let fadeStart = lyricEnd + hideDelay
        let fadeEnd = fadeStart + fadeDuration

        if isBrowsing {
            if state.visibility == .fadingOut || state.visibility == .hidden || opacityTarget < 1.0 || mediaTime >= fadeStart {
                if mediaTime >= fadeStart {
                    revealedByUser = true
                }
            }
        } else {
            // Once user stops browsing, clear reveal so outro can re-hide if still past fadeStart.
            if revealedByUser {
                revealedByUser = false
            }
        }

        let effectivePhase: LyricsPlaybackPhase
        if let end = range.end, mediaTime >= end {
            effectivePhase = .mediaEnded
        } else if mediaTime >= lyricEnd {
            effectivePhase = .outro
        } else {
            effectivePhase = timelinePhase
        }

        let visibility: LyricsOutroVisibility
        if mediaTime < fadeStart {
            // Before fade start (either before lyricEnd or inside hold period): always visible.
            revealedByUser = false
            if opacityTarget != 1.0 || (isSeek && opacity < 0.999) {
                let dur = isSeek ? (reduceMotion ? 0 : 0.2) : (reduceMotion ? 0.15 : 0.25)
                beginTransition(to: 1.0, now: hostTime, duration: dur)
            }
            visibility = .visible
        } else if revealedByUser && isBrowsing {
            if opacityTarget != 1.0 {
                beginTransition(to: 1.0, now: hostTime, duration: reduceMotion ? 0.15 : 0.25)
            }
            visibility = .revealedByUser
        } else if isSeek {
            revealedByUser = false
            if mediaTime >= fadeEnd {
                // Direct seek past fade completion -> immediately hidden with zero flash.
                snapOpacity(to: 0.0)
                visibility = .hidden
            } else {
                // Direct seek into the middle of [fadeStart, fadeEnd) -> position along curve and continue smoothly.
                let progress = min(1, max(0, (mediaTime - fadeStart) / max(0.001, fadeDuration)))
                let current = 1.0 - (1 - pow(1 - progress, 3))
                opacity = current
                let remaining = max(0, fadeEnd - mediaTime)
                if isPlaying && remaining > 0.001 {
                    beginTransition(to: 0.0, now: hostTime, duration: remaining)
                    visibility = .fadingOut
                } else if current <= 0.001 {
                    snapOpacity(to: 0.0)
                    visibility = .hidden
                } else {
                    // Paused mid-fade after seek: keep steady without flashing back to 1.0.
                    isTransitioning = false
                    opacityFrom = current
                    opacityTarget = 0.0
                    visibility = .fadingOut
                }
            }
        } else {
            // Continuous playback or pause while >= fadeStart.
            if opacity <= 0.001 && opacityTarget == 0.0 && !isTransitioning {
                opacity = 0.0
                visibility = .hidden
            } else {
                if opacityTarget != 0.0 {
                    beginTransition(to: 0.0, now: hostTime, duration: fadeDuration)
                }
                visibility = (opacity <= 0.001 && !isTransitioning) ? .hidden : .fadingOut
            }
        }

        let exitTarget: Double = (visibility == .visible || visibility == .revealedByUser) ? 0 : 1
        if isSeek {
            // Place the travel where the spring would be `mediaTime - fadeStart` into
            // the exit, so seeking into the window neither flashes nor jumps.
            let travel = exitTarget == 1
                ? (visibility == .hidden ? 1.0 : Self.exitTravelProgress(elapsed: mediaTime - fadeStart, duration: exitDuration))
                : 0
            updateExit(target: travel, now: hostTime, reduceMotion: reduceMotion, snap: true)
        } else {
            updateExit(target: exitTarget, now: hostTime, reduceMotion: reduceMotion, snap: false)
        }

        // The exit is finished once the rows have travelled past the viewport edge, not
        // when `fadeDuration` elapses; that value now shapes only the reduce-motion fade.
        var reportedVisibility = visibility
        if visibility == .fadingOut, !reduceMotion, exitProgress >= Self.exitCompleteProgress {
            reportedVisibility = .hidden
        }

        let nextState = LyricsOutroState(
            phase: effectivePhase,
            visibility: reportedVisibility,
            outroRange: range
        )
        state = nextState
        return nextState != previousState ? nextState : nil
    }

    private mutating func beginTransition(to target: Double, now: Double, duration: Double) {
        if duration <= 0.0001 {
            snapOpacity(to: target)
            return
        }
        opacityFrom = opacity
        opacityTarget = target
        transitionStart = now
        transitionDuration = duration
        isTransitioning = abs(opacityFrom - opacityTarget) > 0.0001
        if !isTransitioning {
            opacity = target
        }
    }

    private mutating func snapOpacity(to value: Double) {
        opacity = value
        opacityFrom = value
        opacityTarget = value
        transitionDuration = 0
        isTransitioning = false
    }
}
