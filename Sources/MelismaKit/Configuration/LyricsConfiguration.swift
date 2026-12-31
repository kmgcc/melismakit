import Foundation
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Semantic font weight for lyric typography, supporting both standard weights and CSS numeric weights (`100...900`).
public enum LyricsFontWeight: Equatable, Hashable, Codable, Sendable {
    case ultraLight
    case thin
    case light
    case regular
    case medium
    case semibold
    case bold
    case heavy
    case black
    /// Exact CSS weight, clamped to `100...900`.
    case css(Double)

    /// Resolved CSS numeric weight in `100...900`.
    public var resolvedCSSWeight: Double {
        switch self {
        case .ultraLight: return 100
        case .thin: return 200
        case .light: return 300
        case .regular: return 400
        case .medium: return 500
        case .semibold: return 600
        case .bold: return 700
        case .heavy: return 800
        case .black: return 900
        case .css(let value):
            guard value.isFinite else { return 400 }
            return min(900, max(100, value))
        }
    }

    var platformWeight: PlatformFont.Weight {
        let css = resolvedCSSWeight
        if css <= 150 { return .ultraLight }
        if css <= 250 { return .thin }
        if css <= 350 { return .light }
        if css <= 450 { return .regular }
        if css <= 550 { return .medium }
        if css <= 650 { return .semibold }
        if css <= 750 { return .bold }
        if css <= 850 { return .heavy }
        return .black
    }

    var coreTextSymbolicWeight: Double {
        let css = resolvedCSSWeight
        if css <= 400 {
            return ((css - 400) / 300) * 0.8
        }
        return ((css - 400) / 500) * 0.62
    }
}

/// Vertical anchor edge of the active lyric row aligned to `layout.focusPosition`.
public enum LyricsFocusAnchor: String, CaseIterable, Hashable, Codable, Sendable {
    /// Aligns the top edge of the active row to `focusPosition`.
    case top
    /// Aligns the vertical center of the active row to `focusPosition`.
    case center
    /// Aligns the bottom edge of the active row to `focusPosition`.
    case bottom
}

/// Physical alignment of each wrapped lyric row, independent of writing direction.
/// A duet document retains its authored left and right vocal lanes.
public enum LyricsHorizontalAlignment: String, CaseIterable, Hashable, Codable, Sendable {
    case left, center, right

    var unitAnchor: Double {
        switch self {
        case .left: return 0
        case .center: return 0.5
        case .right: return 1
        }
    }

    func rowOrigin(width: Double, in columnWidth: Double) -> Double {
        max(0, columnWidth - width) * unitAnchor
    }
}

/// Line-wrapping strategy for lyric rows.
/// `.automatic` packs lines naturally on compact mobile widths (`<= 500pt`) and
/// uses balanced paragraph wrapping on wider tablet/desktop layouts.
public enum LyricsLineWrapping: String, CaseIterable, Hashable, Codable, Sendable {
    case automatic, natural, balanced
}

/// Selects which channel pass is emitted for single- or dual-surface compositing.
public enum LyricsRenderPass: String, CaseIterable, Hashable, Codable, Sendable {
    /// Standard single-surface output.
    case all
    /// Base pass for dual-surface compositing (suppresses emphasis glow by default).
    case base
    /// Highlight pass layered above a blurred or tinted backdrop.
    case highlight
}

/// Surface or ink-channel compositing blend mode for Metal and SwiftUI rendering.
public enum LyricsBlendMode: String, CaseIterable, Hashable, Codable, Sendable {
    case normal
    case plusLighter
    case plusDarker
    case screen
    case overlay
    case lighten
    case darken
    case multiply
    case colorDodge
    case saturation
}

extension LyricsBlendMode {
    /// Index matching `lyrics_blend_rgb` in `LyricsMetal.metal`.
    var gpuIndex: Int32 {
        switch self {
        case .normal: return 0
        case .plusLighter: return 1
        case .plusDarker: return 2
        case .screen: return 3
        case .overlay: return 4
        case .lighten: return 5
        case .darken: return 6
        case .multiply: return 7
        case .colorDodge: return 8
        case .saturation: return 9
        }
    }
}

/// Per-ink-channel premultiplied blend configuration (supported on both macOS and iOS).
public struct LyricsChannelBlend: Equatable, Hashable, Codable, Sendable {
    public var inactive: LyricsBlendMode?
    public var current: LyricsBlendMode?
    public var highlight: LyricsBlendMode?

    public init(
        inactive: LyricsBlendMode? = nil,
        current: LyricsBlendMode? = nil,
        highlight: LyricsBlendMode? = nil
    ) {
        self.inactive = inactive
        self.current = current
        self.highlight = highlight
    }

    var isExplicit: Bool {
        inactive != nil || current != nil || highlight != nil
    }
}

/// Advanced compositing primitives for multi-surface or tinted-background integrations.
public struct LyricsCompositing: Equatable, Hashable, Codable, Sendable {
    public var renderPass: LyricsRenderPass = .all
    /// Indicates the lyrics are composited over an opaque host surface (uses foreground alpha transitions).
    public var isOpaqueSurface: Bool = false
    /// Surface-level blend mode. Applied via SwiftUI `.blendMode(...)` on `LyricsPlayer`
    /// (macOS and iOS) or directly inside the Metal compositing pass on `LyricsView` / `MelismaStage`.
    public var surfaceBlendMode: LyricsBlendMode = .plusLighter
    /// Cross-platform glyph ink channel blending (macOS and iOS).
    public var channelBlend = LyricsChannelBlend()

    public init(
        renderPass: LyricsRenderPass = .all,
        isOpaqueSurface: Bool = false,
        surfaceBlendMode: LyricsBlendMode = .plusLighter,
        channelBlend: LyricsChannelBlend = LyricsChannelBlend()
    ) {
        self.renderPass = renderPass
        self.isOpaqueSurface = isOpaqueSurface
        self.surfaceBlendMode = surfaceBlendMode
        self.channelBlend = channelBlend
    }
}

/// Highlight progression style for word-timed lyrics.
public enum LyricsHighlightMode: String, CaseIterable, Hashable, Codable, Sendable {
    /// Continuous gradient sweep across each word.
    case smooth
    /// Discrete step illumination per word without a moving sweep edge.
    case discrete
}

/// Masking mode applied to words flagged with `LyricWord.isObscene`.
public enum LyricsObscenityFilter: String, CaseIterable, Hashable, Codable, Sendable {
    /// Display words unmodified.
    case disabled
    /// Replace every character of the word with `content.obscenityMaskCharacter`.
    case full
    /// Keep the first and last characters and mask the interior.
    case partial
}

/// Lead-in timing preprocessing strategy for upcoming lyric lines.
public enum LyricsAdvanceStrategy: String, CaseIterable, Hashable, Codable, Sendable {
    /// Adaptive reverse-pass lead-in that smooths near switches without creating overlaps.
    case adaptive
    /// Conservative forward lead-in.
    case conservative
}

/// Scroll choreography used when synchronizing an explicit seek (`seek: true`).
public enum LyricsSeekMotion: String, CaseIterable, Hashable, Codable, Sendable {
    /// Jump the timeline and spring directly to the target row.
    case immediate
    /// Bidirectional staggered wave across visible rows (recommended for lyric row taps).
    case cascade
    /// Critically damped, bounce-free preview that temporarily clears blur while scrubbing.
    case preview
}

