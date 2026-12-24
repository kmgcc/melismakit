import Foundation

/// Singing-time estimates (seconds) for text whose end the source does not state.
internal enum LyricsDurationEstimate {
    /// Whole line: 2.5–8 s, growing with the number of words or CJK characters.
    internal static func line(_ text: String) -> Double {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = trimmed.split(whereSeparator: \.isWhitespace)
        let singing: Double
        if tokens.count > 1 {
            // Spaces separate words in Latin scripts but whole phrases in CJK ones.
            singing = tokens.reduce(0) { total, token in
                let characters = token.unicodeScalars.count(where: LyricsScript.isCJK)
                return total + (characters > 0 ? Double(characters) * 0.35 : 0.45)
            }
        } else {
            singing = Double(max(1, trimmed.count)) * 0.35
        }
        return max(2.5, min(singing + 1.2, 8.0))
    }

    /// Single timed word: 0.35 s per syllable, at least `minimum` and at most 3 s (or `minimum`, if longer).
    internal static func word(_ text: String, minimum: Double = 0.5) -> Double {
        max(minimum, min(Double(LyricsScript.syllableCount(of: text)) * 0.35, 3.0))
    }
}

/// Script tests shared by duration estimates and same-timestamp folding.
internal enum LyricsScript {
    /// Han, kana, or Hangul: scripts sung at roughly one syllable per character.
    internal static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3005, 0x3040...0x30FA, 0x31F0...0x31FF, 0x3400...0x4DBF, 0x4E00...0x9FFF,
             0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFF66...0xFF9D, 0x20000...0x3FFFF:
            return true
        default:
            return false
        }
    }

    internal static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isCJK)
    }

    /// True when the text has letters and all of them are Latin.
    internal static func isLatinOnly(_ text: String) -> Bool {
        var hasLetter = false
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            guard scalar.value < 0x250 || (0x1E00...0x1EFF).contains(scalar.value)
                    || (0x300...0x36F).contains(scalar.value) else { return false }
            hasLetter = true
        }
        return hasLetter
    }

    /// Lowercased letter runs without diacritics (`"Shin'ai  ē"` -> `["shin", "ai", "e"]`).
    internal static func latinTokens(in text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .split { !$0.isASCII || !$0.isLetter }
            .map(String.init)
    }

    /// CJK characters plus Latin vowel groups; at least 1.
    internal static func syllableCount(of text: String) -> Int {
        let characters = text.unicodeScalars.count(where: isCJK)
        let latin = latinTokens(in: text).reduce(0) { $0 + max(1, vowelGroupCount(in: $1)) }
        return max(1, characters + latin)
    }

    private static func vowelGroupCount(in token: String) -> Int {
        token.split { !"aeiouy".contains($0) }.count
    }

    // MARK: - Romanization

    private static let singleOnsets = Set("bcdfghjklmnpqrstvwxyz".map(String.init))
    private static let onsets = singleOnsets.union(["", "ch", "sh", "zh", "ts", "ng", "kk", "tt", "pp", "ss", "jj"])
    private static let codas: Set<String> = ["", "n", "m", "ng", "k", "t", "p", "l", "h", "b"]

    /// Whether a token from `latinTokens` splits into open or lightly closed syllables, as romaji,
    /// pinyin, Jyutping, and romanized Korean do. Most English words end in or contain clusters that do not.
    internal static func isRomanizedToken(_ token: String) -> Bool {
        if token == "n" { return true }
        let clusters = token.split(omittingEmptySubsequences: false) { "aeiou".contains($0) }.map(String.init)
        guard clusters.count > 1, let first = clusters.first, let last = clusters.last else { return false }
        return isOnset(first) && codas.contains(last)
            && clusters.dropFirst().dropLast().allSatisfy(isMedialCluster)
    }

    private static func isOnset(_ cluster: String) -> Bool {
        if onsets.contains(cluster) { return true }
        guard let glide = cluster.last, glide == "y" || glide == "w" else { return false }
        return onsets.contains(String(cluster.dropLast()))
    }

    private static func isMedialCluster(_ cluster: String) -> Bool {
        cluster.indices.contains { split in
            codas.contains(String(cluster[..<split])) && isOnset(String(cluster[split...]))
        } || isOnset(cluster) || (cluster.first == "s" && isOnset(String(cluster.dropFirst())))
    }
}
