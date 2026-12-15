import MelismaModel

/// An immutable, view-independent snapshot of the lyric timing prepared by `MelismaKit`.
///
/// A cue sheet uses the same timing preprocessing and outro qualification as
/// `LyricsView`, without creating a view, display link, Metal device, playback
/// clock or background task. Construction is synchronous and nonisolated, so it
/// is safe to perform on any thread or actor; the value is `Sendable` and
/// immutable after initialization.
///
/// Recreate the sheet when the document, timing/outro configuration or effective
/// media duration changes. Do not rebuild it per frame or per seek. The sheet is
/// a static timing snapshot, not realtime playback state: playing/highlighted
/// rows, focus, interlude progress, spring motion, fading and manual browsing
/// still come from `LyricsFrame` and the native view/controller state.
///
/// Only `behavior.timing` and `behavior.outro` are read from `configuration`;
/// typography, layout, appearance, motion, content, interaction and performance
/// settings do not affect the sheet. Pass the same configuration as the native
/// view when both should share timing behavior.
public struct LyricsCueSheet: Equatable, Hashable, Sendable {
    /// Prepared groups in presentation order.
    ///
    /// All ranges are in media seconds. `trackOffset`, lead-in, near-switch
    /// handling, short-gap bridging, background yielding and malformed-time
    /// repair are already applied; do not apply them again. The primary line's
    /// range is the group's active interval. Background lines and word, ruby,
    /// translation and romanization ranges are prepared on the same display
    /// timeline, and the main/background line ranges are finite and closed. Open
    /// source line ends are repaired on this display copy only.
    ///
    /// Visual lead-in is included in these ranges. Use `seekTime(forGroup:)` for
    /// tap/seek targets instead of `groups[index].main.range.start`.
    ///
    /// With abnormal overlapping or malformed input, a later group's prepared
    /// start can precede an earlier group's prepared start. Do not assume starts
    /// are strictly increasing or binary-search this array to infer the current
    /// playback row.
    public let groups: [LyricGroup]

    /// Unmodified source groups aligned with `groups` by index.
    ///
    /// The array uses the same presentation order as `groups`, which is not
    /// necessarily `document.groups` order. Source text, open ends (`end == nil`),
    /// malformed/negative/non-finite timestamps and `isEndEstimated` flags are
    /// preserved. Duplicate `sourceID` values are allowed, so look up source
    /// content by the same index rather than indexing `document.groups`.
    public let sourceGroups: [LyricGroup]

    /// Interlude markers in prepared media seconds, matching the markers reported
    /// by `LyricsView`.
    ///
    /// An `anchor` of `-1` marks an intro; otherwise it is the index of the
    /// preceding display group. Trailing outro time is represented by
    /// `outroRange`, not by an interlude. Marker visibility and animation are
    /// realtime frame state.
    public let interludes: [LyricInterlude]

    /// Effective media duration in seconds, or `nil` when unknown.
    ///
    /// A positive finite host `mediaDuration` takes precedence over a positive
    /// finite `document.mediaDuration`; invalid values fall back to the document.
    public let mediaDuration: Double?

    /// Source-time range qualifying for long-outro auto-hide.
    ///
    /// This is `[reliableLyricEndTime, effectiveMediaDuration)` derived from the
    /// source document, independent of `trackOffset` and visual timing repair. It
    /// is `nil` when auto-hide is disabled, the duration is unknown or too short,
    /// or the source end is open/malformed/estimated. It is not the fade window or
    /// the live `LyricsOutroState`; use `LyricsFrame.outro` for realtime state.
    public let outroRange: LyricRange?

    private let seekOffset: Double

    /// Creates a cue sheet using the same timing defaults as a new `LyricsView`.
    ///
    /// - Parameters:
    ///   - document: The source lyric document. It is not modified.
    ///   - configuration: The same configuration type used by `LyricsView`. Only
    ///     `behavior.timing` and `behavior.outro` affect the sheet.
    ///   - mediaDuration: Optional host media duration in seconds. It overrides
    ///     the document duration only when it is finite and greater than zero;
    ///     otherwise the document duration is used. `nil` is treated as unknown.
    ///
    /// Construction is synchronous and does not require the main actor.
    public init(
        document: LyricsDocument,
        configuration: LyricsConfiguration = .init(),
        mediaDuration: Double? = nil
    ) {
        let prepared = TimingPolicy.prepare(document, configuration, mediaDurationOverride: mediaDuration)
        groups = prepared.map(\.displayGroup)
        sourceGroups = prepared.map(\.source)
        interludes = LyricsTimeline(prepared: prepared, configuration: configuration).interludes
        self.mediaDuration = OutroController.effectiveMediaDuration(document: document, hostOverride: mediaDuration)
        outroRange = OutroController.qualifyingRange(
            document: document, mediaDuration: self.mediaDuration, config: configuration
        )
        seekOffset = configuration.resolvedSeekOffset
    }

    /// Returns the source-time seek target for the group at a display index.
    ///
    /// The result is `max(0, sourceGroups[index].main.range.start + resolved seekOffset)`
    /// in media seconds. Visual lead-in and `trackOffset` are not part of the
    /// calculation. Returns `nil` for an out-of-range index or a non-finite source
    /// start. `index` must refer to the same index in `groups` and `sourceGroups`.
    public func seekTime(forGroup index: Int) -> Double? {
        guard sourceGroups.indices.contains(index) else { return nil }
        return TimingPolicy.seekTime(for: sourceGroups[index], offset: seekOffset)
    }
}