/// Automatic power-saving adjustments applied at render time while the system
/// is in Low Power Mode (`ProcessInfo.processInfo.isLowPowerModeEnabled`).
///
/// The authored `LyricsConfiguration` values are never mutated; adjustments are
/// overlaid only while Low Power Mode is active and lift automatically when the
/// system exits Low Power Mode.
public struct LyricsLowPowerBehavior: Equatable, Hashable, Codable, Sendable {
    /// Enables automatic Low Power Mode adaptation (default: `true`).
    public var isEnabled: Bool = true
    /// Disables depth-of-field blur on non-focused rows while in Low Power Mode (default: `true`).
    public var disablesBlur: Bool = true
    /// Disables long-syllable emphasis glow while in Low Power Mode (default: `true`).
    public var disablesGlow: Bool = true
    /// Frame rate cap in Hz applied while in Low Power Mode (`1...120`, default: `60`).
    /// Set to `nil` to keep `performance.fpsCap` unchanged. When `performance.fpsCap`
    /// is already a lower non-zero rate, the stricter cap wins.
    public var fpsCap: Int? = 60

    /// Default automatic Low Power Mode policy: disables blur and glow and caps refresh at 60 Hz.
    public static let automatic = LyricsLowPowerBehavior()
    /// Disables automatic Low Power Mode adaptation; the host controls all settings manually.
    public static let disabled = LyricsLowPowerBehavior(isEnabled: false)

    public init(
        isEnabled: Bool = true,
        disablesBlur: Bool = true,
        disablesGlow: Bool = true,
        fpsCap: Int? = 60
    ) {
        self.isEnabled = isEnabled
        self.disablesBlur = disablesBlur
        self.disablesGlow = disablesGlow
        self.fpsCap = fpsCap
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled, disablesBlur, disablesGlow, fpsCap
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self()
        self.init(
            isEnabled: try values.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? defaults.isEnabled,
            disablesBlur: try values.decodeIfPresent(Bool.self, forKey: .disablesBlur) ?? defaults.disablesBlur,
            disablesGlow: try values.decodeIfPresent(Bool.self, forKey: .disablesGlow) ?? defaults.disablesGlow,
            fpsCap: values.contains(.fpsCap)
                ? try values.decodeIfPresent(Int.self, forKey: .fpsCap)
                : defaults.fpsCap
        )
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(isEnabled, forKey: .isEnabled)
        try values.encode(disablesBlur, forKey: .disablesBlur)
        try values.encode(disablesGlow, forKey: .disablesGlow)
        // Encode `nil` explicitly as null so round-tripping distinguishes `fpsCap == nil`
        // from older payloads that omitted the key altogether.
        try values.encode(fpsCap, forKey: .fpsCap)
    }

    var resolvedFPSCap: Int? {
        guard let fpsCap, fpsCap > 0 else { return nil }
        return min(120, max(1, fpsCap))
    }
}

/// Complete, orthogonal 8-group configuration for `LyricsView` and `LyricsPlayer`.
///
/// Default values are immediately usable out of the box across macOS, iPadOS, and iOS,
/// adapting typography, spacing, and light/dark contrast automatically.
public struct LyricsConfiguration: Equatable, Codable, Sendable {
    /// Font family, size, and weight settings for primary, secondary, and background lyric rows.
    public struct Typography: Equatable, Hashable, Codable, Sendable {
        /// Primary Latin/default font family for main lyrics (including duet lead lines); `nil` uses the system font (SF Pro).
        public var fontFamily: String? = nil
        /// Optional CJK font family for main lyrics; `nil` delegates to system script fallback without hardcoding regional fonts.
        public var cjkFontFamily: String? = nil
        /// Main lyric font size in points (`10...160`); `nil` adapts responsively to viewport width.
        public var fontSize: Double? = nil
        /// Main lyric font weight; `nil` uses `.bold` on iOS and `.semibold` on macOS.
        public var fontWeight: LyricsFontWeight? = nil
        /// Translation / romanization font family; `nil` follows the primary lyric font.
        public var secondaryFontFamily: String? = nil
        /// Translation / romanization font size in points (`8...120`); `nil` derives `0.55 × resolvedFontSize`.
        public var secondaryFontSize: Double? = nil
        /// Translation / romanization font weight; `nil` uses `.semibold` on iOS and `.regular` on macOS.
        public var secondaryFontWeight: LyricsFontWeight? = nil
        /// Background vocal font family; `nil` follows the primary lyric font.
        public var backgroundFontFamily: String? = nil
        /// Background vocal font size in points (`8...120`); `nil` derives `max(10, 0.7 × resolvedFontSize)`.
        public var backgroundFontSize: Double? = nil
        /// Background vocal font weight; `nil` follows `resolvedFontWeight`.
        public var backgroundFontWeight: LyricsFontWeight? = nil

        public init(
            fontFamily: String? = nil,
            cjkFontFamily: String? = nil,
            fontSize: Double? = nil,
            fontWeight: LyricsFontWeight? = nil,
            secondaryFontFamily: String? = nil,
            secondaryFontSize: Double? = nil,
            secondaryFontWeight: LyricsFontWeight? = nil,
            backgroundFontFamily: String? = nil,
            backgroundFontSize: Double? = nil,
            backgroundFontWeight: LyricsFontWeight? = nil
        ) {
            self.fontFamily = fontFamily
            self.cjkFontFamily = cjkFontFamily
            self.fontSize = fontSize
            self.fontWeight = fontWeight
            self.secondaryFontFamily = secondaryFontFamily
            self.secondaryFontSize = secondaryFontSize
            self.secondaryFontWeight = secondaryFontWeight
            self.backgroundFontFamily = backgroundFontFamily
            self.backgroundFontSize = backgroundFontSize
            self.backgroundFontWeight = backgroundFontWeight
        }
    }

    /// Viewport focus alignment, insets, line wrapping, and interlude spacing settings.
    public struct Layout: Equatable, Hashable, Codable, Sendable {
        /// Relative vertical focus line position (`0...1`); `nil` adapts to viewport dimensions (`0.32`).
        public var focusPosition: Double? = nil
        /// Vertical anchor of the focused lyric row relative to `focusPosition`.
        public var focusAnchor: LyricsFocusAnchor = .top
        /// Fixed point offset applied after focus/scroll geometry without triggering a second spring.
        public var focusOffset: Double = 64.0
        /// Horizontal leading/trailing padding in points (`>= 0`); `nil` adapts responsively (`20pt` for `<= 500pt`, `max(10, resolvedFontSize)` otherwise).
        public var horizontalPadding: Double? = nil
        /// Aligns main, backing, translation and romanization rows; defaults to the left edge.
        /// Does not alter text direction, authored timing or the two vocal lanes of a duet.
        public var horizontalAlignment: LyricsHorizontalAlignment = .left
        public var lineWrapping: LyricsLineWrapping = .automatic
        /// Hides lines that have already finished during playback.
        public var hidesPassedLines: Bool = false
        /// Always positions background vocal rows after their main line.
        public var alwaysPostpositionsBackground: Bool = true
        /// Relative diameter scale of the three-dot interlude indicator (`0.2...3.0`).
        public var interludeDotScale: Double = 1.5

        public init(
            focusPosition: Double? = nil,
            focusAnchor: LyricsFocusAnchor = .top,
            focusOffset: Double = 64.0,
            horizontalPadding: Double? = nil,
            lineWrapping: LyricsLineWrapping = .automatic,
            hidesPassedLines: Bool = false,
            alwaysPostpositionsBackground: Bool = true,
            interludeDotScale: Double = 1.5
        ) {
            self.focusPosition = focusPosition
            self.focusAnchor = focusAnchor
            self.focusOffset = focusOffset
            self.horizontalPadding = horizontalPadding
            self.lineWrapping = lineWrapping
            self.hidesPassedLines = hidesPassedLines
            self.alwaysPostpositionsBackground = alwaysPostpositionsBackground
            self.interludeDotScale = interludeDotScale
        }

