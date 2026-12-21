import Foundation

/// One-shot feedback token for user-initiated external transport commands such as
/// keyboard media keys, Control Center, Lock Screen, or headphone remotes.
///
/// Pass a newly created event to `.controlFeedback(_:)` in SwiftUI (or call
/// `TransportControlsView.triggerFeedback(_:includesHighlight:)` in AppKit/UIKit)
/// only for user-initiated actions. Leave it unchanged for automatic transitions
/// such as advancing to the next track when playback finishes naturally.
public struct ControlFeedbackEvent: Equatable, Hashable, Sendable {
    /// Target button for an external transport feedback animation.
    public enum Action: String, CaseIterable, Hashable, Codable, Sendable {
        case previous
        case playPause
        case next
    }

    /// Button that should play its press/relay feedback animation.
    public let action: Action

    /// Unique identifier distinguishing consecutive identical actions.
    public let id: UUID

    public init(_ action: Action, id: UUID = UUID()) {
        self.action = action
        self.id = id
    }

    public static func previous(id: UUID = UUID()) -> ControlFeedbackEvent {
        ControlFeedbackEvent(.previous, id: id)
    }

    public static func playPause(id: UUID = UUID()) -> ControlFeedbackEvent {
        ControlFeedbackEvent(.playPause, id: id)
    }

    public static func next(id: UUID = UUID()) -> ControlFeedbackEvent {
        ControlFeedbackEvent(.next, id: id)
    }
}
