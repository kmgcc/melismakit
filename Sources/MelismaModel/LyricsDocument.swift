import Foundation

/// Structured non-fatal diagnostic emitted during lyric decoding or processing.
public struct LyricsDiagnostic: Equatable, Hashable, Codable, Sendable {
    /// Severity level of a non-fatal lyric diagnostic.
    public enum Severity: String, CaseIterable, Hashable, Codable, Sendable {
        /// Informational notice about a benign normalization or structural adjustment.
        case info
        /// Recoverable issue that may reflect imperfect source data.
        case warning
    }

    public var severity: Severity
    /// Stable machine-readable diagnostic identifier (e.g. `"ttml.extraBackgroundPromoted"`).
    public var code: String
    public var message: String
    /// Optional index of the related `LyricGroup` in the document.
    public var groupIndex: Int?

    public init(
        severity: Severity,
        code: String,
        message: String,
        groupIndex: Int? = nil
    ) {
        self.severity = severity
        self.code = code
        self.message = message
        self.groupIndex = groupIndex
    }
}

/// Standard metadata keys shared across parsers, exporters, and hosts.
public enum LyricsMetadataKey {
    public static let title = "title"
    public static let artist = "artist"
    public static let album = "album"
    public static let by = "by"
    /// Source-declared offset tag (raw string, typically signed milliseconds; positive shifts lyrics earlier).
    public static let offset = "offset"
    public static let sourceFormat = "sourceFormat"
}

/// Document-level timing granularity.
public enum LyricsTimingMode: String, CaseIterable, Hashable, Codable, Sendable {
    case word = "Word"
    case line = "Line"
}

/// Format-agnostic lyric document shared by `MelismaKit` and `MelismaFormats`.
public struct LyricsDocument: Equatable, Hashable, Codable, Sendable {
    public var groups: [LyricGroup]
    /// Explicit document title when provided by source or caller; `nil` when absent.
    public var title: String?
    /// Real media duration in seconds when known; `nil` when unknown.
    public var mediaDuration: Double?
    /// Timing mode explicitly declared by the source document; `nil` when undeclared.
    public var declaredTimingMode: LyricsTimingMode?
    /// Preserved metadata keyed by name (retaining both standard keys and unknown extension keys).
    public var metadata: [String: [String]]
    public var diagnostics: [LyricsDiagnostic]

    public init(
        groups: [LyricGroup],
        title: String? = nil,
        mediaDuration: Double? = nil,
        declaredTimingMode: LyricsTimingMode? = nil,
        metadata: [String: [String]] = [:],
        diagnostics: [LyricsDiagnostic] = []
    ) {
        self.groups = groups
        self.title = title
        self.mediaDuration = mediaDuration
        self.declaredTimingMode = declaredTimingMode
        self.metadata = metadata
        self.diagnostics = diagnostics
    }

    public var isEmpty: Bool {
        groups.isEmpty
    }

    /// True if any main or background line has effective word-level timing.
    public var isWordTimed: Bool {
        groups.contains {
            $0.main.hasEffectiveWordTiming || $0.background?.hasEffectiveWordTiming == true
        }
    }

    /// Derived document timing mode based on actual effective word timing.
    public var effectiveTimingMode: LyricsTimingMode {
        isWordTimed ? .word : .line
    }

    public var hasDuet: Bool {
        groups.contains { $0.main.isDuet }
    }

    /// Resolved display title: explicit `title` takes priority, then `metadata["title"]`, then `metadata["musicName"]`.
    public var resolvedTitle: String? {
        if let title {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        if let metaTitle = metadata[LyricsMetadataKey.title]?.first {
            let trimmed = metaTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        if let musicName = metadata["musicName"]?.first {
            let trimmed = musicName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    /// Latest known valid finite time point across all main lines, background lines, and words (`end ?? start`).
    public var lastKnownLyricTime: Double? {
        var latest: Double?
        func record(_ range: LyricRange) {
            guard range.isValid else { return }
            let candidate = range.end ?? range.start
            if let current = latest {
                latest = max(current, candidate)
            } else {
                latest = candidate
            }
        }
        for group in groups {
            record(group.main.range)
            for word in group.main.words { record(word.range) }
            if let background = group.background {
                record(background.range)
                for word in background.words { record(word.range) }
            }
        }
        return latest
    }

    /// Reliable authored end time of the latest effective vocal (including duet and background lines).
    ///
    /// Returns `nil` when:
    /// - the document has no valid vocal lines; or
    /// - the latest vocal line (or any line extending to or beyond the latest reliable end) has an open (`end == nil`),
    ///   malformed, or repair-estimated (`isEndEstimated == true`) end time.
    public var reliableLyricEndTime: Double? {
        var maxReliableEnd: Double?
        var maxUnreliableAnchor: Double?

        func inspect(_ line: LyricLine) {
            let hasVisibleText = !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            guard hasVisibleText else { return }

            if line.hasReliableEnd, let end = line.range.end {
                var effectiveEnd = end
                for word in line.words where word.range.isClosed {
                    if let wordEnd = word.range.end {
                        effectiveEnd = max(effectiveEnd, wordEnd)
                    }
                }
                maxReliableEnd = maxReliableEnd.map { max($0, effectiveEnd) } ?? effectiveEnd
            } else if line.range.start.isFinite, line.range.start >= 0 {
                let anchor = (line.range.end?.isFinite == true) ? max(line.range.start, line.range.end!) : line.range.start
                maxUnreliableAnchor = maxUnreliableAnchor.map { max($0, anchor) } ?? anchor
            }
        }

        for group in groups {
            inspect(group.main)
            if let background = group.background {
                inspect(background)
            }
        }

        guard let reliableEnd = maxReliableEnd else { return nil }
        if let unreliableAnchor = maxUnreliableAnchor, unreliableAnchor >= reliableEnd - 0.001 {
            return nil
        }
        return reliableEnd
    }
}