        /// Creates a layout with a physical horizontal alignment and otherwise default settings.
        public init(horizontalAlignment: LyricsHorizontalAlignment) {
            self.init()
            self.horizontalAlignment = horizontalAlignment
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                focusPosition: try values.decodeIfPresent(Double.self, forKey: .focusPosition),
                focusAnchor: try values.decode(LyricsFocusAnchor.self, forKey: .focusAnchor),
                focusOffset: try values.decode(Double.self, forKey: .focusOffset),
                horizontalPadding: try values.decodeIfPresent(Double.self, forKey: .horizontalPadding),
                lineWrapping: try values.decode(LyricsLineWrapping.self, forKey: .lineWrapping),
                hidesPassedLines: try values.decode(Bool.self, forKey: .hidesPassedLines),
                alwaysPostpositionsBackground: try values.decode(Bool.self, forKey: .alwaysPostpositionsBackground),
                interludeDotScale: try values.decode(Double.self, forKey: .interludeDotScale)
            )
            // 1.x presets predate horizontal alignment. Other fields keep their decoding contract.
            horizontalAlignment = try values.decodeIfPresent(LyricsHorizontalAlignment.self, forKey: .horizontalAlignment) ?? .left
        }
    }

    /// Ink palette, surface opacity, backdrop fill, and compositing blend settings.
    public struct Appearance: Equatable, Hashable, Codable, Sendable {
        /// Automatic ink follows the window, except on additive shared surfaces
        /// where it uses the light ink of the dark palette.
        public var palette: LyricsPalette? = nil
        /// Optional backdrop color composed behind lyric ink; `nil` is transparent.
        public var backdropColor: LyricsColor? = nil
        /// Overall lyric content opacity multiplier (`0...1`).
        public var contentOpacity: Double = 0.8
        /// Non-focused row opacity multiplier during playback (`0...1`).
        public var inactiveRowOpacity: Double = 0.8
        /// Advanced compositing primitives.
        public var compositing = LyricsCompositing()

        public init(
            palette: LyricsPalette? = nil,
            backdropColor: LyricsColor? = nil,
            contentOpacity: Double = 0.8,
            inactiveRowOpacity: Double = 0.8,
            compositing: LyricsCompositing = LyricsCompositing()
        ) {
            self.palette = palette
            self.backdropColor = backdropColor
            self.contentOpacity = contentOpacity
            self.inactiveRowOpacity = inactiveRowOpacity
            self.compositing = compositing
        }
    }

    /// Spring physics, cascade stagger, interlude slot choreography, and exit transition timings.
    public struct Motion: Equatable, Hashable, Codable, Sendable {
        public var isSpringEnabled: Bool = true
        /// Perceived position spring duration in seconds (`0.2...1.5`).
        public var springDuration: Double = 0.50
        /// Position spring bounce factor (`-0.25...3.25`).
        public var springBounce: Double = 0.6
        /// Adapts the spring and per-character emphasis to pauses and adjacent cue spacing.
        public var dynamicSpringDuration: Bool = true
        /// Low-level physical spring override; when set, bypasses `springDuration`/`springBounce` and dynamic scaling.
        public var customPositionSpring: SpringParameters? = nil
        /// Reflow spring used during resize and sub-line toggles (critically damped by default).
        public var resizeSpring = SpringParameters(mass: 1, damping: 22, stiffness: 120, isSoft: true)
        /// Per-row stagger interval for bidirectional seek cascades (`0...0.25` s).
        public var clickStagger: Double = 0.04
        /// Backing transition base (`0.05...1.5` s). Reveal takes 110% or longer with the row spring, collapse 85%, fade-out 60%.
        public var backgroundTransition: Double = 0.35
        /// Move the finished lyrics above the dots and retain their layout
        /// space until the next cue, even after the dots fade out.
        public var focusesInterludeSlot: Bool = true
        /// Cap a focused mid-song interlude at one plain lyric row (default: true).
        /// Ignored when `focusesInterludeSlot` is false. Set to `false` to preserve
        /// the previous lyric group's full height. On macOS and iOS/iPadOS,
        /// configure this value on any thread and apply it to the view on the main actor.
        public var compactsInterludeSlot: Bool = true
        /// Row exit fade duration (`0...1.5` s).
        public var exitFade: Double = 0.15
        /// Time from the start of row exit to the start of highlight fade.
        public var exitFadeDelay: Double = 0.08
        /// Time from the start of row exit to the start of blur.
        public var exitBlurDelay: Double = 0.2
        /// Outro exit travel spring duration in seconds (`0.2...1.5`), i.e. how long the
        /// lyrics take to travel out of the viewport once the last row has finished.
        public var outroExitDuration: Double = 1.2
        /// Minimum/maximum catch-up duration for word highlight completion at line exit.
        public var catchUpMinimum: Double = 0.12
        public var catchUpMaximum: Double = 0.28
        /// Cross-dissolve duration (fade-out + fade-in) in seconds when switching
        /// lyric lines under Reduce Motion (`0...1.5` s; default `0.30`).
        /// Set to `0` to switch immediately without fading.
        public var reduceMotionFadeDuration: Double = 0.30

        public init(
            isSpringEnabled: Bool = true,
            springDuration: Double = 0.50,
            springBounce: Double = 0.6,
            dynamicSpringDuration: Bool = true,
            customPositionSpring: SpringParameters? = nil,
            resizeSpring: SpringParameters = SpringParameters(mass: 1, damping: 22, stiffness: 120, isSoft: true),
            clickStagger: Double = 0.04,
            backgroundTransition: Double = 0.35,
            focusesInterludeSlot: Bool = true,
            exitFade: Double = 0.15,
            exitFadeDelay: Double = 0.08,
            exitBlurDelay: Double = 0.2,
            outroExitDuration: Double = 1.2,
            catchUpMinimum: Double = 0.12,
            catchUpMaximum: Double = 0.28
        ) {
            self.isSpringEnabled = isSpringEnabled
            self.springDuration = springDuration
            self.springBounce = springBounce
            self.dynamicSpringDuration = dynamicSpringDuration
            self.customPositionSpring = customPositionSpring
            self.resizeSpring = resizeSpring
            self.clickStagger = clickStagger
            self.backgroundTransition = backgroundTransition
            self.focusesInterludeSlot = focusesInterludeSlot
            self.exitFade = exitFade
            self.exitFadeDelay = exitFadeDelay
            self.exitBlurDelay = exitBlurDelay
            self.outroExitDuration = outroExitDuration
            self.catchUpMinimum = catchUpMinimum
            self.catchUpMaximum = catchUpMaximum
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let defaults = Self()
            self.init(
                isSpringEnabled: try values.decode(Bool.self, forKey: .isSpringEnabled),
                springDuration: try values.decode(Double.self, forKey: .springDuration),
                springBounce: try values.decode(Double.self, forKey: .springBounce),
                dynamicSpringDuration: try values.decode(Bool.self, forKey: .dynamicSpringDuration),
                customPositionSpring: try values.decodeIfPresent(SpringParameters.self, forKey: .customPositionSpring),
                resizeSpring: try values.decode(SpringParameters.self, forKey: .resizeSpring),
                clickStagger: try values.decode(Double.self, forKey: .clickStagger),
                backgroundTransition: try values.decode(Double.self, forKey: .backgroundTransition),
                focusesInterludeSlot: try values.decode(Bool.self, forKey: .focusesInterludeSlot),
                exitFade: try values.decode(Double.self, forKey: .exitFade),
                exitFadeDelay: try values.decodeIfPresent(Double.self, forKey: .exitFadeDelay) ?? defaults.exitFadeDelay,
                exitBlurDelay: try values.decodeIfPresent(Double.self, forKey: .exitBlurDelay) ?? defaults.exitBlurDelay,
                outroExitDuration: try values.decode(Double.self, forKey: .outroExitDuration),
                catchUpMinimum: try values.decode(Double.self, forKey: .catchUpMinimum),
                catchUpMaximum: try values.decode(Double.self, forKey: .catchUpMaximum)
            )
            compactsInterludeSlot = try values.decodeIfPresent(Bool.self, forKey: .compactsInterludeSlot)
                ?? defaults.compactsInterludeSlot
            reduceMotionFadeDuration = try values.decodeIfPresent(Double.self, forKey: .reduceMotionFadeDuration)
                ?? defaults.reduceMotionFadeDuration
        }
    }

    /// Sweep feathering, edge fades, depth-of-field blur, inactive row scale, emphasis lift, and glow settings.
    public struct Effects: Equatable, Hashable, Codable, Sendable {
        public var highlightMode: LyricsHighlightMode = .smooth
        /// Soft sweep gradient width as a multiple of primary font size (`0.05...2.0`).
        public var wordFadeWidth: Double = 1.0
        /// Fraction of the lyric viewport height over which ink fades from
        /// transparent at the top edge to full opacity. Range 0...0.5, zero disables.
        public var topEdgeFadeFraction: Double = 0.08
        /// Independent fade from the bottom edge, in the same units as the top.
        public var bottomEdgeFadeFraction: Double = 0.14
        /// Forces line-level timing presentation even for word-timed documents.
        public var forcesLineTiming: Bool = false
        /// Depth-of-field blur on non-focused rows.
        public var isBlurEnabled: Bool = true
        /// Base blur radius in points (`0...40`).
        public var blurRadius: Double = 1.25
        /// Blur added per row away from the focused one, in points (`0...8`).
        public var blurRowStep: Double = 1.25
        /// Maximum blur radius cap for distant rows in points (`>= blurRadius`, `<= 64`).
        public var maxBlurRadius: Double = 4.5
        /// Blur fade-in/out transition duration in seconds (`0...2.0`).
        public var blurTransition: Double = 0.42
        /// Reuse a row's filtered Metal texture while all filter inputs are unchanged.
        public var bakesSettledBlur: Bool = true
        /// Shrinks non-focused rows while playback is active.
        public var isInactiveRowScaleEnabled: Bool = true
        /// Scale of non-focused rows during playback (`0.80...1.0`); `1` matches the focused row.
        public var inactiveRowScale: Double = 0.98
        /// Long-syllable emphasis scale and vertical lift.
        public var isEmphasisEnabled: Bool = true
        /// Group adjacent syllables by token. Disable to use each authored time span independently.
        public var groupsEmphasisByWord: Bool = true
        /// Long-syllable emphasis glow.
        public var isGlowEnabled: Bool = true
        /// Glow spread (0...3). Shapes the core and tail together.
        public var glowRadiusScale: Double = 1
        /// Overall light exposure (0...6), applied after reconstruction.
        public var glowExposure: Double = 5

        // The reference curve at 1× has a 0.5 pt core and a 120 pt reach.
        // Spread changes the normalized spatial distribution, never exposure.
        var spread: Double { glowRadiusScale.isFinite ? min(3, max(0, glowRadiusScale)) : 1 }
        var glowSourceRadius: Double { max(0.001, 0.5 * spread * spread) }
        var glowTransition: Double { 3 - 0.85 * (spread - 1) }
        var glowFalloff: Double { 2.6 - 0.75 * (spread - 1) }
        var glowReach: Double { spread <= 1 ? 120 * spread : 120 + 40 * (spread - 1) }

        public init(
            highlightMode: LyricsHighlightMode = .smooth,
            wordFadeWidth: Double = 1.0,
            forcesLineTiming: Bool = false,
            isBlurEnabled: Bool = true,
            blurRadius: Double = 1.25,
            blurRowStep: Double = 1.25,
            maxBlurRadius: Double = 4.5,
            blurTransition: Double = 0.42,
            bakesSettledBlur: Bool = true,
            isInactiveRowScaleEnabled: Bool = true,
            inactiveRowScale: Double = 0.98,
            isEmphasisEnabled: Bool = true,
            groupsEmphasisByWord: Bool = true,
            isGlowEnabled: Bool = true,
            glowRadiusScale: Double = 1.0,
            glowExposure: Double = 5,
            topEdgeFadeFraction: Double = 0.08,
            bottomEdgeFadeFraction: Double = 0.14
        ) {
            self.highlightMode = highlightMode
            self.wordFadeWidth = wordFadeWidth
            self.topEdgeFadeFraction = topEdgeFadeFraction
            self.bottomEdgeFadeFraction = bottomEdgeFadeFraction
            self.forcesLineTiming = forcesLineTiming
            self.isBlurEnabled = isBlurEnabled
            self.blurRadius = blurRadius
            self.blurRowStep = blurRowStep
            self.maxBlurRadius = maxBlurRadius
            self.blurTransition = blurTransition
            self.bakesSettledBlur = bakesSettledBlur
            self.isInactiveRowScaleEnabled = isInactiveRowScaleEnabled
            self.inactiveRowScale = inactiveRowScale
            self.isEmphasisEnabled = isEmphasisEnabled
            self.groupsEmphasisByWord = groupsEmphasisByWord
            self.isGlowEnabled = isGlowEnabled
            self.glowRadiusScale = glowRadiusScale
            self.glowExposure = glowExposure
        }

        var resolvedEdgeFade: SIMD2<Float> {
            let defaults = Effects()
            func fraction(_ value: Double, fallback: Double) -> Float {
                Float(value.isFinite ? min(0.5, max(0, value)) : fallback)
            }
            return SIMD2(fraction(topEdgeFadeFraction, fallback: defaults.topEdgeFadeFraction),
                         fraction(bottomEdgeFadeFraction, fallback: defaults.bottomEdgeFadeFraction))
        }

        private enum LegacyGlowKeys: String, CodingKey {
            case glowReach, glowHaze, glowIntensity, glowFarRadius, glowNearIntensity, glowFarIntensity
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let defaults = Self()
            let legacy = try decoder.container(keyedBy: LegacyGlowKeys.self)
            let near = try legacy.decodeIfPresent(Double.self, forKey: .glowNearIntensity)
            let far = try legacy.decodeIfPresent(Double.self, forKey: .glowFarIntensity)
            let oldExposure = try legacy.decodeIfPresent(Double.self, forKey: .glowIntensity)
            let oldHaze = try legacy.decodeIfPresent(Double.self, forKey: .glowHaze)
            let oldFarRadius = try legacy.decodeIfPresent(Double.self, forKey: .glowFarRadius)
            // Keep the calibration used when these legacy controls were saved.
            let migratedExposure = near != nil || far != nil
                ? 1.25 * ((near ?? 0.35) + (far ?? 0.60)) / 0.95
                : oldExposure.map { 1.25 * $0 } ?? defaults.glowExposure
            let oldReach = try legacy.decodeIfPresent(Double.self, forKey: .glowReach)
            let hazeReach: Double? = oldHaze.map { 54 * (1.5 + 0.8 * $0) / 2.62 }
            let migratedReach = oldReach ?? oldFarRadius.map { $0 * 1.28 } ?? hazeReach
            let scale = try values.decodeIfPresent(Double.self, forKey: .glowRadiusScale) ?? defaults.glowRadiusScale
            // Older presets had an independent reach. Preserve its effective
            // distance by inverting the linked spread control.
            let spread = migratedReach.map { distance in
                let reach = min(200, min(200, max(16, distance)) * min(3, max(0, scale)))
                return reach <= 120 ? reach / 120 : 1 + (reach - 120) / 40
            } ?? scale
            self.init(
                highlightMode: try values.decode(LyricsHighlightMode.self, forKey: .highlightMode),
                wordFadeWidth: try values.decode(Double.self, forKey: .wordFadeWidth),
                forcesLineTiming: try values.decode(Bool.self, forKey: .forcesLineTiming),
                isBlurEnabled: try values.decode(Bool.self, forKey: .isBlurEnabled),
                blurRadius: try values.decode(Double.self, forKey: .blurRadius),
                blurRowStep: try values.decodeIfPresent(Double.self, forKey: .blurRowStep) ?? defaults.blurRowStep,
                maxBlurRadius: try values.decode(Double.self, forKey: .maxBlurRadius),
                blurTransition: try values.decode(Double.self, forKey: .blurTransition),
                bakesSettledBlur: try values.decode(Bool.self, forKey: .bakesSettledBlur),
                isInactiveRowScaleEnabled: try values.decodeIfPresent(Bool.self, forKey: .isInactiveRowScaleEnabled)
                    ?? defaults.isInactiveRowScaleEnabled,
                inactiveRowScale: try values.decodeIfPresent(Double.self, forKey: .inactiveRowScale)
                    ?? defaults.inactiveRowScale,
                isEmphasisEnabled: try values.decode(Bool.self, forKey: .isEmphasisEnabled),
                groupsEmphasisByWord: try values.decodeIfPresent(Bool.self, forKey: .groupsEmphasisByWord) ?? defaults.groupsEmphasisByWord,
                isGlowEnabled: try values.decode(Bool.self, forKey: .isGlowEnabled),
                glowRadiusScale: spread,
                glowExposure: try values.decodeIfPresent(Double.self, forKey: .glowExposure)
                    ?? min(6, max(0, migratedExposure)),
                topEdgeFadeFraction: try values.decodeIfPresent(Double.self, forKey: .topEdgeFadeFraction)
                    ?? defaults.topEdgeFadeFraction,
                bottomEdgeFadeFraction: try values.decodeIfPresent(Double.self, forKey: .bottomEdgeFadeFraction)
                    ?? defaults.bottomEdgeFadeFraction
            )
        }
    }

    /// Translation, romanization, Ruby, obscenity filtering, and footer visibility settings.
    public struct Content: Equatable, Hashable, Codable, Sendable {
        public var showsTranslation: Bool = true
        public var showsRomanization: Bool = true
        public var showsRuby: Bool = true
        /// Preferred translation BCP-47 language tag; `nil` matches `Locale.preferredLanguages`, then falls back to the first available translation.
        public var preferredTranslationLanguage: String? = nil
        /// Preferred romanization language tag; `nil` selects the first available romanization layer.
        public var preferredRomanizationLanguage: String? = nil
        public var obscenityFilter: LyricsObscenityFilter = .disabled
        public var obscenityMaskCharacter: String = "*"
        /// Optional footer text rendered below the last lyric line; empty or `nil` hides the footer.
        public var footerText: String? = nil

        public init(
            showsTranslation: Bool = true,
            showsRomanization: Bool = true,
            showsRuby: Bool = true,
            preferredTranslationLanguage: String? = nil,
            preferredRomanizationLanguage: String? = nil,
            obscenityFilter: LyricsObscenityFilter = .disabled,
            obscenityMaskCharacter: String = "*",
            footerText: String? = nil
        ) {
            self.showsTranslation = showsTranslation
            self.showsRomanization = showsRomanization
            self.showsRuby = showsRuby
            self.preferredTranslationLanguage = preferredTranslationLanguage
            self.preferredRomanizationLanguage = preferredRomanizationLanguage
            self.obscenityFilter = obscenityFilter
            self.obscenityMaskCharacter = obscenityMaskCharacter
            self.footerText = footerText
        }
    }

    /// Timing offset, lead-in, gap bridging, and parallel-line highlight rules.
    public struct TimingBehavior: Equatable, Hashable, Codable, Sendable {
        /// Enables presentation lead-in preprocessing (does not disable `bridgeShortGap`).
        public var isLeadInEnabled: Bool = true
        public var advanceStrategy: LyricsAdvanceStrategy = .adaptive
        /// Per-track static offset in seconds (`-20...20`); positive delays lyrics, negative advances.
        public var trackOffset: Double = 0
        /// Smooth karaoke sweep only, in seconds (-2...2). Positive samples ahead.
        public var highlightAdvance: Double = 0
        /// Offset applied exclusively to reported seek times on row tap/long-press.
        public var seekOffset: Double = 0
        /// Near-switch line lead-in in seconds (`0...2.0`).
        public var leadIn: Double = 0.6
        /// Maximum gap considered a near switch in seconds (`0...1.0`).
        public var nearSwitchGap: Double = 0.16
        /// Maximum short inter-line gap to bridge (`0...3.5` s); active even when `isLeadInEnabled == false`.
        public var bridgeShortGap: Double = 1.0
        /// Let attached vocals sing through rests, but yield at the next visual cue.
        /// Disable to allow their full duration to hold the group in focus.
        public var backgroundYieldsToNextLine: Bool = true
        /// Preserves completed parallel foreground highlight until the group concludes.
        public var preservesCompletedParallelHighlight: Bool = true
        /// Bounded forward anticipation through inter-word gaps (`0...0.5` s).
        public var highlightAnticipation: Double = 0.20

        public init(
            isLeadInEnabled: Bool = true,
            advanceStrategy: LyricsAdvanceStrategy = .adaptive,
            trackOffset: Double = 0,
            highlightAdvance: Double = 0,
            seekOffset: Double = 0,
            leadIn: Double = 0.6,
            nearSwitchGap: Double = 0.16,
            bridgeShortGap: Double = 1.0,
            backgroundYieldsToNextLine: Bool = true,
            preservesCompletedParallelHighlight: Bool = true,
            highlightAnticipation: Double = 0.20
        ) {
            self.isLeadInEnabled = isLeadInEnabled
            self.advanceStrategy = advanceStrategy
            self.trackOffset = trackOffset
            self.highlightAdvance = highlightAdvance
            self.seekOffset = seekOffset
            self.leadIn = leadIn
            self.nearSwitchGap = nearSwitchGap
            self.bridgeShortGap = bridgeShortGap
            self.backgroundYieldsToNextLine = backgroundYieldsToNextLine
            self.preservesCompletedParallelHighlight = preservesCompletedParallelHighlight
            self.highlightAnticipation = highlightAnticipation
        }

        private enum LegacyKeys: String, CodingKey { case visualAdvance }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            var offset = try values.decode(Double.self, forKey: .trackOffset)
            if let advance = try legacy.decodeIfPresent(Double.self, forKey: .visualAdvance) {
                // Match the old individual limits before folding the two controls.
                let track = offset.isFinite ? min(20, max(-20, offset)) : 0
                let lead = advance.isFinite ? min(5, max(-5, advance)) : 0
                offset = min(20, max(-20, track - lead))
            }
            self.init(
                isLeadInEnabled: try values.decode(Bool.self, forKey: .isLeadInEnabled),
                advanceStrategy: try values.decode(LyricsAdvanceStrategy.self, forKey: .advanceStrategy),
                trackOffset: offset,
                highlightAdvance: try values.decodeIfPresent(Double.self, forKey: .highlightAdvance) ?? 0,
                seekOffset: try values.decode(Double.self, forKey: .seekOffset),
                leadIn: try values.decode(Double.self, forKey: .leadIn),
                nearSwitchGap: try values.decode(Double.self, forKey: .nearSwitchGap),
                bridgeShortGap: try values.decode(Double.self, forKey: .bridgeShortGap),
                backgroundYieldsToNextLine: try values.decodeIfPresent(Bool.self, forKey: .backgroundYieldsToNextLine) ?? true,
                preservesCompletedParallelHighlight: try values.decode(Bool.self, forKey: .preservesCompletedParallelHighlight),
                highlightAnticipation: try values.decode(Double.self, forKey: .highlightAnticipation)
            )
        }
    }

    /// Manual browse auto-resume, macOS hover feedback, and tap highlight behavior.
    public struct InteractionBehavior: Equatable, Hashable, Codable, Sendable {
        /// Delay in seconds after manual scrolling ends before auto-resuming follow mode; `nil` disables auto-resume.
        public var browseResumeDelay: Double? = 4.0
        /// Delay before restoring non-focus blur after pointer exits on macOS (`0...5.0` s).
        public var pointerExitDelay: Double = 0.1
        /// Shows a subtle hover background behind hovered rows on macOS.
        public var showsHoverBackground: Bool = false
        /// Shows rounded tap highlight feedback on row tap/press; `nil` adapts to platform (`true` on iOS, `false` on macOS).
        public var showsTapHighlight: Bool? = nil

        public init(
            browseResumeDelay: Double? = 4.0,
            pointerExitDelay: Double = 0.1,
            showsHoverBackground: Bool = false,
            showsTapHighlight: Bool? = nil
        ) {
            self.browseResumeDelay = browseResumeDelay
            self.pointerExitDelay = pointerExitDelay
            self.showsHoverBackground = showsHoverBackground
            self.showsTapHighlight = showsTapHighlight
        }
    }

    /// Long instrumental outro auto-hide threshold, hold delay, and fade duration.
    public struct OutroBehavior: Equatable, Hashable, Codable, Sendable {
        /// Automatically moves the lyrics out (upward travel and fade) during a qualifying long instrumental outro.
        public var autoHide: Bool = true
        /// Minimum instrumental outro length (`mediaDuration - reliableLyricEndTime`) required to trigger auto-hide (`>= 0` s).
        public var minimumDuration: Double = 8.0
        /// Extra hold after the last row has finished before the exit begins (`>= 0` s).
        public var hideDelay: Double = 1.8
        /// Length of the opacity curve during the exit (`0.05...5.0` s), including Reduce Motion.
        public var fadeDuration: Double = 0.8

        public init(
            autoHide: Bool = true,
            minimumDuration: Double = 8.0,
            hideDelay: Double = 1.8,
            fadeDuration: Double = 0.8
        ) {
            self.autoHide = autoHide
            self.minimumDuration = minimumDuration
            self.hideDelay = hideDelay
            self.fadeDuration = fadeDuration
        }
    }

    /// Timing, interaction, and outro behavior rules.
    public struct Behavior: Equatable, Hashable, Codable, Sendable {
        public var timing = TimingBehavior()
        public var interaction = InteractionBehavior()
        public var outro = OutroBehavior()

        public init(
            timing: TimingBehavior = TimingBehavior(),
            interaction: InteractionBehavior = InteractionBehavior(),
            outro: OutroBehavior = OutroBehavior()
        ) {
            self.timing = timing
            self.interaction = interaction
            self.outro = outro
        }
    }

    /// Glyph cache budget, overscan margin, rasterization scale, and frame-rate cap.
    public struct Performance: Equatable, Hashable, Codable, Sendable {
        /// Glyph bitmap cache byte budget (`512 KB ... 64 MB`).
        public var cacheBudgetBytes: Int = 6 * 1024 * 1024
        /// Pre-rendered offscreen overscan distance in points (`0...1200`).
        public var overscan: Double = 100
        /// Raster quality multiplier relative to display backing scale (`0.35...1.0`).
        public var renderScale: Double = 1.0
        /// Frame rate cap in Hz; `0` follows native display refresh rate (including 120 Hz ProMotion).
        public var fpsCap: Int = 0
        /// Automatic power-saving adjustments applied while system Low Power Mode is active.
        public var lowPowerMode: LyricsLowPowerBehavior = .automatic

        public init(
            cacheBudgetBytes: Int = 6 * 1024 * 1024,
            overscan: Double = 100,
            renderScale: Double = 1.0,
            fpsCap: Int = 0
        ) {
            self.cacheBudgetBytes = cacheBudgetBytes
            self.overscan = overscan
            self.renderScale = renderScale
            self.fpsCap = fpsCap
        }

        public init(
            cacheBudgetBytes: Int = 6 * 1024 * 1024,
            overscan: Double = 100,
            renderScale: Double = 1.0,
            fpsCap: Int = 0,
            lowPowerMode: LyricsLowPowerBehavior
        ) {
            self.cacheBudgetBytes = cacheBudgetBytes
            self.overscan = overscan
            self.renderScale = renderScale
            self.fpsCap = fpsCap
            self.lowPowerMode = lowPowerMode
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let defaults = Self()
            self.init(
                cacheBudgetBytes: try values.decode(Int.self, forKey: .cacheBudgetBytes),
                overscan: try values.decode(Double.self, forKey: .overscan),
                renderScale: try values.decode(Double.self, forKey: .renderScale),
                fpsCap: try values.decode(Int.self, forKey: .fpsCap),
                lowPowerMode: try values.decodeIfPresent(LyricsLowPowerBehavior.self, forKey: .lowPowerMode)
                    ?? defaults.lowPowerMode
            )
        }
    }

    public var typography = Typography()
    public var layout = Layout()
    public var appearance = Appearance()
    public var motion = Motion()
    public var effects = Effects()
    public var content = Content()
    public var behavior = Behavior()
    public var performance = Performance()

    public init() {}
}

