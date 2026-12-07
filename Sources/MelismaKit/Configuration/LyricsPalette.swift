// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import CoreGraphics
import Foundation

/// Platform-independent RGBA color value with optional Display P3 gamut.
public struct LyricsColor: Equatable, Hashable, Codable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double
    public var usesDisplayP3: Bool

    public init(_ red: Double, _ green: Double, _ blue: Double, alpha: Double = 1, displayP3: Bool = false) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
        self.usesDisplayP3 = displayP3
    }

    public static let white = Self(1, 1, 1, alpha: 1)
    public static let black = Self(0, 0, 0, alpha: 1)
    public static let clear = Self(0, 0, 0, alpha: 0)

    /// Clamped, finite color components safe for Core Graphics and Core Animation.
    var sanitized: Self {
        func clamp01(_ value: Double) -> Double {
            guard value.isFinite else { return 0 }
            return min(1, max(0, value))
        }
        return Self(
            clamp01(red),
            clamp01(green),
            clamp01(blue),
            alpha: clamp01(alpha),
            displayP3: usesDisplayP3
        )
    }

    var cgColor: CGColor {
        let c = sanitized
        return c.usesDisplayP3
            ? PlatformColor.displayP3(c.red, c.green, c.blue, c.alpha)
            : PlatformColor.srgb(c.red, c.green, c.blue, c.alpha)
    }

    func withAlpha(_ alpha: Double) -> Self {
        var copy = self
        copy.alpha = alpha
        return copy
    }

    func blended(toward other: Self, amount: Double) -> Self {
        let t = min(1, max(0, amount.isFinite ? amount : 0))
        let a = sanitized
        let b = other.sanitized
        return Self(
            a.red + (b.red - a.red) * t,
            a.green + (b.green - a.green) * t,
            a.blue + (b.blue - a.blue) * t,
            alpha: a.alpha + (b.alpha - a.alpha) * t,
            displayP3: a.usesDisplayP3 || b.usesDisplayP3
        )
    }
}

/// Semantic color palette for lyric ink channels, sub-lines, glow, and footer text.
public struct LyricsPalette: Equatable, Hashable, Codable, Sendable {
    public var mainActive: LyricsColor
    public var mainInactive: LyricsColor
    /// Inactive main ink color when rendering a line-timed document. When `nil`, `mainInactive` is used.
    public var lineTimingInactive: LyricsColor?
    /// Color for translation and romanization sub-lines.
    public var secondary: LyricsColor
    /// Sub-line color for inactive line-timed rows. When `nil`, `secondary` is used.
    public var lineTimingSecondary: LyricsColor?
    public var backgroundActive: LyricsColor
    public var backgroundInactive: LyricsColor
    public var backgroundKaraoke: LyricsColor
    public var emphasisGlow: LyricsColor
    public var footer: LyricsColor
    public var backgroundBaseOpacity: Double
    public var backgroundKaraokeOpacity: Double

    public init(
        mainActive: LyricsColor = .white,
        mainInactive: LyricsColor = LyricsColor(1, 1, 1, alpha: 0.42),
        lineTimingInactive: LyricsColor? = nil,
        secondary: LyricsColor = LyricsColor(1, 1, 1, alpha: 0.56),
        lineTimingSecondary: LyricsColor? = nil,
        backgroundActive: LyricsColor = LyricsColor(1, 1, 1, alpha: 0.72),
        backgroundInactive: LyricsColor = LyricsColor(1, 1, 1, alpha: 0.36),
        backgroundKaraoke: LyricsColor = LyricsColor(1, 1, 1, alpha: 0.84),
        emphasisGlow: LyricsColor = .white,
        footer: LyricsColor = LyricsColor(1, 1, 1, alpha: 0.34),
        backgroundBaseOpacity: Double = 0.36,
        backgroundKaraokeOpacity: Double = 0.52
    ) {
        self.mainActive = mainActive
        self.mainInactive = mainInactive
        self.lineTimingInactive = lineTimingInactive
        self.secondary = secondary
        self.lineTimingSecondary = lineTimingSecondary
        self.backgroundActive = backgroundActive
        self.backgroundInactive = backgroundInactive
        self.backgroundKaraoke = backgroundKaraoke
        self.emphasisGlow = emphasisGlow
        self.footer = footer
        self.backgroundBaseOpacity = backgroundBaseOpacity
        self.backgroundKaraokeOpacity = backgroundKaraokeOpacity
    }

    /// Out-of-the-box dark-surface palette (also suitable over dark artwork backdrops).
    public static let dark = Self(
        mainActive: .white,
        mainInactive: LyricsColor(1, 1, 1, alpha: 0.42),
        lineTimingInactive: nil,
        secondary: LyricsColor(1, 1, 1, alpha: 0.56),
        lineTimingSecondary: nil,
        backgroundActive: LyricsColor(1, 1, 1, alpha: 0.74),
        backgroundInactive: LyricsColor(1, 1, 1, alpha: 0.38),
        backgroundKaraoke: LyricsColor(1, 1, 1, alpha: 0.86),
        emphasisGlow: .white,
        footer: LyricsColor(1, 1, 1, alpha: 0.34),
        backgroundBaseOpacity: 0.36,
        backgroundKaraokeOpacity: 0.52
    )

    /// Out-of-the-box light-surface palette for light-mode windows and sheets.
    public static let light = Self(
        mainActive: LyricsColor(0.08, 0.09, 0.11, alpha: 0.96),
        mainInactive: LyricsColor(0.10, 0.11, 0.14, alpha: 0.38),
        lineTimingInactive: nil,
        secondary: LyricsColor(0.10, 0.11, 0.14, alpha: 0.54),
        lineTimingSecondary: nil,
        backgroundActive: LyricsColor(0.10, 0.11, 0.14, alpha: 0.72),
        backgroundInactive: LyricsColor(0.10, 0.11, 0.14, alpha: 0.34),
        backgroundKaraoke: LyricsColor(0.08, 0.09, 0.11, alpha: 0.84),
        emphasisGlow: LyricsColor(0.08, 0.09, 0.11, alpha: 0.28),
        footer: LyricsColor(0.10, 0.11, 0.14, alpha: 0.38),
        backgroundBaseOpacity: 0.34,
        backgroundKaraokeOpacity: 0.52
    )

    var effectiveLineTimingInactive: LyricsColor {
        lineTimingInactive ?? mainInactive
    }

    var effectiveLineTimingSecondary: LyricsColor {
        lineTimingSecondary ?? secondary
    }

    var sanitizedBackgroundBaseOpacity: Double {
        backgroundBaseOpacity.isFinite ? min(1, max(0, backgroundBaseOpacity)) : 0.36
    }

    var sanitizedBackgroundKaraokeOpacity: Double {
        backgroundKaraokeOpacity.isFinite ? min(1, max(0, backgroundKaraokeOpacity)) : 0.52
    }
}
