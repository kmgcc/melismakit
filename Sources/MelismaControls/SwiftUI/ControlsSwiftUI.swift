#if canImport(SwiftUI)
import SwiftUI

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

private struct ControlFeedbackEventKey: EnvironmentKey {
    static let defaultValue: ControlFeedbackEvent? = nil
}

extension EnvironmentValues {
    var controlFeedbackEvent: ControlFeedbackEvent? {
        get { self[ControlFeedbackEventKey.self] }
        set { self[ControlFeedbackEventKey.self] = newValue }
    }
}

public extension View {
    /// Triggers one-shot press/relay feedback on nested `MelismaControls` views whenever `event` changes.
    ///
    /// Pass a new `ControlFeedbackEvent` (for example `.next()`, `.previous()`, or `.playPause()`)
    /// only for user-initiated external actions such as keyboard media keys, Control Center, or
    /// headphone remotes. Leave `event` unchanged for automatic transitions such as advancing
    /// when a track ends naturally.
    func controlFeedback(_ event: ControlFeedbackEvent?) -> some View {
        environment(\.controlFeedbackEvent, event)
    }
}

/// Declarative SwiftUI Play/Pause morphing button backed directly by `PlayPauseButtonView`.
///
/// Holds zero `@State` animation drivers; all springs, 40 ms handoff choreography, and
/// pointer/touch state transitions execute natively in Core Animation.
@MainActor
public struct PlayPauseButton: View {
    private let isPlaying: Bool
    private let isEnabled: Bool
    private let configuration: ControlConfiguration
    private let action: () -> Void

    @Environment(\.isEnabled) private var environmentIsEnabled
    @Environment(\.accessibilityReduceMotion) private var environmentReduceMotion
    @Environment(\.controlFeedbackEvent) private var feedbackEvent

    public init(
        isPlaying: Bool,
        isEnabled: Bool = true,
        configuration: ControlConfiguration = .standard,
        action: @escaping () -> Void
    ) {
        self.isPlaying = isPlaying
        self.isEnabled = isEnabled
        self.configuration = configuration
        self.action = action
    }

    public var body: some View {
        let effectiveEnabled = isEnabled && environmentIsEnabled
        let side = configuration.metrics.hitSize

        PlayPauseButtonRepresentable(
            isPlaying: isPlaying,
            isEnabled: effectiveEnabled,
            configuration: configuration,
            reduceMotion: environmentReduceMotion,
            feedbackEvent: feedbackEvent,
            action: action
        )
        .frame(width: side, height: side)
        .blendMode(effectiveEnabled ? configuration.style.blendMode.swiftUIBlendMode : .normal)
    }
}

/// Declarative SwiftUI Previous/Next skip button backed directly by `SkipButtonView`.
///
/// Holds zero `@State` animation drivers; the 120 Hz three-arrow vector relay runs natively
/// on the Core Animation Render Server.
@MainActor
public struct SkipButton: View {
    private let direction: SkipDirection
    private let isEnabled: Bool
    private let configuration: ControlConfiguration
    private let action: () -> Void

    @Environment(\.isEnabled) private var environmentIsEnabled
    @Environment(\.accessibilityReduceMotion) private var environmentReduceMotion
    @Environment(\.controlFeedbackEvent) private var feedbackEvent

    public init(
        direction: SkipDirection,
        isEnabled: Bool = true,
        configuration: ControlConfiguration = .standard,
        action: @escaping () -> Void
    ) {
        self.direction = direction
        self.isEnabled = isEnabled
        self.configuration = configuration
        self.action = action
    }

    public var body: some View {
        let effectiveEnabled = isEnabled && environmentIsEnabled
        let side = configuration.metrics.hitSize

        SkipButtonRepresentable(
            direction: direction,
            isEnabled: effectiveEnabled,
            configuration: configuration,
            reduceMotion: environmentReduceMotion,
            feedbackEvent: feedbackEvent,
            action: action
        )
        .frame(width: side, height: side)
        .blendMode(effectiveEnabled ? configuration.style.blendMode.swiftUIBlendMode : .normal)
    }
}

