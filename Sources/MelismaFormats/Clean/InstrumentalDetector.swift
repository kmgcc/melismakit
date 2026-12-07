import Foundation
import MelismaModel

/// Detects instrumental placeholder lyrics (e.g. "纯音乐，请欣赏") without false positives on real songs.
internal enum InstrumentalDetector {
    private static let placeholderPatterns: Set<String> = [
        "纯音乐请欣赏",
        "纯音乐敬请欣赏",
        "纯音乐",
        "纯音乐无歌词",
        "此歌曲为没有填词的纯音乐请您欣赏",
        "此歌曲为没有填词的纯音乐请欣赏",
        "没有填词的纯音乐请欣赏",
        "instrumental",
    ]

    /// Returns `true` only when the document contains 1–2 non-empty lines whose normalized text
    /// matches a known instrumental placeholder pattern.
    internal static func isInstrumentalPlaceholder(_ groups: [LyricGroup]) -> Bool {
        let normalizedLines = groups
            .map { normalize($0.main.text) }
            .filter { !$0.isEmpty }

        guard (1...2).contains(normalizedLines.count) else {
            return false
        }

        let combined = normalizedLines.joined()
        return placeholderPatterns.contains(combined)
            || normalizedLines.allSatisfy { placeholderPatterns.contains($0) }
    }

    private static func normalize(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for scalar in text.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars {
            let character = Character(scalar)
            if character.isLetter || character.isNumber {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}