// MARK: - Internal Clamping, Adaptive Resolution & Incremental Dirty Flags

struct LyricsConfigDirtyFlags: OptionSet {
    let rawValue: Int
    static let visual = Self(rawValue: 1 << 0)
    static let timeline = Self(rawValue: 1 << 1)
    static let layout = Self(rawValue: 1 << 2)
    static let contentToggle = Self(rawValue: 1 << 3)
    static let cache = Self(rawValue: 1 << 4)
    static let outro = Self(rawValue: 1 << 5)
    static let rasterReset = Self(rawValue: 1 << 6)
}

extension LyricsConfiguration {
    func diff(from old: Self) -> LyricsConfigDirtyFlags {
        var flags: LyricsConfigDirtyFlags = []
        guard self != old else { return flags }
        flags.insert(.visual)

        if performance.cacheBudgetBytes != old.performance.cacheBudgetBytes {
            flags.insert(.cache)
        }
        // Sampling the sweep must not rebuild the timeline or interrupt a spring.
        var timeline = behavior.timing
        timeline.highlightAdvance = old.behavior.timing.highlightAdvance
        if timeline != old.behavior.timing {
            flags.insert(.timeline)
        }
        if behavior.outro != old.behavior.outro {
            flags.insert(.outro)
        }
        if typography != old.typography
            || layout.horizontalPadding != old.layout.horizontalPadding
            || layout.horizontalAlignment != old.layout.horizontalAlignment
            || layout.lineWrapping != old.layout.lineWrapping
            || effects.wordFadeWidth != old.effects.wordFadeWidth
            || effects.isEmphasisEnabled != old.effects.isEmphasisEnabled
            || effects.groupsEmphasisByWord != old.effects.groupsEmphasisByWord
            || content.showsTranslation != old.content.showsTranslation
            || content.showsRomanization != old.content.showsRomanization
            || content.showsRuby != old.content.showsRuby
            || content.preferredTranslationLanguage != old.content.preferredTranslationLanguage
            || content.preferredRomanizationLanguage != old.content.preferredRomanizationLanguage
            || content.obscenityFilter != old.content.obscenityFilter
            || content.obscenityMaskCharacter != old.content.obscenityMaskCharacter
            || appearance.compositing.isOpaqueSurface != old.appearance.compositing.isOpaqueSurface
        {
            flags.insert(.layout)
        }
        if content.showsTranslation != old.content.showsTranslation
            || content.showsRomanization != old.content.showsRomanization
            || content.showsRuby != old.content.showsRuby
        {
            flags.insert(.contentToggle)
        }
        if appearance != old.appearance || effects != old.effects || typography != old.typography || content != old.content {
            flags.insert(.rasterReset)
        }
        return flags
    }