/// Declarative SwiftUI three-button horizontal transport bar (`Previous`, `Play/Pause`, `Next`).
@MainActor
public struct TransportControls: View {
    private let isPlaying: Bool
    private let isEnabled: Bool
    private let canSkipPrevious: Bool
    private let canSkipNext: Bool
    private let configuration: ControlConfiguration
    private let onPrevious: () -> Void
    private let onPlayPause: () -> Void
    private let onNext: () -> Void

    @Environment(\.isEnabled) private var environmentIsEnabled

    public init(
        isPlaying: Bool,
        isEnabled: Bool = true,
        canSkipPrevious: Bool = true,
        canSkipNext: Bool = true,
        configuration: ControlConfiguration = .standard,
        onPrevious: @escaping () -> Void,
        onPlayPause: @escaping () -> Void,
        onNext: @escaping () -> Void
    ) {
        self.isPlaying = isPlaying
        self.isEnabled = isEnabled
        self.canSkipPrevious = canSkipPrevious
        self.canSkipNext = canSkipNext
        self.configuration = configuration
        self.onPrevious = onPrevious
        self.onPlayPause = onPlayPause
        self.onNext = onNext
    }

    public var body: some View {
        let effectiveEnabled = isEnabled && environmentIsEnabled
        let metrics = configuration.metrics

        HStack(spacing: metrics.spacing) {
            SkipButton(
                direction: .previous,
                isEnabled: effectiveEnabled && canSkipPrevious,
                configuration: configuration,
                action: onPrevious
            )
            PlayPauseButton(
                isPlaying: isPlaying,
                isEnabled: effectiveEnabled,
                configuration: configuration,
                action: onPlayPause
            )
            SkipButton(
                direction: .next,
                isEnabled: effectiveEnabled && canSkipNext,
                configuration: configuration,
                action: onNext
            )
        }
        .frame(
            width: metrics.hitSize * 3 + metrics.spacing * 2,
            height: metrics.hitSize
        )
    }
}

// MARK: - Platform Representables

@MainActor
private final class PlayPauseButtonCoordinator {
    var action: () -> Void
    var lastIsPlaying: Bool?
    var lastIsEnabled: Bool?
    var lastConfiguration: ControlConfiguration?
    var lastReduceMotion: Bool?
    var lastFeedbackEvent: ControlFeedbackEvent?
    private var hasInitializedFeedback = false

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func update(
        view: PlayPauseButtonView,
        isPlaying: Bool,
        isEnabled: Bool,
        configuration: ControlConfiguration,
        reduceMotion: Bool,
        colorAnimated: Bool,
        animateStateChange: Bool,
        feedbackEvent: ControlFeedbackEvent?
    ) {
        let feedbackChanged = hasInitializedFeedback && lastFeedbackEvent != feedbackEvent
        let needsUpdate = lastIsPlaying != isPlaying ||
            lastIsEnabled != isEnabled ||
            lastConfiguration != configuration ||
            lastReduceMotion != reduceMotion

        lastFeedbackEvent = feedbackEvent
        hasInitializedFeedback = true

        if needsUpdate {
            lastIsPlaying = isPlaying
            lastIsEnabled = isEnabled
            lastConfiguration = configuration
            lastReduceMotion = reduceMotion

            view.updateFromSwiftUI(
                isPlaying: isPlaying,
                isEnabled: isEnabled,
                configuration: configuration,
                reduceMotion: reduceMotion,
                colorAnimated: colorAnimated,
                animateStateChange: animateStateChange
            )
        }

        if feedbackChanged, let feedbackEvent, feedbackEvent.action == .playPause {
            view.triggerPressFeedback()
        }
    }
}

