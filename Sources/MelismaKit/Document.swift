// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import Foundation

/// All public times are seconds in the media domain. Source timing is never rewritten.
public struct LyricRange: Equatable, Codable, Sendable {
    public var start: Double
    public var end: Double
    public init(_ start: Double, _ end: Double) { self.start = start; self.end = end }
    public var duration: Double { max(0, end - start) }
    public func contains(_ time: Double) -> Bool { start <= time && time < end }
}

public struct RubySyllable: Equatable, Codable, Sendable {
    public var text: String
    public var range: LyricRange

    public init(text: String, range: LyricRange) {
        self.text = text
        self.range = range
    }
}

public struct LyricWord: Equatable, Codable, Sendable {
    public var id: String
    public var text: String
    public var range: LyricRange
    public var ruby: [RubySyllable] = []
    public var romanization = ""
    public var obscene = false
    public var emptyBeat: Int?

    public init(
        id: String,
        text: String,
        range: LyricRange,
        ruby: [RubySyllable] = [],
        romanization: String = "",
        obscene: Bool = false,
        emptyBeat: Int? = nil
    ) {
        self.id = id
        self.text = text
        self.range = range
        self.ruby = ruby
        self.romanization = romanization
        self.obscene = obscene
        self.emptyBeat = emptyBeat
    }
}

public struct LyricTextLayer: Equatable, Codable, Sendable {
    public var language: String
    public var text: String
    public var words: [LyricWord] = []

    public init(language: String, text: String, words: [LyricWord] = []) {
        self.language = language
        self.text = text
        self.words = words
    }
}

public struct LyricLine: Equatable, Codable, Sendable {
    public var id: String
    public var range: LyricRange
    public var words: [LyricWord]
    public var translations: [LyricTextLayer] = []
    public var romanizations: [LyricTextLayer] = []
    public var isWordTimed = false
    public var isBackground = false
    public var isDuet = false
    public var agent = ""
    public var language = ""
    /// The optional AMLL `itunes:song-part` value inherited from the
    /// containing `<div>`.
    public var songPart: String?
    /// The source-order block index used to distinguish repeated song parts.
    public var blockIndex: Int?
    public var text: String { words.map(\.text).joined() }

    public init(
        id: String,
        range: LyricRange,
        words: [LyricWord],
        translations: [LyricTextLayer] = [],
        romanizations: [LyricTextLayer] = [],
        isWordTimed: Bool = false,
        isBackground: Bool = false,
        isDuet: Bool = false,
        agent: String = "",
        language: String = "",
        songPart: String? = nil,
        blockIndex: Int? = nil
    ) {
        self.id = id
        self.range = range
        self.words = words
        self.translations = translations
        self.romanizations = romanizations
        self.isWordTimed = isWordTimed
        self.isBackground = isBackground
        self.isDuet = isDuet
        self.agent = agent
        self.language = language
        self.songPart = songPart
        self.blockIndex = blockIndex
    }

    /// Whether this line contains enough distinct word timing to support a
    /// karaoke sweep. A number of LDDC-to-TTML converters wrap an entire LRC
    /// line in one timed span. That span is still line-timed (the renderer can
    /// use one continuous line-level mask), but it is not independent word
    /// timing and must not opt into the per-word karaoke layout path.
    public var hasEffectiveWordTiming: Bool {
        var first: LyricRange?
        var count = 0
        for word in words {
            guard !word.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  word.range.start.isFinite, word.range.end.isFinite else { continue }
            count += 1
            if let first {
                if abs(word.range.start - first.start) > 0.001
                    || abs(word.range.end - first.end) > 0.001 {
                    return count >= 2
                }
            } else {
                first = word.range
            }
        }
        return false
    }
}

public struct LyricGroup: Equatable, Codable, Sendable {
    public var main: LyricLine
    public var background: LyricLine?
    public var id: String { main.id }

    public init(main: LyricLine, background: LyricLine? = nil) {
        self.main = main
        self.background = background
    }
}

public struct LyricsDocument: Equatable, Codable, Sendable {
    public var groups: [LyricGroup]
    public var title: String
    public var duration: Double
    public var diagnostics: [String]
    public var timingMode: TTMLTimingMode
    /// AMLL metadata is retained by key so host integrations can consume
    /// platform IDs, author information, and custom `amll:meta` values
    /// without reparsing the source XML.
    public var metadata: [String: [String]]

