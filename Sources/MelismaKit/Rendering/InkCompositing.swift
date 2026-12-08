// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import Foundation

/// Premultiplied ink composition, independent of the surface backdrop.
///
/// The Metal glyph fragment shader evaluates the same formula per pixel with a
/// continuous sweep weight; this CPU form is the reference used by tests and by
/// hosts that need to predict a glyph's final colour.
func compositeInk(base: LyricsColor, highlight: LyricsColor, baseAlpha: Double, highlightAlpha: Double, mode: LyricsBlendMode) -> LyricsColor {
    let da = Curves.clamp(baseAlpha * base.alpha)
    let sa = Curves.clamp(highlightAlpha * highlight.alpha)
    let alpha = mode == .plusLighter ? min(1, sa + da) : sa + da * (1 - sa)
    func blendRGB(_ d: Double, _ s: Double) -> Double {
        switch mode {
        case .normal, .saturation:
            return s
        case .plusLighter:
            return min(1, d + s)
        case .plusDarker:
            return max(0, d + s - 1)
        case .multiply:
            return d * s
        case .screen:
            return d + s - d * s
        case .overlay:
            return d < 0.5 ? (2 * d * s) : (1 - 2 * (1 - d) * (1 - s))
        case .darken:
            return min(d, s)
        case .lighten:
            return max(d, s)
        case .colorDodge:
            if d <= 0 { return 0 }
            if s >= 1 { return 1 }
            return min(1, d / (1 - s))
        }
    }
    func channel(_ d: Double, _ s: Double) -> Double {
        guard alpha > 0 else { return 0 }
        if mode == .plusLighter { return min(alpha, s * sa + d * da) / alpha }
        if mode == .normal || mode == .saturation {
            return (s * sa + d * da * (1 - sa)) / alpha
        }
        let b = blendRGB(d, s)
        return (b * sa * da + s * sa * (1 - da) + d * da * (1 - sa)) / alpha
    }
    return LyricsColor(
        channel(base.red, highlight.red),
        channel(base.green, highlight.green),
        channel(base.blue, highlight.blue),
        alpha: alpha,
        displayP3: base.usesDisplayP3 || highlight.usesDisplayP3
    )
}
