import Foundation
import MelismaModel

/// Configuration for semantic cleaning and heuristic role inference (`LyricsCleaner`).
public struct LyricsCleanOptions: Equatable, Hashable, Sendable {
    /// Fold same-timestamp companion lines into the primary line: a translation, or a romanization
    /// and a translation under a Chinese, Japanese, or Korean original.
    public var foldPairedBilingualLines: Bool
    /// Language tag assigned to folded bilingual translations (defaults to `""` to remain language-neutral).
    public var pairedBilingualTranslationLanguage: String

    /// Strip producer/songwriter/copyright/watermark credit lines, platform notices, and intro `Title - Artist` lines.
    ///
    /// Between lyric lines, vocal-part labels (such as `Chorus: ...` or Chinese `主唱：…`, `歌手甲：…`, `和声：…`)
    /// are kept unless adjacent to other credits.
    public var stripCreditLines: Bool
    /// Keywords and notices to add to or leave out of `stripCreditLines` (default `.standard`).
    public var creditRules: LyricsCreditRules = .standard
    /// Optional external track title hint combined with `document.metadata[LyricsMetadataKey.title]`.
    public var trackTitleHint: String?
    /// Optional external track artist hint combined with `document.metadata[LyricsMetadataKey.artist]`.
    public var trackArtistHint: String?

    /// Detect instrumental placeholder lyrics (e.g. `"Instrumental"` or `"纯音乐，请欣赏"`) and set `report.isInstrumentalPlaceholder`.
    public var detectInstrumentalPlaceholder: Bool
    /// When an instrumental placeholder is detected, clear `document.groups` (never throws).
    public var dropInstrumentalPlaceholder: Bool

    /// Truncate open line-timed lyrics (`isOpen == true && !isWordTimed`) before long interludes
    /// using an estimated singing duration so interlude animations are preserved.
    ///
    /// Truncated lines are marked `isEndEstimated = true`. Authored closed lines (`isOpen == false`) are never truncated.
    public var truncateLongInterludes: Bool
    /// Minimum excess gap (seconds) beyond estimated singing duration required to trigger truncation (default `4.0`, clamped `>= 1.0`).
    public var interludeThreshold: Double

    /// Heuristically infer duet parts from multi-speaker prefixes (requires >= 2 distinct non-credit speakers).
    public var inferSpeakerDuet: Bool
    /// Heuristically move round-bracket vocals into `LyricGroup.background`: inline clauses, and
    /// clauses whose opening and closing brackets sit on two adjacent lines.
    public var inferBracketBackground: Bool
    /// Heuristically mark whole-line round-bracket lines as duet (`isDuet = true`).
    public var inferBracketDuet: Bool

    public init(
        foldPairedBilingualLines: Bool = true,
        pairedBilingualTranslationLanguage: String = "",
        stripCreditLines: Bool = true,
        trackTitleHint: String? = nil,
        trackArtistHint: String? = nil,
        detectInstrumentalPlaceholder: Bool = true,
        dropInstrumentalPlaceholder: Bool = true,
        truncateLongInterludes: Bool = true,
        interludeThreshold: Double = 4.0,
        inferSpeakerDuet: Bool = false,
        inferBracketBackground: Bool = false,
        inferBracketDuet: Bool = false
    ) {
        self.foldPairedBilingualLines = foldPairedBilingualLines
        self.pairedBilingualTranslationLanguage = pairedBilingualTranslationLanguage
        self.stripCreditLines = stripCreditLines
        self.trackTitleHint = trackTitleHint
        self.trackArtistHint = trackArtistHint
        self.detectInstrumentalPlaceholder = detectInstrumentalPlaceholder
        self.dropInstrumentalPlaceholder = dropInstrumentalPlaceholder
        self.truncateLongInterludes = truncateLongInterludes
        self.interludeThreshold = interludeThreshold
        self.inferSpeakerDuet = inferSpeakerDuet
        self.inferBracketBackground = inferBracketBackground
        self.inferBracketDuet = inferBracketDuet
    }

    /// Disables all cleaning and inference rules.
    public static let none = LyricsCleanOptions(
        foldPairedBilingualLines: false,
        pairedBilingualTranslationLanguage: "",
        stripCreditLines: false,
        trackTitleHint: nil,
        trackArtistHint: nil,
        detectInstrumentalPlaceholder: false,
        dropInstrumentalPlaceholder: false,
        truncateLongInterludes: false,
        interludeThreshold: 4.0,
        inferSpeakerDuet: false,
        inferBracketBackground: false,
        inferBracketDuet: false
    )