    public init(
        groups: [LyricGroup],
        title: String,
        duration: Double,
        diagnostics: [String],
        timingMode: TTMLTimingMode = .word,
        metadata: [String: [String]] = [:]
    ) {
        self.groups = groups
        self.title = title
        self.duration = duration
        self.diagnostics = diagnostics
        self.timingMode = timingMode
        self.metadata = metadata
    }
    public var isWordTimed: Bool {
        groups.contains {
            $0.main.hasEffectiveWordTiming || $0.background?.hasEffectiveWordTiming == true
        }
    }
    public var hasDuet: Bool { groups.contains { $0.main.isDuet } }
}

public enum TTMLTimingMode: String, CaseIterable, Codable, Sendable {
    case word = "Word"
    case line = "Line"
}

/// The time semantics of the input document. AMLL TTML is media-absolute by
/// default; generic W3C parent-relative timing is available only explicitly.
public enum TTMLTimingProfile: String, CaseIterable, Codable, Sendable {
    case amllAbsolute
    case w3cRelative
}

public enum LyricsProfile: String, CaseIterable, Codable, Sendable {
    case currentPlayer, upstream
}

public enum HighlightMode: String, CaseIterable, Codable, Sendable { case smooth, discrete }
public enum LyricAlignment: String, CaseIterable, Codable, Sendable { case top, center, bottom }
public enum ObscenityMode: String, CaseIterable, Sendable { case disabled, full, partial }

/// Line-wrapping strategy for lyric rows.
/// `.automatic` packs lines naturally on compact mobile widths (`<= 500pt`) and
/// uses balanced paragraph wrapping on wider tablet/desktop layouts.
public enum LyricsLineWrapping: String, CaseIterable, Codable, Sendable {
    case automatic, natural, balanced
}

/// Phase of a user-initiated manual scroll gesture on `LyricsView`.
public enum LyricsScrollPhase: String, Equatable, Sendable {
    case began, changed, ended
}

/// User scroll gesture update reported to the host via `LyricsView.onUserScroll`.
/// Positive `delta` scrolls downward through later lyrics (rows move up);
/// negative `delta` scrolls upward toward earlier lyrics (rows move down).
public struct LyricsScrollEvent: Equatable, Sendable {
    public var phase: LyricsScrollPhase
    public var delta: Double
    public var offset: Double
    public init(phase: LyricsScrollPhase, delta: Double, offset: Double) {
        self.phase = phase
        self.delta = delta
        self.offset = offset
    }
}

/// Long-press event on a lyric row reported to the host via `LyricsView.onLongPress`.
public struct LyricsLongPressEvent: Equatable, Sendable {
    public var groupIndex: Int
    public var sourceTime: Double
    public var text: String
    public init(groupIndex: Int, sourceTime: Double, text: String) {
        self.groupIndex = groupIndex
        self.sourceTime = sourceTime
        self.text = text
    }
}

/// The two semantic cover-blur profiles used by host integrations.
public enum LyricsCoverBlurProfile: String, CaseIterable, Sendable {
    case lighter, darker
}

/// Selects which of the native lyric channels is emitted for a cover-blur
/// compositor. `full` is the normal single-surface path; `base` and
/// `highlight` are intended for hosts that composite two lyric surfaces over
/// a blurred cover image.
public enum LyricsRenderLayer: String, CaseIterable, Sendable {
    case full, base, highlight
}

/// Blend modes exposed by host integrations. `automatic` lets a cover-blur
/// surface select its lighter/darker compositor while keeping the normal
/// window surface unmodified.
public enum LyricsBlendMode: String, CaseIterable, Codable, Sendable {
    case automatic, normal, plusLighter, plusDarker
}

public enum LyricsSurfaceStyle: String, CaseIterable, Sendable {
    case window, artisticFullscreen, coverBlurLight, coverBlurDark, appleStyle, coreReference
    var opaque: Bool { self != .window && self != .coreReference }
}

/// RGBA color value used by `LyricsPalette`, with optional Display P3 gamut.
public struct LyricsColor: Equatable, Sendable {
    public var red: Double, green: Double, blue: Double, alpha: Double
    public var displayP3: Bool
    public init(_ red: Double, _ green: Double, _ blue: Double, alpha: Double = 1, displayP3: Bool = false) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha; self.displayP3 = displayP3
    }
    public static let white = Self(1,1,1)
    public static let black = Self(0,0,0)
}

