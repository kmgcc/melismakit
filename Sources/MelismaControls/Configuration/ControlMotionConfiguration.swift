import CoreGraphics
import Foundation

/// Perceptual spring parameters expressed as duration and bounce.
public struct ControlSpringParameters: Equatable, Hashable, Codable, Sendable {
    internal static let minDuration: Double = 0.05
    internal static let maxDuration: Double = 2.0
    internal static let minBounce: Double = -0.5
    internal static let maxBounce: Double = 0.6

    private var _duration: Double
    private var _bounce: Double

    /// Perceptual spring duration in seconds, clamped to `[0.05, 2.0]`.
    public var duration: Double {
        get { _duration }
        set { _duration = Self.sanitizeDuration(newValue) }
    }

    /// Perceptual bounce factor, clamped to `[-0.5, 0.6]`.
    public var bounce: Double {
        get { _bounce }
        set { _bounce = Self.sanitizeBounce(newValue) }
    }

    public init(duration: Double, bounce: Double = 0) {
        self._duration = Self.sanitizeDuration(duration)
        self._bounce = Self.sanitizeBounce(bounce)
    }

    private enum CodingKeys: String, CodingKey {
        case duration
        case bounce
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawDuration = try container.decode(Double.self, forKey: .duration)
        let rawBounce = try container.decodeIfPresent(Double.self, forKey: .bounce) ?? 0
        self.init(duration: rawDuration, bounce: rawBounce)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(_duration, forKey: .duration)
        try container.encode(_bounce, forKey: .bounce)
    }

    private static func sanitizeDuration(_ value: Double) -> Double {
        guard value.isFinite else { return 0.3 }
        return min(max(value, minDuration), maxDuration)
    }

    private static func sanitizeBounce(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, minBounce), maxBounce)
    }
}

/// Motion timing and spring tuning for transport control interactions.
public struct ControlMotionConfiguration: Equatable, Hashable, Sendable {
    private static let defaultPlayPausePressScale: CGFloat = 0.56
    private static let defaultSkipPressScale: CGFloat = 0.84
    private static let defaultPressOpacity: CGFloat = 0.88
    private static let defaultSymbolHandoffDelay: TimeInterval = 0.04
    private static let defaultActionCommitDelay: TimeInterval = 0.016

    /// Press compression spring shared by Play/Pause and Skip buttons.
    public var press: ControlSpringParameters
    /// Spring returning the symbol when a drag-out cancels the press.
    public var cancel: ControlSpringParameters
    /// Skip buttons inherit press and cancel unless independently tuned.
    public var skipPress: ControlSpringParameters?
    public var skipCancel: ControlSpringParameters?

    /// Exit spring for the outgoing Play/Pause symbol.
    public var symbolExit: ControlSpringParameters
    /// Entry spring for the incoming Play/Pause symbol.
    public var symbolEnter: ControlSpringParameters
    /// Release scale rebound spring for Skip buttons.
    public var skipRelease: ControlSpringParameters
    /// Main curve spring sampled at 120 Hz for the three-arrow skip relay.
    public var skipRelay: ControlSpringParameters

    private var _playPausePressScale: CGFloat
    private var _skipPressScale: CGFloat
    private var _pressOpacity: CGFloat
    private var _symbolHandoffDelay: TimeInterval
    private var _actionCommitDelay: TimeInterval

    /// Target scale while pressing Play/Pause. Clamped to `[0.2, 1.0]`.
    public var playPausePressScale: CGFloat {
        get { _playPausePressScale }
        set { _playPausePressScale = Self.sanitizeUnitClamped(newValue, min: 0.2, max: 1.0, fallback: Self.defaultPlayPausePressScale) }
    }

    /// Target scale while pressing Skip. Clamped to `[0.2, 1.0]`.
    public var skipPressScale: CGFloat {
        get { _skipPressScale }
        set { _skipPressScale = Self.sanitizeUnitClamped(newValue, min: 0.2, max: 1.0, fallback: Self.defaultSkipPressScale) }
    }

    /// Target opacity while pressing a control. Clamped to `[0.2, 1.0]`.
    public var pressOpacity: CGFloat {
        get { _pressOpacity }
        set { _pressOpacity = Self.sanitizeUnitClamped(newValue, min: 0.2, max: 1.0, fallback: Self.defaultPressOpacity) }
    }

    /// Delay in seconds between outgoing symbol exit and incoming symbol entry. Clamped to `[0, 0.15]`.
    public var symbolHandoffDelay: TimeInterval {
        get { _symbolHandoffDelay }
        set { _symbolHandoffDelay = Self.sanitizeInterval(newValue, max: 0.15, fallback: Self.defaultSymbolHandoffDelay) }
    }

    /// Delay in seconds after committing the Core Animation transaction before invoking the action closure.
    /// Clamped to `[0, 0.05]`. Set to `0` to invoke synchronously in the current run-loop turn.
    public var actionCommitDelay: TimeInterval {
        get { _actionCommitDelay }
        set { _actionCommitDelay = Self.sanitizeInterval(newValue, max: 0.05, fallback: Self.defaultActionCommitDelay) }
    }

