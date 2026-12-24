import Foundation
import MelismaModel

/// Semantic role of a side lyric track merged into a primary `LyricsDocument`.
public enum LyricsTrackRole: String, CaseIterable, Hashable, Codable, Sendable {
    case translation
    case romanization
}

/// Configuration for merging a translation or romanization side track into a primary `LyricsDocument`.
public struct LyricsTrackMergeOptions: Equatable, Hashable, Sendable {
    public var role: LyricsTrackRole
    /// Language tag assigned to merged layers (default `""` to remain language-neutral).
    public var language: String
    /// Whether to apply the side track's own `[offset:]` metadata before matching (default `true`).
    public var applyOffsetMetadata: Bool
    /// Whether to filter out credit/copyright lines in the side track before matching (default `true`).
    public var stripCreditLines: Bool
    /// Keywords and notices to add to or leave out of `stripCreditLines` (default `.standard`).
    /// `LyricsPipeline` replaces `.standard` with the rules of its `LyricsCleanOptions`.
    public var creditRules: LyricsCreditRules = .standard
    /// Whether to ignore `//`-prefixed comment lines common in translation LRC files (default `true`).
    public var ignoreCommentLines: Bool
    /// Tier 1 exact match threshold in seconds (default `0.02`).
    public var exactTolerance: Double
    /// Tier 2 regular early lead tolerance in seconds (default `0.8`).
    public var earlyTolerance: Double
    /// Tier 3 maximum distance inside the target line window in seconds (default `2.5`).
    public var insideLineTolerance: Double
    /// Tier 4 bidirectional fallback tolerance in seconds (default `1.2`).
    public var fallbackTolerance: Double
    /// Tier 5 extended early lead tolerance in seconds for early post-interlude translations (default `8.0`).
    public var extendedEarlyTolerance: Double
    /// When the matched primary group already has a `background` vocal line, split trailing parenthetical
    /// translation text onto `background.translations` (default `true`).
    public var splitTrailingBackgroundParentheses: Bool

    public init(
        role: LyricsTrackRole,
        language: String = "",
        applyOffsetMetadata: Bool = true,
        stripCreditLines: Bool = true,
        ignoreCommentLines: Bool = true,
        exactTolerance: Double = 0.02,
        earlyTolerance: Double = 0.8,
        insideLineTolerance: Double = 2.5,
        fallbackTolerance: Double = 1.2,
        extendedEarlyTolerance: Double = 8.0,
        splitTrailingBackgroundParentheses: Bool = true
    ) {
        self.role = role
        self.language = language
        self.applyOffsetMetadata = applyOffsetMetadata
        self.stripCreditLines = stripCreditLines
        self.ignoreCommentLines = ignoreCommentLines
        self.exactTolerance = max(0, exactTolerance)
        self.earlyTolerance = max(0, earlyTolerance)
        self.insideLineTolerance = max(0, insideLineTolerance)
        self.fallbackTolerance = max(0, fallbackTolerance)
        self.extendedEarlyTolerance = max(0, extendedEarlyTolerance)
        self.splitTrailingBackgroundParentheses = splitTrailingBackgroundParentheses
    }
}

/// Summary report emitted by `LyricsTrackMerger`.
public struct LyricsTrackMergeReport: Equatable, Hashable, Codable, Sendable {
    public var matchedCount: Int
    public var unmatchedSourceCount: Int
    public var skippedCommentOrCreditCount: Int

    public init(
        matchedCount: Int = 0,
        unmatchedSourceCount: Int = 0,
        skippedCommentOrCreditCount: Int = 0
    ) {
        self.matchedCount = matchedCount
        self.unmatchedSourceCount = unmatchedSourceCount
        self.skippedCommentOrCreditCount = skippedCommentOrCreditCount
    }
}

/// Tolerance-scored 1-to-1 merger attaching a translation or romanization `LyricsDocument` onto a primary document.
public struct LyricsTrackMerger: Sendable {
    public init() {}