public struct LyricsPalette: Equatable, Sendable {
    public var mainActive = LyricsColor.white
    public var mainInactive = LyricsColor(0.42,0.44,0.49)
    /// In fullscreen AMLL skins a line-timed document has its own inactive
    /// tone.  Window palettes leave these equal to `mainInactive`; keeping
    /// the channel explicit prevents the native renderer from silently
    /// dropping the skin's line-timing colors.
    public var lineTimingInactive = LyricsColor(0.42,0.44,0.49)
    public var translation = LyricsColor(0.48,0.50,0.55)
    public var lineTimingSubInactive = LyricsColor(0.48,0.50,0.55)
    public var backgroundActive = LyricsColor(0.72,0.73,0.76)
    public var backgroundInactive = LyricsColor(0.38,0.40,0.44)
    public var backgroundKaraoke = LyricsColor(0.84,0.85,0.88)
    public var emphasisGlow = LyricsColor.white
    public var backgroundBaseOpacity = 0.36
    public var backgroundKaraokeOpacity = 0.52
    public init() {}
}

public struct LyricsConfiguration: Equatable, Sendable {
    /// Native behavior and channel controls; hosts need no layer-tree patches.
    public var motion = LyricsMotionConfiguration()
    public var channelBlend = LyricsChannelBlendConfiguration()
    public var profile: LyricsProfile = .currentPlayer
    /// Font name that selects the system font (SF Pro) at the requested weight.
    public static let systemFontName = "system-ui"
    /// Main Latin/English family. CJK glyphs use `fontNameCJK` when supplied;
    /// keeping the two families separate is required for fullscreen typography
    /// settings, whose CSS fallback list cannot express per-script weight.
    #if os(iOS)
    public var fontName = LyricsConfiguration.systemFontName
    public var fontNameCJK: String? = "PingFang SC"
    public var fontSize: Double = 38
    /// `-1...1`, mapped to a CSS weight of `fontWeight * 500 + 400`; 0.6 is bold.
    public var fontWeight: Double = 0.6
    /// Latin translation family. CJK translations use `fontNameCJK` while this
    /// is the system font, and this family otherwise.
    public var translationFontName = LyricsConfiguration.systemFontName
    /// 0.2 is medium.
    public var translationFontWeight: Double = 0.2
    #else
    public var fontName = "Helvetica Neue"
    public var fontNameCJK: String? = nil
    public var fontSize: Double = 38
    public var fontWeight: Double = 0.4
    public var translationFontName = "Helvetica Neue"
    public var translationFontWeight: Double = 0
    #endif
    /// `nil` derives the size from `fontSize` (0.55 of the main size).
    public var translationFontSize: Double? = nil
    public var surface: LyricsSurfaceStyle = .window
    public var palette = LyricsPalette()
    /// Optional host backdrop, composed behind both ink channels.
    public var backdropColor: LyricsColor? = nil
    /// Additional overall opacity applied after the lyric ink channels are
    /// composed without changing mask alpha.
    public var blendOpacity: Double = 1
    /// Opacity multiplier for inactive (non-focused) rows during playback.
    /// Defaults to `1`; hosts using additive blending (such as `.plusLighter`)
    /// can lower this to keep non-focused rows recessed while keeping browsed
    /// rows readable.
    public var inactiveRowOpacity: Double = 1
    public var blendMode: LyricsBlendMode = .automatic
    public var coverBlurProfile: LyricsCoverBlurProfile = .lighter
    public var coverBlurRenderLayer: LyricsRenderLayer = .full
    public var coverBlurHideActiveMainLine = false
    public var coverBlurSuppressEmphasisGlow = false
    public var coverBlurGenericMode = false
    public var coverBlurThemeColor: LyricsColor?
    public var fullscreenAppleStyleMode = false
    public var fullscreenLyricDodgeMode = false
    public var preserveCompletedHighlight = true
    public var lineTimingOnly = false
    public var hoverBackground = false
    /// Translucent rounded-rectangle press/tap feedback on a lyric row.
    /// Enabled by default on iOS; disabled by default on macOS.
    #if os(iOS)
    public var tapHighlight = true
    #else
    public var tapHighlight = false
    #endif
    /// Optional leading/trailing horizontal inset (in points) for lyric rows.
    /// `nil` uses the built-in responsive inset (`20pt` for widths `<= 500pt`,
    /// `fontSize` otherwise). Set to `0` when the host already pads the view, or
    /// to the host's artwork margin when the view spans full screen width.
    public var horizontalPadding: Double? = nil
    /// Line-wrapping strategy for lyric rows. Defaults to `.automatic`
    /// (natural packing on compact widths, balanced on wider surfaces).
    public var lineWrapping: LyricsLineWrapping = .automatic
    public var alignPosition: Double = 0.35
    /// A settled host supplied offset for the focus position. It is applied
    /// in points after focus/scroll geometry and never gets a second spring.
    public var alignOffset: Double = 0
    public var alignAnchor: LyricAlignment = .center
    public var highlightMode: HighlightMode = .smooth
    public var wordFadeWidth: Double = 0.5
    /// Relative diameter of the three-dot interlude indicator. The indicator
    /// keeps a centered transform anchor while this value changes its size.
    /// Defaults slightly above 1.0 so the marker stays legible across compact
    /// and fullscreen density settings.
    public var interludeDotScale: Double = 1.15
    public var emphasis = true
    public var glow = true
    public var glowRadiusScale: Double = 1
    public var blur = true
    /// Bake the blur of a settled, inactive row into that row's bitmap instead
    /// of leaving a live Core Image filter on its layer (macOS). On iOS blur is
    /// always baked via vImage because UIKit ignores `CALayer.filters`.
    public var bakeSettledBlur = true
    public var scale = true
    public var spring = true
    public var hidePassedLines = false
    public var alwaysPostpositionBackground = false
    public var translationLanguage = "zh-Hans"
    public var romanizationLanguage = ""
    public var showTranslation = true
    public var showRomanization = true
    public var showRuby = true
    public var obscenity: ObscenityMode = .disabled
    public var maskCharacter = "*"
    public var timing = LyricsTimingConfiguration()
    /// Position spring duration in seconds.
    public var springDuration: Double = 0.50
    /// Position spring bounce.
    public var springBounce: Double = 0.75
    /// Low-level position spring override. When set, it takes precedence over
    /// `springDuration` and `springBounce`.
    public var positionSpring: SpringParameters?
    public var bottomText = ""
    public var cacheBudgetBytes = 6 * 1024 * 1024
    public var overscan: Double = 300
    /// Raster quality relative to the backing scale. Values below one are
    /// useful for an always-on fullscreen surface and match host render-scale
    /// semantics.
    public var renderScale: Double = 1
    /// Zero follows the display's native cadence; otherwise the display link
    /// is capped to this rate, matching host display-link cap semantics.
    public var fpsCap: Int = 0
    public init() {}

