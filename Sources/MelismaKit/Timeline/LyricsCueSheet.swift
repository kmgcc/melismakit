import MelismaModel

/// A view-independent snapshot of the cues used by `LyricsView`.
///
/// Prepare once per document, timing/outro configuration or duration change.
/// Preparation is synchronous and can run off the main actor. A sheet holds no
/// clock or rendering state; it does not need rebuilding on a seek.
public struct LyricsCueSheet: Sendable {
    /// Presentation order and timing, including lead-in, backing vocals and
    /// adjusted words. The primary line's range is the group's active interval.
    public let groups: [LyricGroup]

    /// Unmodified inputs in the same order as `groups`, not necessarily file order.
    /// Look up original text and timestamps by index, even for duplicate source IDs.
    public let sourceGroups: [LyricGroup]

    /// Instrumental marker ranges in seconds. An intro has anchor -1; a mid-song
    /// marker is anchored to the preceding group. This excludes a trailing outro.
    public let interludes: [LyricInterlude]

    /// Effective media length in seconds, or nil if unknown.
    public let mediaDuration: Double?

    /// Source-time range qualifying for long-outro auto-hide, not the fade window.
    /// Nil when disabled, too short, or the source end or duration is unreliable.
    public let outroRange: LyricRange?

    private let seekOffset: Double

    /// Uses the same defaults as a new lyrics view. A positive finite host
    /// duration (seconds) overrides the document's duration; nil falls back to it.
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

    /// Tap target in media seconds, using the source start plus seekOffset,
    /// not the visual lead-in. Returns nil for invalid indices or nonfinite starts.
    public func seekTime(forGroup index: Int) -> Double? {
        guard sourceGroups.indices.contains(index) else { return nil }
        return TimingPolicy.seekTime(for: sourceGroups[index], offset: seekOffset)
    }
}