    public func merge(
        _ sideTrack: LyricsDocument,
        into primary: LyricsDocument,
        options: LyricsTrackMergeOptions
    ) -> (document: LyricsDocument, report: LyricsTrackMergeReport) {
        var preparedSide = sideTrack
        if options.applyOffsetMetadata {
            var offsetReport = LyricsRepairReport()
            LyricsRepairer().applyOffsetMetadata(&preparedSide, report: &offsetReport)
        }

        var report = LyricsTrackMergeReport()
        struct SideEntry {
            var time: Double
            var text: String
            var timedWords: [LyricWord]?
        }

        var entries: [SideEntry] = []
        entries.reserveCapacity(preparedSide.groups.count)
        let creditIndices = options.stripCreditLines
            ? CreditLineRules.sideTrackCreditIndices(in: preparedSide.groups.map(\.main.text), rules: options.creditRules)
            : []

        for (index, group) in preparedSide.groups.enumerated() {
            let trimmed = group.main.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, group.main.range.start.isFinite else { continue }

            if options.ignoreCommentLines, trimmed.hasPrefix("//") {
                report.skippedCommentOrCreditCount += 1
                continue
            }

            if creditIndices.contains(index) {
                report.skippedCommentOrCreditCount += 1
                continue
            }

            let timedWords: [LyricWord]? = group.main.hasEffectiveWordTiming ? group.main.words : nil
            entries.append(SideEntry(time: group.main.range.start, text: trimmed, timedWords: timedWords))
        }

        guard !primary.groups.isEmpty, !entries.isEmpty else {
            report.unmatchedSourceCount = entries.count
            return (primary, report)
        }

        var result = primary
        var usedGroupIndices = Set<Int>()

        for entry in entries {
            let candidates = targetCandidates(
                for: entry.time,
                in: result.groups,
                options: options
            )
            guard let chosen = candidates.first(where: { !usedGroupIndices.contains($0.index) }) else {
                report.unmatchedSourceCount += 1
                continue
            }

            usedGroupIndices.insert(chosen.index)
            report.matchedCount += 1

            let targetIndex = chosen.index
            if options.role == .translation,
               options.splitTrailingBackgroundParentheses,
               result.groups[targetIndex].background != nil {
                let split = RoleInference.splitTrailingParenthetical(entry.text)
                if !split.main.isEmpty {
                    result.groups[targetIndex].main.translations.append(
                        LyricTextLayer(language: options.language, text: split.main)
                    )
                }
                if let bgText = split.background, !bgText.isEmpty {
                    result.groups[targetIndex].background?.translations.append(
                        LyricTextLayer(language: options.language, text: bgText)
                    )
                }
            } else {
                let layer: LyricTextLayer
                if let words = entry.timedWords {
                    layer = LyricTextLayer(language: options.language, words: words)
                } else {
                    layer = LyricTextLayer(language: options.language, text: entry.text)
                }
                switch options.role {
                case .translation:
                    result.groups[targetIndex].main.translations.append(layer)
                case .romanization:
                    result.groups[targetIndex].main.romanizations.append(layer)
                }
            }
        }

        return (result, report)
    }

    /// 5-tier deterministic scoring (lower score wins; ties broken by group index ascending):
    /// 1. Exact hit: `|t_side - t_main| <= exactTolerance` -> `distance`
    /// 2. Regular early lead: `0 < t_main - t_side <= earlyTolerance` -> `10 + lead`
    /// 3. Inside line window: `t_side in [t_main, nextMainStart)` && `distance <= max(fallback, inside)` -> `20 + distance`
    /// 4. Bidirectional fallback: `distance <= fallbackTolerance` -> `30 + distance`
    /// 5. Extended early lead: `earlyTolerance < t_main - t_side <= extendedEarlyTolerance` -> `70 + lead`
    private func targetCandidates(
        for sideTime: Double,
        in groups: [LyricGroup],
        options: LyricsTrackMergeOptions
    ) -> [(index: Int, score: Double)] {
        let effectiveInsideTolerance = max(options.fallbackTolerance, options.insideLineTolerance)
        var candidates: [(index: Int, score: Double)] = []

        for index in groups.indices {
            let lineStart = groups[index].main.range.start
            guard lineStart.isFinite else { continue }

            let nextStart = nextMainStart(after: index, in: groups)
            let distance = abs(sideTime - lineStart)
            let lead = lineStart - sideTime
            let isInsideLineWindow = sideTime >= lineStart && (nextStart.map { sideTime < $0 } ?? true)

            if distance <= options.exactTolerance {
                candidates.append((index, distance))
            } else if lead > 0, lead <= options.earlyTolerance {
                candidates.append((index, 10.0 + lead))
            } else if isInsideLineWindow, distance <= effectiveInsideTolerance {
                candidates.append((index, 20.0 + distance))
            } else if distance <= options.fallbackTolerance {
                candidates.append((index, 30.0 + distance))
            } else if lead > options.earlyTolerance, lead <= options.extendedEarlyTolerance {
                candidates.append((index, 70.0 + lead))
            }
        }

        candidates.sort { lhs, rhs in
            if lhs.score == rhs.score {
                return lhs.index < rhs.index
            }
            return lhs.score < rhs.score
        }
        return candidates
    }

    private func nextMainStart(after index: Int, in groups: [LyricGroup]) -> Double? {
        guard index + 1 < groups.count else { return nil }
        for j in (index + 1)..<groups.count where !groups[j].main.isBackground {
            let candidate = groups[j].main.range.start
            if candidate.isFinite {
                return candidate
            }
        }
        return nil
    }
}
