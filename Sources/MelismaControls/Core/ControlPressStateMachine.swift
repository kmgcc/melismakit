import CoreGraphics
import Foundation

/// Phase of a pointer or touch press session.
internal enum ControlPressPhase: Equatable, Sendable {
    case idle
    case pressing
    case cancelledOutOfBounds
}

/// Side effect emitted by `ControlPressStateMachine`.
internal enum ControlPressEffect: Equatable, Sendable {
    case none
    case beginPress
    case cancelPress
    case commitAction
}

/// Deterministic press, drag-out slop cancel, and release state machine shared by all transport buttons.
internal struct ControlPressStateMachine: Equatable, Sendable {
    private(set) var phase: ControlPressPhase = .idle

    var isPressing: Bool {
        phase == .pressing
    }

    /// Begins a press session if the control is enabled and `point` lies within `bounds`.
    mutating func pointerDown(
        at point: CGPoint,
        in bounds: CGRect,
        isEnabled: Bool
    ) -> ControlPressEffect {
        guard isEnabled, Self.containsInclusive(point, in: bounds) else {
            return .none
        }
        phase = .pressing
        return .beginPress
    }

    /// Tracks pointer/touch movement. Once the pointer leaves `bounds.insetBy(-hitSlop)`,
    /// the session permanently cancels until pointer-up.
    mutating func pointerMoved(
        to point: CGPoint,
        in bounds: CGRect,
        hitSlop: CGFloat
    ) -> ControlPressEffect {
        switch phase {
        case .idle, .cancelledOutOfBounds:
            return .none
        case .pressing:
            let slopBounds = Self.expandedBounds(bounds, hitSlop: hitSlop)
            if Self.containsInclusive(point, in: slopBounds) {
                return .none
            } else {
                phase = .cancelledOutOfBounds
                return .cancelPress
            }
        }
    }

    /// Completes the press session, committing the action only if still actively pressing
    /// within the slop region while enabled.
    mutating func pointerUp(
        at point: CGPoint,
        in bounds: CGRect,
        hitSlop: CGFloat,
        isEnabled: Bool
    ) -> ControlPressEffect {
        switch phase {
        case .idle:
            return .none
        case .cancelledOutOfBounds:
            phase = .idle
            return .none
        case .pressing:
            phase = .idle
            guard isEnabled else {
                return .cancelPress
            }
            let slopBounds = Self.expandedBounds(bounds, hitSlop: hitSlop)
            if Self.containsInclusive(point, in: slopBounds) {
                return .commitAction
            } else {
                return .cancelPress
            }
        }
    }

    /// Cancels any active session due to system gesture interruption, disabling, or window detachment.
    mutating func cancel() -> ControlPressEffect {
        switch phase {
        case .idle:
            return .none
        case .pressing:
            phase = .idle
            return .cancelPress
        case .cancelledOutOfBounds:
            phase = .idle
            return .none
        }
    }

    private static func expandedBounds(_ bounds: CGRect, hitSlop: CGFloat) -> CGRect {
        let slop = hitSlop.isFinite ? max(0, hitSlop) : 0
        return bounds.insetBy(dx: -slop, dy: -slop)
    }

    private static func containsInclusive(_ point: CGPoint, in rect: CGRect) -> Bool {
        guard !rect.isNull, !rect.isEmpty,
              point.x.isFinite, point.y.isFinite,
              rect.minX.isFinite, rect.maxX.isFinite,
              rect.minY.isFinite, rect.maxY.isFinite else {
            return false
        }
        return point.x >= rect.minX &&
               point.x <= rect.maxX &&
               point.y >= rect.minY &&
               point.y <= rect.maxY
    }
}
