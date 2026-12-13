import Foundation
import MelismaModel

/// Folds paired same-timestamp bilingual lines directly at the `LyricsDocument` model level.
///
/// Many LRC exports emit translations as a second line sharing the exact timestamp of the original:
/// ```text
/// [00:12.34]Original line
/// [00:12.34]Translated line
/// ```
/// Folding only triggers when:
/// - Each pair is unannotated, with no background, performer, existing layers, or timed secondary;
/// - No timestamp has 3 or more lines;
/// - At least 2 timestamps appear as pairs; and
/// - Paired timestamps account for at least 50% of all distinct timestamps.
internal enum BilingualLineFolder {
    internal static func fold(
        _ groups: [LyricGroup],
        translationLanguage: String
    ) -> (groups: [LyricGroup], foldedCount: Int) {
        var indicesByTimeMs: [Int: [Int]] = [:]
        for (index, group) in groups.enumerated() {
            let visible = group.main.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !visible.isEmpty, group.main.range.start.isFinite else { continue }
            guard let ms = Int(exactly: (group.main.range.start * 1000.0).rounded()) else { continue }
            indicesByTimeMs[ms, default: []].append(index)
        }

        let buckets = Array(indicesByTimeMs.values)
        let pairs = buckets.filter { bucket in
            guard bucket.count == 2 else { return false }
            let secondary = groups[bucket[1]].main
            guard !secondary.isWordTimed, !secondary.hasEffectiveWordTiming else { return false }
            return bucket.allSatisfy { index in
                let group = groups[index]
                let line = group.main
                return group.background == nil && !line.isBackground && !line.isDuet
                    && line.agent.isEmpty && line.translations.isEmpty && line.romanizations.isEmpty
                    && !RoleInference.hasSpeakerPrefix(line)
            }
        }
        guard pairs.count >= 2,
              pairs.count * 2 >= buckets.count,
              buckets.allSatisfy({ $0.count <= 2 }) else {
            return (groups, 0)
        }

        var translationSourceForPrimary: [Int: Int] = [:]
        var removedIndices = Set<Int>()
        for pair in pairs {
            translationSourceForPrimary[pair[0]] = pair[1]
            removedIndices.insert(pair[1])
        }

        var output: [LyricGroup] = []
        output.reserveCapacity(groups.count - removedIndices.count)
        var foldedCount = 0

        for (index, var group) in groups.enumerated() {
            if removedIndices.contains(index) {
                continue
            }
            if let sourceIndex = translationSourceForPrimary[index] {
                let translationGroup = groups[sourceIndex]
                let transText = translationGroup.main.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !transText.isEmpty {
                    group.main.translations.append(
                        LyricTextLayer(language: translationLanguage, text: transText)
                    )
                    foldedCount += 1
                }
            }
            output.append(group)
        }

        return (output, foldedCount)
    }
}