    // MARK: Typography Resolution

    func resolvedFontSize(for viewportWidth: Double) -> Double {
        if let explicit = typography.fontSize, explicit.isFinite {
            return min(160, max(10, explicit))
        }
        let w = viewportWidth.isFinite && viewportWidth > 0 ? viewportWidth : 760
        if w <= 500 { return 30 }
        if w < 900 { return 36 }
        return 44
    }

    public var resolvedFontWeight: LyricsFontWeight {
        #if os(iOS)
        typography.fontWeight ?? .bold
        #else
        typography.fontWeight ?? .semibold
        #endif
    }

    func resolvedSecondaryFontSize(for viewportWidth: Double) -> Double {
        if let explicit = typography.secondaryFontSize, explicit.isFinite {
            return min(120, max(8, explicit))
        }
        return max(8, resolvedFontSize(for: viewportWidth) * 0.55)
    }

    public var resolvedSecondaryFontWeight: LyricsFontWeight {
        #if os(iOS)
        typography.secondaryFontWeight ?? .semibold
        #else
        typography.secondaryFontWeight ?? .regular
        #endif
    }

    func resolvedBackgroundFontSize(for viewportWidth: Double) -> Double {
        if let explicit = typography.backgroundFontSize, explicit.isFinite {
            return min(120, max(8, explicit))
        }
        return max(10, resolvedFontSize(for: viewportWidth) * 0.7)
    }