    /// Reduce Motion resolution policy. Defaults to `.system`.
    public var reduceMotionBehavior: ControlReduceMotionBehavior

    /// Whether SwiftUI `PlayPauseButton` animates external `isPlaying` changes automatically
    /// (for example, keyboard media keys, Control Center, or remote commands).
    /// Defaults to `true`. Set to `false` for instant, non-animated external state changes.
    public var animatesExternalStateChanges: Bool = true

    public init(
        press: ControlSpringParameters = ControlSpringParameters(duration: 0.19, bounce: 0.12),
        cancel: ControlSpringParameters = ControlSpringParameters(duration: 0.40, bounce: 0.24),
        symbolExit: ControlSpringParameters = ControlSpringParameters(duration: 0.19, bounce: 0.12),
        symbolEnter: ControlSpringParameters = ControlSpringParameters(duration: 0.45, bounce: 0.40),
        skipRelease: ControlSpringParameters = ControlSpringParameters(duration: 0.60, bounce: 0.40),
        skipRelay: ControlSpringParameters = ControlSpringParameters(duration: 0.48, bounce: 0.45),
        playPausePressScale: CGFloat = 0.56,
        skipPressScale: CGFloat = 0.84,
        pressOpacity: CGFloat = 0.88,
        symbolHandoffDelay: TimeInterval = 0.04,
        actionCommitDelay: TimeInterval = 0.016,
        reduceMotionBehavior: ControlReduceMotionBehavior = .system
    ) {
        self.press = press
        self.cancel = cancel
        self.symbolExit = symbolExit
        self.symbolEnter = symbolEnter
        self.skipRelease = skipRelease
        self.skipRelay = skipRelay
        self._playPausePressScale = Self.sanitizeUnitClamped(playPausePressScale, min: 0.2, max: 1.0, fallback: Self.defaultPlayPausePressScale)
        self._skipPressScale = Self.sanitizeUnitClamped(skipPressScale, min: 0.2, max: 1.0, fallback: Self.defaultSkipPressScale)
        self._pressOpacity = Self.sanitizeUnitClamped(pressOpacity, min: 0.2, max: 1.0, fallback: Self.defaultPressOpacity)
        self._symbolHandoffDelay = Self.sanitizeInterval(symbolHandoffDelay, max: 0.15, fallback: Self.defaultSymbolHandoffDelay)
        self._actionCommitDelay = Self.sanitizeInterval(actionCommitDelay, max: 0.05, fallback: Self.defaultActionCommitDelay)
        self.reduceMotionBehavior = reduceMotionBehavior
    }

    /// Standard 1.0 default motion configuration with restrained bounce for crisp rapid-tap redirection.
    public static let standard = ControlMotionConfiguration()

    /// Each button family keeps its own timing ratios. Both skip directions
    /// share a physical rebound and a separately timed arrow relay.
    public static func tuned(
        playPause: ControlSpringParameters = standard.symbolEnter,
        skipRelease: ControlSpringParameters = standard.skipRelease,
        skipRelay: ControlSpringParameters = standard.skipRelay
    ) -> Self {
        func adjusted(_ base: ControlSpringParameters, from reference: ControlSpringParameters,
                      to target: ControlSpringParameters) -> ControlSpringParameters {
            .init(duration: base.duration * (target.duration / reference.duration),
                  bounce: base.bounce + (target.bounce - reference.bounce))
        }
        var motion = standard
        motion.press = adjusted(standard.press, from: standard.symbolEnter, to: playPause)
        motion.cancel = adjusted(standard.cancel, from: standard.symbolEnter, to: playPause)
        motion.symbolExit = adjusted(standard.symbolExit, from: standard.symbolEnter, to: playPause)
        motion.symbolEnter = playPause
        motion.skipRelease = skipRelease
        motion.skipRelay = skipRelay
        let press = adjusted(standard.press, from: standard.skipRelease, to: skipRelease)
        let cancel = adjusted(standard.cancel, from: standard.skipRelease, to: skipRelease)
        motion.skipPress = press == motion.press ? nil : press
        motion.skipCancel = cancel == motion.cancel ? nil : cancel
        return motion
    }

    private static func sanitizeUnitClamped(
        _ value: CGFloat,
        min minVal: CGFloat,
        max maxVal: CGFloat,
        fallback: CGFloat
    ) -> CGFloat {
        guard value.isFinite else { return fallback }
        return Swift.min(Swift.max(value, minVal), maxVal)
    }

    private static func sanitizeInterval(
        _ value: TimeInterval,
        max maxVal: TimeInterval,
        fallback: TimeInterval
    ) -> TimeInterval {
        guard value.isFinite else { return fallback }
        return Swift.min(Swift.max(value, 0), maxVal)
    }
}
