import CoreGraphics
import Foundation

/// Direction of a skip transport button.
public enum SkipDirection: String, CaseIterable, Hashable, Codable, Sendable {
    case previous
    case next
}

/// Geometry metrics for transport control buttons.
///
/// The interactive hit target (`hitSize`) and painted symbol stages
/// (`playSymbolSize`, `skipSymbolSize`) are intentionally decoupled so compact
/// symbols can still provide comfortable pointer or touch targets.
public struct ControlMetrics: Equatable, Hashable, Sendable {
    #if os(iOS)
    private static let defaultHitSize: CGFloat = 44
    private static let defaultPlaySymbolSize: CGFloat = 22
    private static let defaultSkipSymbolSize: CGFloat = 38
    private static let defaultSpacing: CGFloat = 16
    #else
    private static let defaultHitSize: CGFloat = 36
    private static let defaultPlaySymbolSize: CGFloat = 20
    private static let defaultSkipSymbolSize: CGFloat = 35
    private static let defaultSpacing: CGFloat = 12
    #endif
    private static let defaultHitSlop: CGFloat = 8

    private var _hitSize: CGFloat
    private var _playSymbolSize: CGFloat
    private var _skipSymbolSize: CGFloat
    private var _spacing: CGFloat
    private var _hitSlop: CGFloat

    /// Square interactive hit target side length in points. Clamped to `>= 1`.
    public var hitSize: CGFloat {
        get { _hitSize }
        set { _hitSize = Self.sanitizePositive(newValue, fallback: Self.defaultHitSize) }
    }

    /// Square stage side length for play and pause symbols in points. Clamped to `>= 1`.
    public var playSymbolSize: CGFloat {
        get { _playSymbolSize }
        set { _playSymbolSize = Self.sanitizePositive(newValue, fallback: Self.defaultPlaySymbolSize) }
    }

    /// Square stage side length for the three-arrow skip relay in points. Clamped to `>= 1`.
    ///
    /// Because a single skip arrow occupies roughly 60% of its `134 x 134` viewBox,
    /// this value is typically larger than `playSymbolSize`.
    public var skipSymbolSize: CGFloat {
        get { _skipSymbolSize }
        set { _skipSymbolSize = Self.sanitizePositive(newValue, fallback: Self.defaultSkipSymbolSize) }
    }

    /// Horizontal spacing between adjacent buttons in `TransportControls` in points. Clamped to `>= 0`.
    public var spacing: CGFloat {
        get { _spacing }
        set { _spacing = Self.sanitizeNonNegative(newValue, fallback: Self.defaultSpacing) }
    }

    /// Outward pointer/touch drag tolerance in points before a press cancels. Clamped to `>= 0`.
    public var hitSlop: CGFloat {
        get { _hitSlop }
        set { _hitSlop = Self.sanitizeNonNegative(newValue, fallback: Self.defaultHitSlop) }
    }

    public init(
        hitSize: CGFloat,
        playSymbolSize: CGFloat,
        skipSymbolSize: CGFloat,
        spacing: CGFloat = 12,
        hitSlop: CGFloat = 8
    ) {
        self._hitSize = Self.sanitizePositive(hitSize, fallback: Self.defaultHitSize)
        self._playSymbolSize = Self.sanitizePositive(playSymbolSize, fallback: Self.defaultPlaySymbolSize)
        self._skipSymbolSize = Self.sanitizePositive(skipSymbolSize, fallback: Self.defaultSkipSymbolSize)
        self._spacing = Self.sanitizeNonNegative(spacing, fallback: Self.defaultSpacing)
        self._hitSlop = Self.sanitizeNonNegative(hitSlop, fallback: Self.defaultHitSlop)
    }

    /// Platform-adaptive default metrics:
    /// - macOS: 36 pt hit target / 20 pt play / 35 pt skip / 12 pt spacing
    /// - iOS / iPadOS: 44 pt hit target / 22 pt play / 38 pt skip / 16 pt spacing
    public static var regular: ControlMetrics {
        ControlMetrics(
            hitSize: defaultHitSize,
            playSymbolSize: defaultPlaySymbolSize,
            skipSymbolSize: defaultSkipSymbolSize,
            spacing: defaultSpacing,
            hitSlop: defaultHitSlop
        )
    }

    /// Compact toolbar / mini-bar metrics: 26 pt hit / 18 pt play / 28 pt skip / 12 pt spacing.
    public static let compact = ControlMetrics(
        hitSize: 26,
        playSymbolSize: 18,
        skipSymbolSize: 28,
        spacing: 12,
        hitSlop: 8
    )

    /// Large fullscreen / console metrics: 48 pt hit / 26 pt play / 46 pt skip / 20 pt spacing.
    public static let large = ControlMetrics(
        hitSize: 48,
        playSymbolSize: 26,
        skipSymbolSize: 46,
        spacing: 20,
        hitSlop: 8
    )

    /// Returns metrics with all geometric fields scaled by `factor`.
    /// `hitSlop` is preserved at no less than `4 pt`.
    public func scaled(by factor: CGFloat) -> ControlMetrics {
        guard factor.isFinite else { return self }
        let safeFactor = max(0, factor)
        return ControlMetrics(
            hitSize: _hitSize * safeFactor,
            playSymbolSize: _playSymbolSize * safeFactor,
            skipSymbolSize: _skipSymbolSize * safeFactor,
            spacing: _spacing * safeFactor,
            hitSlop: max(4, _hitSlop * safeFactor)
        )
    }

    private static func sanitizePositive(_ value: CGFloat, fallback: CGFloat) -> CGFloat {
        guard value.isFinite else { return fallback }
        return max(1, value)
    }

    private static func sanitizeNonNegative(_ value: CGFloat, fallback: CGFloat) -> CGFloat {
        guard value.isFinite else { return fallback }
        return max(0, value)
    }
}