    public var resolvedBackgroundFontWeight: LyricsFontWeight {
        typography.backgroundFontWeight ?? resolvedFontWeight
    }

    // MARK: Layout Resolution

    var resolvedFocusPosition: Double {
        if let explicit = layout.focusPosition, explicit.isFinite {
            return min(1, max(0, explicit))
        }
        return 0.32
    }

    var resolvedFocusOffset: Double {
        layout.focusOffset.isFinite ? layout.focusOffset : 64.0
    }

    func resolvedHorizontalPadding(for viewportWidth: Double) -> Double {
        if let explicit = layout.horizontalPadding, explicit.isFinite {
            return max(0, explicit)
        }
        return viewportWidth <= 500 ? 20.0 : max(10, resolvedFontSize(for: viewportWidth))
    }

    func usesNaturalWrapping(for viewportWidth: Double) -> Bool {
        switch layout.lineWrapping {
        case .automatic: return viewportWidth <= 500
        case .natural: return true
        case .balanced: return false
        }
    }

    var resolvedInterludeDotScale: Double {
        let v = layout.interludeDotScale
        return v.isFinite ? min(3.0, max(0.2, v)) : 1.5
    }

    // MARK: Appearance Resolution

    func resolvedPalette(isDarkAppearance: Bool) -> LyricsPalette {
        appearance.palette ?? (isDarkAppearance ? .dark : .light)
    }