    /// Recommended player preset: folds paired bilingual lines, strips credits, detects/drops
    /// instrumental placeholders, and truncates long interludes on open line-timed lyrics.
    public static let playback = LyricsCleanOptions()
}

/// Reason a lyric line was removed by `LyricsCleaner`.
public enum LyricsLineRemovalReason: String, CaseIterable, Hashable, Codable, Sendable {
    case creditLine
    case introTitleHeader
    case instrumentalPlaceholder
    case standaloneSpeakerLabel
}

/// Record of a single line removed by `LyricsCleaner`.
public struct LyricsRemovedLineRecord: Equatable, Hashable, Codable, Sendable {
    public var originalIndex: Int
    public var startTime: Double
    public var text: String
    public var reason: LyricsLineRemovalReason

    public init(
        originalIndex: Int,
        startTime: Double,
        text: String,
        reason: LyricsLineRemovalReason
    ) {
        self.originalIndex = originalIndex
        self.startTime = startTime
        self.text = text
        self.reason = reason
    }
}

/// Structured audit report of all mutations performed by `LyricsCleaner`.
public struct LyricsCleanReport: Equatable, Hashable, Codable, Sendable {
    public var isInstrumentalPlaceholder: Bool
    /// Translation lines folded into the line they translate.
    public var foldedBilingualLineCount: Int
    /// Romanization lines folded into the line they transcribe.
    public var foldedRomanizationLineCount: Int = 0
    public var removedLines: [LyricsRemovedLineRecord]
    public var truncatedInterludeLineCount: Int
    public var inferredDuetLineCount: Int
    public var inferredBackgroundLineCount: Int

    public init(
        isInstrumentalPlaceholder: Bool = false,
        foldedBilingualLineCount: Int = 0,
        removedLines: [LyricsRemovedLineRecord] = [],
        truncatedInterludeLineCount: Int = 0,
        inferredDuetLineCount: Int = 0,
        inferredBackgroundLineCount: Int = 0
    ) {
        self.isInstrumentalPlaceholder = isInstrumentalPlaceholder
        self.foldedBilingualLineCount = foldedBilingualLineCount
        self.removedLines = removedLines
        self.truncatedInterludeLineCount = truncatedInterludeLineCount
        self.inferredDuetLineCount = inferredDuetLineCount
        self.inferredBackgroundLineCount = inferredBackgroundLineCount
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isInstrumentalPlaceholder = try container.decode(Bool.self, forKey: .isInstrumentalPlaceholder)
        foldedBilingualLineCount = try container.decode(Int.self, forKey: .foldedBilingualLineCount)
        removedLines = try container.decode([LyricsRemovedLineRecord].self, forKey: .removedLines)
        truncatedInterludeLineCount = try container.decode(Int.self, forKey: .truncatedInterludeLineCount)
        inferredDuetLineCount = try container.decode(Int.self, forKey: .inferredDuetLineCount)
        inferredBackgroundLineCount = try container.decode(Int.self, forKey: .inferredBackgroundLineCount)
        // Absent from reports encoded by earlier versions.
        foldedRomanizationLineCount = try container.decodeIfPresent(Int.self, forKey: .foldedRomanizationLineCount) ?? 0
    }
}

/// Semantic cleaner and heuristic vocal role inference engine operating directly on `LyricsDocument`.
public struct LyricsCleaner: Sendable {
    public init() {}

    public func clean(
        _ document: LyricsDocument,
        options: LyricsCleanOptions = .playback
    ) -> (document: LyricsDocument, report: LyricsCleanReport) {
        var doc = document
        var report = LyricsCleanReport()
        cleanPhaseA(&doc, options: options, report: &report)
        if options.truncateLongInterludes {
            truncateLongInterludes(&doc, threshold: options.interludeThreshold, report: &report)
        }
        cleanPhaseB(&doc, options: options, report: &report)
        cleanPhaseC(&doc, options: options, report: &report)
        return (doc, report)
    }

    // MARK: - Pipeline-Composable Phases