    var effectivePositionSpring: SpringParameters {
        positionSpring ?? .position(duration: springDuration, bounce: springBounce)
    }

    func effectivePositionSpring(interLineGap: Double?) -> SpringParameters {
        if let positionSpring { return positionSpring }
        guard motion.dynamicSpringDuration,
              let gap = interLineGap,
              gap.isFinite else {
            return .position(duration: springDuration, bounce: springBounce)
        }
        // Interpolate across inter-line gaps in [0.20s, 0.75s].
        // Because `positionOverride` maps duration=0.50s to omega=10 rad/s
        // (response ~0.628s), scaling 0.87x..1.20x around the 0.50s default
        // keeps tight consecutive lines crisp (0.435s) while capping long
        // pauses at 0.60s (response ~0.754s) so slow lyrics do not drag.
        let t = min(1.0, max(0.0, (gap - 0.20) / 0.55))
        let durationScale = 0.87 + t * 0.33
        var spring = SpringParameters.position(
            duration: springDuration * durationScale,
            bounce: springBounce
        )
        let dampingScale = (0.78 + (1.0 - t) * 0.12) / 0.78
        let criticalDamping = 2 * sqrt(spring.mass * spring.stiffness)
        let scaledDamping = spring.damping * dampingScale
        spring.damping = spring.damping < criticalDamping
            ? min(criticalDamping, scaledDamping)
            : scaledDamping
        return spring
    }

    var usesCoverBlurCompositing: Bool {
        surface == .coverBlurLight || surface == .coverBlurDark
            || (coverBlurGenericMode && surface != .window && surface != .coreReference)
    }

    var usesOpaqueCompositing: Bool {
        surface.opaque || fullscreenLyricDodgeMode || usesCoverBlurCompositing
    }

    /// Line-timing-only documents keep their row-level path and ignore discrete highlighting.
    var usesDiscreteHighlight: Bool {
        highlightMode == .discrete && !lineTimingOnly
    }

