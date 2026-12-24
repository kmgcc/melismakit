import Foundation
import MelismaModel

/// Folds same-timestamp companion lines directly at the `LyricsDocument` model level.
///
/// Many LRC exports emit a translation, or a romanization and a translation, as extra lines sharing
/// the exact timestamp of the original:
/// ```text
/// [00:12.34]Original line
/// [00:12.34]Romanized line
/// [00:12.34]Translated line
/// ```
/// Pairs fold only when:
/// - Each pair is unannotated, with no background, performer, existing layers, or timed secondary;
/// - At least 2 timestamps appear as pairs; and
/// - Paired timestamps account for at least 50% of all distinct timestamps.
///
/// A file with 3 lines on any timestamp folds only when `romanizationColumn` recognizes the triples.
/// More than 3 lines on one timestamp always leaves the file alone.
internal enum BilingualLineFolder {
    internal struct Result {
        var groups: [LyricGroup]
        var translationCount = 0
        var romanizationCount = 0
    }

    internal static func fold(_ groups: [LyricGroup], translationLanguage: String) -> Result {
        var indicesByTimeMs: [Int: [Int]] = [:]
        for (index, group) in groups.enumerated() {
            let visible = group.main.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !visible.isEmpty, group.main.range.start.isFinite else { continue }
            guard let ms = Int(exactly: (group.main.range.start * 1000.0).rounded()) else { continue }
            indicesByTimeMs[ms, default: []].append(index)
        }

        let buckets = Array(indicesByTimeMs.values)
        guard buckets.allSatisfy({ $0.count <= 3 }) else { return Result(groups: groups) }

        let unannotated = buckets.filter { bucket in
            bucket.count > 1 && bucket.allSatisfy { isUnannotated(groups[$0]) }
        }
        let pairs = unannotated.filter { $0.count == 2 && !isTimed(groups[$0[1]].main) }
        let triples = unannotated.filter { $0.count == 3 }
        guard pairs.count + triples.count >= 2, (pairs.count + triples.count) * 2 >= buckets.count else {
            return Result(groups: groups)
        }

        var translationForPrimary: [Int: Int] = [:]
        var romanizationForPrimary: [Int: Int] = [:]
        if buckets.contains(where: { $0.count == 3 }) {
            guard let column = romanizationColumn(of: triples, in: groups) else { return Result(groups: groups) }
            for triple in triples {
                let romanized = triple[column]
                let translated = triple[3 - column]
                guard LyricsScript.isLatinOnly(groups[romanized].main.text),
                      !isTimed(groups[translated].main) else { continue }
                romanizationForPrimary[triple[0]] = romanized
                translationForPrimary[triple[0]] = translated
            }
            for pair in unannotated where pair.count == 2 {
                if isRomanization(groups[pair[1]].main.text, of: groups[pair[0]].main.text) {
                    romanizationForPrimary[pair[0]] = pair[1]
                } else if !isTimed(groups[pair[1]].main) {
                    translationForPrimary[pair[0]] = pair[1]
                }
            }
        } else {
            for pair in pairs { translationForPrimary[pair[0]] = pair[1] }
        }

        let folded = Set(translationForPrimary.values).union(romanizationForPrimary.values)
        var result = Result(groups: [])
        result.groups.reserveCapacity(groups.count - folded.count)
        for (index, var group) in groups.enumerated() where !folded.contains(index) {
            if let source = romanizationForPrimary[index] {
                let line = groups[source].main
                let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                // An English line in a Japanese song is its own romanization.
                if text.caseInsensitiveCompare(group.main.text.trimmingCharacters(in: .whitespacesAndNewlines)) != .orderedSame {
                    group.main.romanizations.append(
                        isTimed(line) ? LyricTextLayer(words: line.words) : LyricTextLayer(text: text)
                    )
                }
                result.romanizationCount += 1
            }
            if let source = translationForPrimary[index] {
                let text = groups[source].main.text.trimmingCharacters(in: .whitespacesAndNewlines)
                group.main.translations.append(LyricTextLayer(language: translationLanguage, text: text))
                result.translationCount += 1
            }
            result.groups.append(group)
        }
        return result
    }

    private static func isTimed(_ line: LyricLine) -> Bool {
        line.isWordTimed || line.hasEffectiveWordTiming
    }

    private static func isUnannotated(_ group: LyricGroup) -> Bool {
        let line = group.main
        return group.background == nil && !line.isBackground && !line.isDuet
            && line.agent.isEmpty && line.translations.isEmpty && line.romanizations.isEmpty
            && !RoleInference.hasSpeakerPrefix(line)
    }

    // MARK: - Original / Romanization / Translation Triples

    /// Share of tokens that must read as romanized syllables, and the lead required over the other column.
    private static let minimumRomanizedShare = 0.8
    private static let minimumShareLead = 0.15

    /// Position (1 or 2) of the romanization within every triple, or `nil` when the triples are just
    /// lines sung together.
    ///
    /// Judged over all triples whose first line is Chinese, Japanese, or Korean, since single lines
    /// are too short to tell romaji from English. The romanization has to read as romanized syllables
    /// clearly more than the other column does, have a fitting number of syllables for the original
    /// text, and change when the original does (a repeated ad-lib does not).
    private static func romanizationColumn(of triples: [[Int]], in groups: [LyricGroup]) -> Int? {
        let evidence = triples.map { $0.map { groups[$0].main.text } }.filter { LyricsScript.containsCJK($0[0]) }
        guard evidence.count >= 2 else { return nil }

        let shares = [1, 2].map { column in romanizedShare(of: evidence.map { $0[column] }) }
        let column = shares[0] >= shares[1] ? 1 : 2
        guard shares[column - 1] >= minimumRomanizedShare,
              shares[column - 1] - shares[2 - column] >= minimumShareLead else { return nil }

        func syllables(_ position: Int) -> Int {
            evidence.reduce(0) { $0 + LyricsScript.syllableCount(of: $1[position]) }
        }
        let ratio = Double(syllables(column)) / Double(syllables(0))
        guard (0.6...3.0).contains(ratio) else { return nil }

        let originals = Set(evidence.map { $0[0] }).count
        let romanizations = Set(evidence.map { $0[column] }).count
        return romanizations * 4 >= originals * 3 ? column : nil
    }

    private static func isRomanization(_ text: String, of original: String) -> Bool {
        LyricsScript.containsCJK(original) && romanizedShare(of: [text]) >= minimumRomanizedShare
    }

    /// Share of romanized-looking tokens; `0` when most lines are not in Latin script at all.
    private static func romanizedShare(of lines: [String]) -> Double {
        let latin = lines.filter(LyricsScript.isLatinOnly)
        guard Double(latin.count) >= Double(lines.count) * minimumRomanizedShare else { return 0 }
        let tokens = latin.flatMap(LyricsScript.latinTokens)
        guard !tokens.isEmpty else { return 0 }
        return Double(tokens.count(where: LyricsScript.isRomanizedToken)) / Double(tokens.count)
    }
}