    var resolvedContentOpacity: Double {
        appearance.contentOpacity.isFinite ? min(1, max(0, appearance.contentOpacity)) : 0.8
    }

    var resolvedInactiveRowOpacity: Double {
        appearance.inactiveRowOpacity.isFinite ? min(1, max(0, appearance.inactiveRowOpacity)) : 0.8
    }

    var usesOpaqueCompositing: Bool {
        appearance.compositing.isOpaqueSurface
    }

    var effectiveRenderPass: LyricsRenderPass {
        appearance.compositing.renderPass
    }

    var usesDiscreteHighlight: Bool {
        effects.highlightMode == .discrete && !effects.forcesLineTiming
    }

    var effectiveGlowEnabled: Bool {
        effects.isGlowEnabled && appearance.compositing.renderPass != .base
    }

    func effectiveBlurEnabled(lowPowerMode: Bool) -> Bool {
        guard effects.isBlurEnabled else { return false }
        if lowPowerMode && performance.lowPowerMode.isEnabled && performance.lowPowerMode.disablesBlur {
            return false
        }
        return true
    }

    func effectiveGlowEnabled(lowPowerMode: Bool) -> Bool {
        guard effectiveGlowEnabled else { return false }
        if lowPowerMode && performance.lowPowerMode.isEnabled && performance.lowPowerMode.disablesGlow {
            return false
        }
        return true
    }

    func effectiveFPSCap(lowPowerMode: Bool) -> Int {
        let base = performance.fpsCap > 0 ? min(120, max(1, performance.fpsCap)) : 0
        guard lowPowerMode,
              performance.lowPowerMode.isEnabled,
              let lp = performance.lowPowerMode.resolvedFPSCap else {
            return base
        }
        return base > 0 ? min(base, lp) : lp
    }

    // MARK: Motion & Effects Resolution

    var resolvedSpringDuration: Double {
        motion.springDuration.isFinite ? min(1.5, max(0.2, motion.springDuration)) : 0.50
    }

    var resolvedSpringBounce: Double {
        motion.springBounce.isFinite ? min(3.25, max(-0.25, motion.springBounce)) : 0.6
    }

    var effectivePositionSpring: SpringParameters {
        motion.customPositionSpring ?? .position(duration: resolvedSpringDuration, bounce: resolvedSpringBounce)
    }

    func rowCadence(interLineGap: Double?, cueInterval: Double?) -> (duration: Double, damping: Double) {
        guard motion.dynamicSpringDuration, motion.customPositionSpring == nil,
              let gap = interLineGap,
              gap.isFinite else {
            return (1, 1)
        }
        let t = min(1.0, max(0.0, (gap - 0.20) / 0.55))
        // The gap alone cannot distinguish a run of short cues from two
        // long, connected phrases. Ease toward the fast limit below 1.6 s.
        let cadence = Curves.clamp(((cueInterval ?? 1.6) - 0.45) / 1.15)
        let regular = cadence * cadence * (3 - 2 * cadence)
        // Stay close to the original 0.87...1.20 range. A short cue
        // trims the response slightly and adds damping instead of a kick.
        let durationScale = 0.82 + regular * (0.04 + t * 0.34)
        return (durationScale, 1.19 - regular * (0.04 + 0.15 * t))
    }