@MainActor
private final class SkipButtonCoordinator {
    var action: () -> Void
    var lastDirection: SkipDirection?
    var lastIsEnabled: Bool?
    var lastConfiguration: ControlConfiguration?
    var lastReduceMotion: Bool?
    var lastFeedbackEvent: ControlFeedbackEvent?
    private var hasInitializedFeedback = false

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func update(
        view: SkipButtonView,
        direction: SkipDirection,
        isEnabled: Bool,
        configuration: ControlConfiguration,
        reduceMotion: Bool,
        colorAnimated: Bool,
        feedbackEvent: ControlFeedbackEvent?
    ) {
        let feedbackChanged = hasInitializedFeedback && lastFeedbackEvent != feedbackEvent
        let needsUpdate = lastDirection != direction ||
            lastIsEnabled != isEnabled ||
            lastConfiguration != configuration ||
            lastReduceMotion != reduceMotion

        lastFeedbackEvent = feedbackEvent
        hasInitializedFeedback = true

        if needsUpdate {
            lastDirection = direction
            lastIsEnabled = isEnabled
            lastConfiguration = configuration
            lastReduceMotion = reduceMotion

            view.updateFromSwiftUI(
                direction: direction,
                isEnabled: isEnabled,
                configuration: configuration,
                reduceMotion: reduceMotion,
                colorAnimated: colorAnimated
            )
        }

        let targetAction: ControlFeedbackEvent.Action = direction == .previous ? .previous : .next
        if feedbackChanged, let feedbackEvent, feedbackEvent.action == targetAction {
            view.triggerPressFeedback()
        }
    }
}

#if os(macOS)
private struct PlayPauseButtonRepresentable: NSViewRepresentable {
    let isPlaying: Bool
    let isEnabled: Bool
    let configuration: ControlConfiguration
    let reduceMotion: Bool
    let feedbackEvent: ControlFeedbackEvent?
    let action: () -> Void

    func makeCoordinator() -> PlayPauseButtonCoordinator {
        PlayPauseButtonCoordinator(action: action)
    }

    func makeNSView(context: Context) -> PlayPauseButtonView {
        let coordinator = context.coordinator
        let view = PlayPauseButtonView(
            isPlaying: isPlaying,
            isEnabled: isEnabled,
            configuration: configuration,
            onToggle: { [weak coordinator] in
                coordinator?.action()
            }
        )
        coordinator.update(
            view: view,
            isPlaying: isPlaying,
            isEnabled: isEnabled,
            configuration: configuration,
            reduceMotion: reduceMotion,
            colorAnimated: false,
            animateStateChange: false,
            feedbackEvent: feedbackEvent
        )
        return view
    }

    func updateNSView(_ view: PlayPauseButtonView, context: Context) {
        let coordinator = context.coordinator
        coordinator.action = action
        let colorAnimated = context.transaction.animation != nil && !context.transaction.disablesAnimations
        let animateStateChange = configuration.motion.animatesExternalStateChanges && !context.transaction.disablesAnimations
        coordinator.update(
            view: view,
            isPlaying: isPlaying,
            isEnabled: isEnabled,
            configuration: configuration,
            reduceMotion: reduceMotion,
            colorAnimated: colorAnimated,
            animateStateChange: animateStateChange,
            feedbackEvent: feedbackEvent
        )
    }

    static func dismantleNSView(_ view: PlayPauseButtonView, coordinator: PlayPauseButtonCoordinator) {
        view.prepareForDismantle()
    }
}

private struct SkipButtonRepresentable: NSViewRepresentable {
    let direction: SkipDirection
    let isEnabled: Bool
    let configuration: ControlConfiguration
    let reduceMotion: Bool
    let feedbackEvent: ControlFeedbackEvent?
    let action: () -> Void

    func makeCoordinator() -> SkipButtonCoordinator {
        SkipButtonCoordinator(action: action)
    }

    func makeNSView(context: Context) -> SkipButtonView {
        let coordinator = context.coordinator
        let view = SkipButtonView(
            direction: direction,
            isEnabled: isEnabled,
            configuration: configuration,
            onTrigger: { [weak coordinator] in
                coordinator?.action()
            }
        )
        coordinator.update(
            view: view,
            direction: direction,
            isEnabled: isEnabled,
            configuration: configuration,
            reduceMotion: reduceMotion,
            colorAnimated: false,
            feedbackEvent: feedbackEvent
        )
        return view
    }