    /// Phase A: bilingual folding, credit stripping, instrumental placeholder detection, speaker duet inference.
    internal func cleanPhaseA(
        _ document: inout LyricsDocument,
        options: LyricsCleanOptions,
        report: inout LyricsCleanReport
    ) {
        if options.foldPairedBilingualLines {
            let folded = BilingualLineFolder.fold(
                document.groups,
                translationLanguage: options.pairedBilingualTranslationLanguage
            )
            document.groups = folded.groups
            report.foldedBilingualLineCount += folded.translationCount
            report.foldedRomanizationLineCount += folded.romanizationCount
        }

        if options.stripCreditLines {
            let stripped = CreditLineRules.stripCredits(
                from: document.groups,
                metadata: document.metadata,
                titleHint: options.trackTitleHint,
                artistHint: options.trackArtistHint,
                rules: options.creditRules
            )
            document.groups = stripped.groups
            report.removedLines.append(contentsOf: stripped.removed)
        }

        if options.detectInstrumentalPlaceholder {
            if InstrumentalDetector.isInstrumentalPlaceholder(document.groups) {
                report.isInstrumentalPlaceholder = true
                if options.dropInstrumentalPlaceholder {
                    for (idx, group) in document.groups.enumerated() {
                        report.removedLines.append(LyricsRemovedLineRecord(
                            originalIndex: idx,
                            startTime: group.main.range.start,
                            text: group.main.text.trimmingCharacters(in: .whitespacesAndNewlines),
                            reason: .instrumentalPlaceholder
                        ))
                    }
                    document.groups = []
                }
            }
        }

        if options.inferSpeakerDuet, !document.groups.isEmpty {
            let inferred = RoleInference.applySpeakerDuet(to: document.groups)
            document.groups = inferred.groups
            report.removedLines.append(contentsOf: inferred.removed)
            report.inferredDuetLineCount += inferred.inferredDuetCount
        }
    }

    /// Truncates open line-timed lyrics (`isOpen == true && !isWordTimed`) before long interludes.
    /// Marks truncated lines `isEndEstimated = true` and never modifies authored closed lines (`isOpen == false`).
    internal func truncateLongInterludes(
        _ document: inout LyricsDocument,
        threshold: Double,
        report: inout LyricsCleanReport
    ) {
        let safeThreshold = threshold.isFinite ? max(1.0, threshold) : 4.0

        for i in document.groups.indices {
            let line = document.groups[i].main
            guard line.range.isOpen, !line.isWordTimed, !line.isBackground else {
                continue
            }

            // Find the next non-background main line strictly after this line's start.
            var nextStart: Double?
            if i + 1 < document.groups.count {
                for j in (i + 1)..<document.groups.count {
                    let candidate = document.groups[j].main
                    if candidate.isBackground { continue }
                    if candidate.range.start > line.range.start {
                        nextStart = candidate.range.start
                        break
                    }
                }
            }
            guard let nextStart else { continue }

            let rawDuration = nextStart - line.range.start
            let estimatedSingingDuration = LyricsDurationEstimate.line(line.text)

            if rawDuration > estimatedSingingDuration + safeThreshold {
                let truncatedEnd = line.range.start + estimatedSingingDuration
                document.groups[i].main.range.end = truncatedEnd
                document.groups[i].main.isEndEstimated = true
                if document.groups[i].main.words.count == 1,
                   document.groups[i].main.words[0].range.isOpen {
                    document.groups[i].main.words[0].range.end = truncatedEnd
                }
                report.truncatedInterludeLineCount += 1
            }
        }
    }

    /// Phase B: bracket-based background and duet inference (runs after closing/attaching).
    internal func cleanPhaseB(
        _ document: inout LyricsDocument,
        options: LyricsCleanOptions,
        report: inout LyricsCleanReport
    ) {
        guard options.inferBracketBackground || options.inferBracketDuet else { return }
        let inferred = RoleInference.applyBracketInference(
            to: document.groups,
            inferBackground: options.inferBracketBackground,
            inferDuet: options.inferBracketDuet
        )
        document.groups = inferred.groups
        report.inferredDuetLineCount += inferred.inferredDuetCount
        report.inferredBackgroundLineCount += inferred.inferredBackgroundCount
    }

    /// Phase C: joins round brackets split across two lines into one background line.
    /// Runs after side tracks are merged, while each source line can still be matched by its own time.
    internal func cleanPhaseC(
        _ document: inout LyricsDocument,
        options: LyricsCleanOptions,
        report: inout LyricsCleanReport
    ) {
        guard options.inferBracketBackground else { return }
        let inferred = RoleInference.applySplitBracketBackground(to: document.groups)
        document.groups = inferred.groups
        report.inferredBackgroundLineCount += inferred.inferredBackgroundCount
    }
}