    var effectiveCoverBlurProfile: LyricsCoverBlurProfile {
        coverBlurProfile
    }

    public var effectiveRenderLayer: LyricsRenderLayer {
        usesCoverBlurCompositing ? coverBlurRenderLayer : .full
    }

    func resolvedHorizontalPadding(for width: Double) -> Double {
        if let horizontalPadding, horizontalPadding.isFinite {
            return max(0, horizontalPadding)
        }
        return width <= 500 ? 20.0 : max(10, fontSize)
    }

    func usesNaturalWrapping(for width: Double) -> Bool {
        switch lineWrapping {
        case .automatic: return width <= 500
        case .natural: return true
        case .balanced: return false
        }
    }
}

public struct LyricsMotionConfiguration: Equatable, Sendable {
    /// Base blur radius for inactive rows, balanced to stay legible over artwork.
    public var blurRadius: Double = 2.25
    public var maximumBlurRadius: Double = 4.5
    public var blurTransition: Double = 0.45
    /// Delay before blur returns after pointer exit. The Demo and native
    /// default are zero: blur starts immediately; hosts may opt into a delay.
    public var pointerExitDelay: Double = 0
    /// Seconds to stay in manual browsing mode after the user stops scrolling
    /// before returning to the playing line and restoring blur.
    public var browseResumeDelay: Double = 4.0
    /// Scales the position spring duration and damping with the inter-line
    /// pause between consecutive lyric rows (faster and tighter for back-to-back
    /// lines, smoother for longer pauses).
    public var dynamicSpringDuration: Bool = true
    /// Promotes mid-song interludes into the active focus slot by scrolling the
    /// completed lyric row upward out of focus (matching Apple Music on iOS)
    /// instead of leaving the completed row pinned above the interlude dots.
    public var focusInterludeSlot: Bool = false
    public var clickStagger: Double = 0.055
    public var backgroundTransition: Double = 0.35
    /// Resize/configuration reflow uses a critically damped track by default.
    /// This keeps newly wrapped half-lines continuous without the large bounce
    /// that is useful for a focus change but distracting during window resize.
    public var resizeSpring = SpringParameters(mass: 1, damping: 22, stiffness: 120, soft: true)
    public var exitFade: Double = 0.28
    public var catchUpMinimum: Double = 0.12
    public var catchUpMaximum: Double = 0.28
    /// Bounded anticipation through authored word gaps, never a trailing filter.
    public var highlightAnticipation: Double = 0.12
    public init() {}
}

public struct LyricsChannelBlendConfiguration: Equatable, Sendable {
    /// All nil inherits the surface preset. When any mode is set, remaining
    /// nil channels use normal blending. Modes compose individual ink channels.
    public var inactive: LyricsBlendMode?
    public var current: LyricsBlendMode?
    public var highlight: LyricsBlendMode?
    public init(inactive: LyricsBlendMode? = nil, current: LyricsBlendMode? = nil, highlight: LyricsBlendMode? = nil) {
        self.inactive = inactive; self.current = current; self.highlight = highlight
    }
    var isExplicit: Bool { inactive != nil || current != nil || highlight != nil }
}

public enum LyricsSeekMotion: Sendable { case immediate, cascade, preview }

public struct LyricsTimingConfiguration: Equatable, Sendable {
    public var enabled = true
    /// Track correction used for the presentation timeline. A host may set
    /// this to its combined `trackOffset - globalAdvance` value.
    public var trackOffset: Double = 0
    /// Source correction applied only to the time sent back after a lyric
    /// click. It must not inherit a global visual advance.
    public var seekOffset: Double = 0
    public var globalAdvance: Double = 0
    public var leadIn: Double = 0.6
    public var nearSwitchGap: Double = 0.16
    /// Maximum inter-line gap (in seconds) to bridge by extending the outgoing
    /// foreground line's active end to meet the next line's start. Applies even
    /// when `enabled == false` so hosts managing their own clock advance avoid
    /// brief empty-focus gaps without shifting word timestamps or swallowing
    /// longer pauses / interludes (capped below 3.5 s). Defaults to `0` (off).
    public var bridgeShortGap: Double = 0
    public init() {}
}

public enum LyricsError: Error, LocalizedError, Sendable {
    case invalidTTML(String)
    public var errorDescription: String? {
        switch self { case .invalidTTML(let message): return message }
    }
}