    func updateNSView(_ view: SkipButtonView, context: Context) {
        let coordinator = context.coordinator
        coordinator.action = action
        let colorAnimated = context.transaction.animation != nil && !context.transaction.disablesAnimations
        coordinator.update(
            view: view,
            direction: direction,
            isEnabled: isEnabled,
            configuration: configuration,
            reduceMotion: reduceMotion,
            colorAnimated: colorAnimated,
            feedbackEvent: feedbackEvent
        )
    }

    static func dismantleNSView(_ view: SkipButtonView, coordinator: SkipButtonCoordinator) {
        view.prepareForDismantle()
    }
}
#elseif os(iOS)
private struct PlayPauseButtonRepresentable: UIViewRepresentable {
    let isPlaying: Bool
    let isEnabled: Bool
    let configuration: ControlConfiguration
    let reduceMotion: Bool
    let feedbackEvent: ControlFeedbackEvent?
    let action: () -> Void

    func makeCoordinator() -> PlayPauseButtonCoordinator {
        PlayPauseButtonCoordinator(action: action)
    }

    func makeUIView(context: Context) -> PlayPauseButtonView {
        let coordinator = context.coordinator
        let view = PlayPauseButtonView(
            isPlaying: isPlaying,
            isEnabled: isEnabled,
            configuration: configuration,
            onToggle: { [weak coordinator] in
                coordinator?.action()
            }
        )
        coordinator.update(
            view: view,
            isPlaying: isPlaying,
            isEnabled: isEnabled,
            configuration: configuration,
            reduceMotion: reduceMotion,
            colorAnimated: false,
            animateStateChange: false,
            feedbackEvent: feedbackEvent
        )
        return view
    }

    func updateUIView(_ view: PlayPauseButtonView, context: Context) {
        let coordinator = context.coordinator
        coordinator.action = action
        let colorAnimated = context.transaction.animation != nil && !context.transaction.disablesAnimations
        let animateStateChange = configuration.motion.animatesExternalStateChanges && !context.transaction.disablesAnimations
        coordinator.update(
            view: view,
            isPlaying: isPlaying,
            isEnabled: isEnabled,
            configuration: configuration,
            reduceMotion: reduceMotion,
            colorAnimated: colorAnimated,
            animateStateChange: animateStateChange,
            feedbackEvent: feedbackEvent
        )
    }

    static func dismantleUIView(_ view: PlayPauseButtonView, coordinator: PlayPauseButtonCoordinator) {
        view.prepareForDismantle()
    }
}

private struct SkipButtonRepresentable: UIViewRepresentable {
    let direction: SkipDirection
    let isEnabled: Bool
    let configuration: ControlConfiguration
    let reduceMotion: Bool
    let feedbackEvent: ControlFeedbackEvent?
    let action: () -> Void

    func makeCoordinator() -> SkipButtonCoordinator {
        SkipButtonCoordinator(action: action)
    }

    func makeUIView(context: Context) -> SkipButtonView {
        let coordinator = context.coordinator
        let view = SkipButtonView(
            direction: direction,
            isEnabled: isEnabled,
            configuration: configuration,
            onTrigger: { [weak coordinator] in
                coordinator?.action()
            }
        )
        coordinator.update(
            view: view,
            direction: direction,
            isEnabled: isEnabled,
            configuration: configuration,
            reduceMotion: reduceMotion,
            colorAnimated: false,
            feedbackEvent: feedbackEvent
        )
        return view
    }

    func updateUIView(_ view: SkipButtonView, context: Context) {
        let coordinator = context.coordinator
        coordinator.action = action
        let colorAnimated = context.transaction.animation != nil && !context.transaction.disablesAnimations
        coordinator.update(
            view: view,
            direction: direction,
            isEnabled: isEnabled,
            configuration: configuration,
            reduceMotion: reduceMotion,
            colorAnimated: colorAnimated,
            feedbackEvent: feedbackEvent
        )
    }

    static func dismantleUIView(_ view: SkipButtonView, coordinator: SkipButtonCoordinator) {
        view.prepareForDismantle()
    }
}
#endif
#endif
