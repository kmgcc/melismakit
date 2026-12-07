import Foundation

/// A single vocal lyric line (foreground, duet, or background vocal).
public struct LyricLine: Equatable, Hashable, Codable, Sendable {
    /// Optional identifier preserved from the source document (e.g. `xml:id` or `itunes:key`).
    public var sourceID: String?
    public var range: LyricRange
    public var words: [LyricWord]
    public var translations: [LyricTextLayer]
    public var romanizations: [LyricTextLayer]
    /// Whether the source format declared word-level timing for this line.
    public var isWordTimed: Bool
    public var isBackground: Bool
    public var isDuet: Bool
    public var agent: String
    public var language: String
    /// Optional song structure section (e.g. `Verse`, `Chorus`).
    public var songPart: String?
    /// Source-order block index used to distinguish repeated song parts.
    public var blockIndex: Int?
    /// True when `range.end` was synthesized or estimated by repair/cleaning rather than authored in the source.
    /// Estimated end times are excluded from reliable long-outro detection.
    public var isEndEstimated: Bool

    /// Full text of the line formed by joining its words.
    public var text: String {
        words.map(\.text).joined()
    }

    /// True when this line has a valid, authored (non-estimated) closed end time.
    public var hasReliableEnd: Bool {
        range.isClosed && !isEndEstimated
    }

    /// Whether this line contains at least two non-whitespace words with distinct valid timing (> 1 ms).
    public var hasEffectiveWordTiming: Bool {
        var first: (start: Double, end: Double?)?
        var count = 0
        for word in words {
            guard !word.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  word.range.isValid else { continue }
            count += 1
            if let first {
                let startDiffers = abs(word.range.start - first.start) > 0.001
                let endDiffers: Bool = {
                    switch (word.range.end, first.end) {
                    case let (lhs?, rhs?):
                        return abs(lhs - rhs) > 0.001
                    case (nil, nil):
                        return false
                    default:
                        return true
                    }
                }()
                if startDiffers || endDiffers {
                    return count >= 2
                }
            } else {
                first = (word.range.start, word.range.end)
            }
        }
        return false
    }

    public init(
        sourceID: String? = nil,
        range: LyricRange,
        words: [LyricWord],
        translations: [LyricTextLayer] = [],
        romanizations: [LyricTextLayer] = [],
        isWordTimed: Bool = false,
        isBackground: Bool = false,
        isDuet: Bool = false,
        agent: String = "",
        language: String = "",
        songPart: String? = nil,
        blockIndex: Int? = nil,
        isEndEstimated: Bool = false
    ) {
        self.sourceID = sourceID
        self.range = range
        self.words = words
        self.translations = translations
        self.romanizations = romanizations
        self.isWordTimed = isWordTimed
        self.isBackground = isBackground
        self.isDuet = isDuet
        self.agent = agent
        self.language = language
        self.songPart = songPart
        self.blockIndex = blockIndex
        self.isEndEstimated = isEndEstimated
    }

    /// Convenience initializer for line-timed lyrics from plain text.
    public init(
        sourceID: String? = nil,
        range: LyricRange,
        text: String,
        translations: [LyricTextLayer] = [],
        romanizations: [LyricTextLayer] = [],
        isBackground: Bool = false,
        isDuet: Bool = false,
        agent: String = "",
        language: String = "",
        songPart: String? = nil,
        blockIndex: Int? = nil,
        isEndEstimated: Bool = false
    ) {
        let word = text.isEmpty ? [] : [LyricWord(text: text, range: range)]
        self.init(
            sourceID: sourceID,
            range: range,
            words: word,
            translations: translations,
            romanizations: romanizations,
            isWordTimed: false,
            isBackground: isBackground,
            isDuet: isDuet,
            agent: agent,
            language: language,
            songPart: songPart,
            blockIndex: blockIndex,
            isEndEstimated: isEndEstimated
        )
    }
}

/// A foreground lyric line paired with at most one optional background vocal line.
public struct LyricGroup: Equatable, Hashable, Codable, Sendable {
    public var main: LyricLine
    public var background: LyricLine?

    /// Source identifier of the primary line, if present.
    public var sourceID: String? {
        main.sourceID
    }

    public init(main: LyricLine, background: LyricLine? = nil) {
        self.main = main
        self.background = background
    }
}
