import Foundation

/// Accessibility labels exposed to VoiceOver for transport buttons.
public struct ControlAccessibilityLabels: Equatable, Hashable, Sendable {
    public var play: String
    public var pause: String
    public var previous: String
    public var next: String

    public init(
        play: String = "Play",
        pause: String = "Pause",
        previous: String = "Previous Track",
        next: String = "Next Track"
    ) {
        self.play = play
        self.pause = pause
        self.previous = previous
        self.next = next
    }

    public static let `default` = ControlAccessibilityLabels()
}

/// Complete top-level configuration for `MelismaControls` views.
public struct ControlConfiguration: Equatable, Hashable, Sendable {
    public var metrics: ControlMetrics
    public var style: ControlStyle
    public var motion: ControlMotionConfiguration
    public var accessibilityLabels: ControlAccessibilityLabels

    public init(
        metrics: ControlMetrics = .regular,
        style: ControlStyle = .standard,
        motion: ControlMotionConfiguration = .standard,
        accessibilityLabels: ControlAccessibilityLabels = .default
    ) {
        self.metrics = metrics
        self.style = style
        self.motion = motion
        self.accessibilityLabels = accessibilityLabels
    }

    public static var standard: ControlConfiguration {
        ControlConfiguration()
    }

    public static var compact: ControlConfiguration {
        ControlConfiguration(metrics: .compact)
    }
}