    func effectivePositionSpring(interLineGap: Double?, cueInterval: Double? = nil) -> SpringParameters {
        let cadence = rowCadence(interLineGap: interLineGap, cueInterval: cueInterval)
        guard cadence != (1, 1) else { return effectivePositionSpring }
        var spring = SpringParameters.position(
            duration: resolvedSpringDuration * cadence.duration,
            bounce: resolvedSpringBounce
        )
        let criticalDamping = 2 * sqrt(spring.mass * spring.stiffness)
        let scaledDamping = spring.damping * cadence.damping
        spring.damping = spring.damping < criticalDamping
            ? min(criticalDamping, scaledDamping)
            : scaledDamping
        return spring
    }

    var resolvedClickStagger: Double {
        motion.clickStagger.isFinite ? min(0.25, max(0, motion.clickStagger)) : 0.04
    }

    var resolvedBackgroundTransition: Double {
        motion.backgroundTransition.isFinite ? min(1.5, max(0.05, motion.backgroundTransition)) : 0.35
    }

    var resolvedExitFade: Double {
        motion.exitFade.isFinite ? min(1.5, max(0, motion.exitFade)) : Motion().exitFade
    }

    var resolvedExitFadeDelay: Double {
        motion.exitFadeDelay.isFinite ? min(2, max(0, motion.exitFadeDelay)) : Motion().exitFadeDelay
    }

    var resolvedExitBlurDelay: Double {
        motion.exitBlurDelay.isFinite ? min(2, max(0, motion.exitBlurDelay)) : Motion().exitBlurDelay
    }

    var resolvedCatchUpMinimum: Double {
        motion.catchUpMinimum.isFinite ? min(2.0, max(0.01, motion.catchUpMinimum)) : 0.12
    }

    var resolvedCatchUpMaximum: Double {
        let minVal = resolvedCatchUpMinimum
        let raw = motion.catchUpMaximum.isFinite ? motion.catchUpMaximum : 0.28
        return max(minVal, min(2.0, raw))
    }

    var resolvedReduceMotionFadeDuration: Double {
        motion.reduceMotionFadeDuration.isFinite
            ? min(1.5, max(0, motion.reduceMotionFadeDuration))
            : Motion().reduceMotionFadeDuration
    }

    var resolvedWordFadeWidth: Double {
        effects.wordFadeWidth.isFinite ? min(2.0, max(0.05, effects.wordFadeWidth)) : 1.0
    }

    var resolvedBlurRadius: Double {
        effects.blurRadius.isFinite ? min(40, max(0, effects.blurRadius)) : Effects().blurRadius
    }

    var resolvedBlurRowStep: Double {
        effects.blurRowStep.isFinite ? min(8, max(0, effects.blurRowStep)) : Effects().blurRowStep
    }

    var resolvedMaxBlurRadius: Double {
        let base = resolvedBlurRadius
        let raw = effects.maxBlurRadius.isFinite ? effects.maxBlurRadius : Effects().maxBlurRadius
        return max(base, min(64, raw))
    }

    var resolvedBlurTransition: Double {
        effects.blurTransition.isFinite ? min(2.0, max(0, effects.blurTransition)) : 0.42
    }

    var resolvedInactiveRowScale: Double {
        let scale = effects.inactiveRowScale.isFinite ? effects.inactiveRowScale : Effects().inactiveRowScale
        return min(1.0, max(0.80, scale))
    }

    var resolvedGlowRadiusScale: Double { effects.spread }
    var resolvedGlowSourceRadius: Double { effects.glowSourceRadius }
    var resolvedGlowReach: Double { effects.glowReach }
    var resolvedGlowTransition: Double { effects.glowTransition }
    var resolvedGlowFalloff: Double { effects.glowFalloff }

    var resolvedGlowExposure: Double {
        effects.glowExposure.isFinite ? min(6, max(0, effects.glowExposure)) : Effects().glowExposure
    }

    // MARK: Behavior & Performance Resolution

    var resolvedTrackOffset: Double {
        behavior.timing.trackOffset.isFinite ? min(20, max(-20, behavior.timing.trackOffset)) : 0
    }

    var resolvedHighlightAdvance: Double {
        let value = behavior.timing.highlightAdvance
        return value.isFinite ? min(2, max(-2, value)) : 0
    }

    /// Calibrate only the smooth mask clock. Presets and controls store the
    /// user's adjustment relative to this baseline, including on exit catch-up.
    var effectiveSweepAdvance: Double {
        resolvedHighlightAdvance - 0.100
    }

    var resolvedSeekOffset: Double {
        behavior.timing.seekOffset.isFinite ? min(20, max(-20, behavior.timing.seekOffset)) : 0
    }

    var resolvedLeadIn: Double {
        behavior.timing.leadIn.isFinite ? min(2.0, max(0, behavior.timing.leadIn)) : 0.6
    }

    var resolvedNearSwitchGap: Double {
        behavior.timing.nearSwitchGap.isFinite ? min(1.0, max(0, behavior.timing.nearSwitchGap)) : 0.16
    }

    var resolvedBridgeShortGap: Double {
        behavior.timing.bridgeShortGap.isFinite ? min(3.5, max(0, behavior.timing.bridgeShortGap)) : 1.0
    }

    var resolvedHighlightAnticipation: Double {
        behavior.timing.highlightAnticipation.isFinite ? min(0.5, max(0, behavior.timing.highlightAnticipation)) : TimingBehavior().highlightAnticipation
    }

    var resolvedBrowseResumeDelay: Double? {
        guard let delay = behavior.interaction.browseResumeDelay else { return nil }
        guard delay.isFinite else { return 4.0 }
        return max(0, delay)
    }

    var resolvedPointerExitDelay: Double {
        behavior.interaction.pointerExitDelay.isFinite ? min(5.0, max(0, behavior.interaction.pointerExitDelay)) : InteractionBehavior().pointerExitDelay
    }

    var resolvedTapHighlight: Bool {
        if let explicit = behavior.interaction.showsTapHighlight { return explicit }
        #if os(iOS)
        return true
        #else
        return false
        #endif
    }

    var resolvedOutroMinimumDuration: Double {
        behavior.outro.minimumDuration.isFinite ? max(0, behavior.outro.minimumDuration) : 8.0
    }

    var resolvedOutroHideDelay: Double {
        behavior.outro.hideDelay.isFinite ? max(0, behavior.outro.hideDelay) : 1.8
    }

    var resolvedOutroFadeDuration: Double {
        behavior.outro.fadeDuration.isFinite ? min(5.0, max(0.05, behavior.outro.fadeDuration)) : 0.8
    }

    var resolvedOutroExitDuration: Double {
        motion.outroExitDuration.isFinite ? min(1.5, max(0.2, motion.outroExitDuration)) : 1.2
    }

    var resolvedCacheBudgetBytes: Int {
        min(64 * 1024 * 1024, max(512 * 1024, performance.cacheBudgetBytes))
    }

    var resolvedOverscan: Double {
        performance.overscan.isFinite ? min(1200, max(0, performance.overscan)) : 100
    }

    var resolvedRenderScale: Double {
        performance.renderScale.isFinite ? min(1.0, max(0.35, performance.renderScale)) : 1.0
    }

    var resolvedFooterText: String {
        content.footerText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
