import Foundation

/// Media-domain time interval in seconds (`Double`).
///
/// Explicitly distinguishes four states:
/// - **Open** (`end == nil`, `start >= 0`): source did not provide an end time (e.g. unclosed LRC line).
/// - **Zero-duration** (`end == start`, `start >= 0`): source explicitly declared zero duration.
/// - **Closed** (`end > start`, finite non-negative): normal interval `[start, end)`.
/// - **Malformed** (`NaN`, `±Infinity`, negative `start`, or `end < start`): invalid source timestamp.
public struct LyricRange: Equatable, Hashable, Codable, Sendable {
    public var start: Double
    public var end: Double?

    public init(start: Double, end: Double? = nil) {
        self.start = start
        self.end = end
    }

    public init(_ start: Double, _ end: Double? = nil) {
        self.start = start
        self.end = end
    }

    /// True when `start` is finite and non-negative and no end time was provided (`end == nil`).
    public var isOpen: Bool {
        start.isFinite && start >= 0 && end == nil
    }

    /// True when both `start` and `end` are finite, non-negative, and `end >= start`.
    public var isClosed: Bool {
        guard start.isFinite, start >= 0, let end, end.isFinite else { return false }
        return end >= start
    }

    /// True when the interval is closed and `end == start`.
    public var isZeroDuration: Bool {
        guard isClosed, let end else { return false }
        return end == start
    }

    /// True when `start` or `end` is non-finite, negative, or inverted (`end < start`).
    public var isMalformed: Bool {
        if !start.isFinite || start < 0 { return true }
        if let end { return !end.isFinite || end < start }
        return false
    }

    /// True when the range is either legally open or legally closed.
    public var isValid: Bool {
        !isMalformed
    }

    /// Duration in seconds for closed intervals; `nil` when open or malformed.
    public var duration: Double? {
        guard isClosed, let end else { return nil }
        return end - start
    }

    /// Half-open membership `[start, end)`. Open or malformed intervals return `false`.
    public func contains(_ time: Double) -> Bool {
        guard isClosed, let end, time.isFinite else { return false }
        return start <= time && time < end
    }
}
