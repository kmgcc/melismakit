import Foundation
import MelismaModel

/// Semantic lifecycle phase of the lyric timeline.
public enum LyricsPlaybackPhase: String, Equatable, Hashable, Codable, Sendable {
    /// No document loaded or document has no lyric groups.
    case empty
    /// Song intro before the first lyric line starts.
    case intro
    /// Lyrics are actively playing (including brief inter-line breaths or bridged gaps).
    case active
    /// Mid-song instrumental interlude (displaying the three-dot indicator).
    case interlude
    /// All lyric lines have ended, without entering an auto-hidden long outro.
    case lyricsEnded
    /// Within a qualifying long instrumental outro (hold, fade-out, or hidden).
    case outro
    /// Media playback has reached or passed the known `mediaDuration`.
    case mediaEnded
}

/// Visibility state of lyric content during a long instrumental outro.
public enum LyricsOutroVisibility: String, Equatable, Hashable, Codable, Sendable {
    /// Lyrics are normally visible (not in a long outro, or still within the outro's `hideDelay` hold).
    case visible
    /// Lyrics are travelling out of the viewport while their opacity follows `fadeDuration`.
    case fadingOut
    /// Outro fade-out has completed and lyric content is hidden (document and layers remain intact).
    case hidden
    /// User manually scrolled or browsed lyrics during an outro, temporarily revealing them.
    case revealedByUser
}

/// Edge-triggered outro presentation state published via `onOutroStateChange`.
public struct LyricsOutroState: Equatable, Hashable, Codable, Sendable {
    public var phase: LyricsPlaybackPhase
    public var visibility: LyricsOutroVisibility
    /// Source-time outro range (`reliableLyricEndTime ..< mediaDuration`) when a qualifying long outro exists.
    public var outroRange: LyricRange?

    public init(
        phase: LyricsPlaybackPhase = .empty,
        visibility: LyricsOutroVisibility = .visible,
        outroRange: LyricRange? = nil
    ) {
        self.phase = phase
        self.visibility = visibility
        self.outroRange = outroRange
    }
}

/// Rich event emitted when the user taps or clicks a lyric row.
public struct LyricsLineTapEvent: Equatable, Sendable {
    public var groupIndex: Int
    public var sourceID: String?
    public var group: LyricGroup
    /// Target source media time in seconds (with `behavior.timing.seekOffset` applied).
    public var seekTime: Double

    public init(groupIndex: Int, sourceID: String?, group: LyricGroup, seekTime: Double) {
        self.groupIndex = groupIndex
        self.sourceID = sourceID
        self.group = group
        self.seekTime = seekTime
    }
}

/// Rich event emitted when the user long-presses a lyric row (macOS and iOS).
public struct LyricsLongPressEvent: Equatable, Sendable {
    public var groupIndex: Int
    public var sourceID: String?
    public var group: LyricGroup
    /// Target source media time in seconds (with `behavior.timing.seekOffset` applied).
    public var seekTime: Double

    public init(groupIndex: Int, sourceID: String?, group: LyricGroup, seekTime: Double) {
        self.groupIndex = groupIndex
        self.sourceID = sourceID
        self.group = group
        self.seekTime = seekTime
    }
}

/// Phase of a user-initiated manual scroll gesture on `LyricsView`.
public enum LyricsScrollPhase: String, Equatable, Hashable, Codable, Sendable {
    case began, changed, ended
}

/// User scroll gesture update reported via `onUserScroll`.
/// Positive `delta` scrolls downward toward later lyrics; negative `delta` scrolls upward toward earlier lyrics.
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

/// Context passed to `contextMenuProvider` when building a row or column context menu.
public struct LyricsMenuContext: Equatable, Sendable {
    /// Non-`nil` when the menu was triggered on a specific lyric row; `nil` on inter-row whitespace.
    public var groupIndex: Int?
    public var sourceID: String?
    public var group: LyricGroup?
    public var seekTime: Double?

    public init(groupIndex: Int? = nil, sourceID: String? = nil, group: LyricGroup? = nil, seekTime: Double? = nil) {
        self.groupIndex = groupIndex
        self.sourceID = sourceID
        self.group = group
        self.seekTime = seekTime
    }
}

/// Visibility of the optional translation and romanization rows after a built-in context-menu toggle.
public struct LyricsRowVisibility: Equatable, Sendable {
    public var showsTranslation: Bool
    public var showsRomanization: Bool

    public init(showsTranslation: Bool, showsRomanization: Bool) {
        self.showsTranslation = showsTranslation
        self.showsRomanization = showsRomanization
    }
}

/// An instrumental interlude interval on the preprocessed display timeline.
public struct LyricInterlude: Equatable, Hashable, Codable, Sendable {
    /// Display-time range of the interlude in seconds.
    public var range: LyricRange
    /// Preceding display group index, or `-1` for an intro interlude before the first line.
    public var anchor: Int

    public init(range: LyricRange, anchor: Int) {
        self.range = range
        self.anchor = anchor
    }
}

/// Instantaneous snapshot of timeline playback phase, active groups, and focus index.
public struct LyricsTimelineSnapshot: Equatable, Hashable, Codable, Sendable {
    public var time: Double = 0
    public var phase: LyricsPlaybackPhase = .empty
    public var playing: Set<Int> = []
    public var highlighted: Set<Int> = []
    public var focus: Int = 0
    public var interlude: LyricInterlude?

    public init(
        time: Double = 0,
        phase: LyricsPlaybackPhase = .empty,
        playing: Set<Int> = [],
        highlighted: Set<Int> = [],
        focus: Int = 0,
        interlude: LyricInterlude? = nil
    ) {
        self.time = time
        self.phase = phase
        self.playing = playing
        self.highlighted = highlighted
        self.focus = focus
        self.interlude = interlude
    }

    var isAtEndOfLyrics: Bool {
        phase == .lyricsEnded || phase == .outro || phase == .mediaEnded
    }
}

/// Per-group geometric and visual state reported inside `LyricsFrame`.
public struct LyricsGroupFrame: Codable, Sendable, Equatable {
    public var index: Int
    public var y: Double
    public var height: Double
    public var scale: Double
    public var backgroundScale: Double
    public var backgroundSlide: Double
    public var opacity: Double
    public var blur: Double
    public var active: Bool
    public var maskPosition: Double
}

/// Deterministic presentation state for the three-dot interlude marker.
public struct LyricsInterludeFrame: Codable, Sendable, Equatable {
    public var anchor: Int
    public var range: LyricRange
    /// Unscaled layer leading edge.
    public var x: Double
    /// Unscaled layer center y.
    public var y: Double
    public var width: Double
    public var height: Double
    public var scale: Double
    public var opacity: Double
    public var walk: [Double]
}

/// Per-frame presentation snapshot and rendering telemetry published via `onFrame`.
public struct LyricsFrame: Codable, Sendable, Equatable {
    public var timeline: LyricsTimelineSnapshot
    public var outro: LyricsOutroState
    public var groups: [LyricsGroupFrame]
    public var interlude: LyricsInterludeFrame?
    public var following: Bool
    public var contentOpacity: Double
    public var glyphCacheBytes: Int
    public var glyphCacheMisses: Int
    public var layoutCount: Int
    public var renderMilliseconds: Double
    /// GPU time of the most recently completed frame, in milliseconds.
    public var gpuMilliseconds: Double = 0
    /// Draw calls encoded for the most recently completed frame.
    public var drawCalls: Int = 0
    /// Resident glyph-atlas texture bytes.
    public var glyphAtlasBytes: Int = 0
    /// Resident glyph-atlas page count.
    public var glyphAtlasPages: Int = 0
}
