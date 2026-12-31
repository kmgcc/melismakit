import Foundation

/// A translation or romanization layer attached to a lyric line.
///
/// Uses a single source of truth (`Content`) so plain-text and word-timed
/// layers can never drift out of sync.
public struct LyricTextLayer: Equatable, Hashable, Codable, Sendable {
    /// Storage representation of a translation or romanization layer.
    public enum Content: Equatable, Hashable, Codable, Sendable {
        /// Whole-line plain text without per-word timestamps.
        case plain(String)
        /// Word-timed sequence of `LyricWord` tokens.
        case timed([LyricWord])
    }

    public var language: String
    public var content: Content

    /// Full text of this layer, either the stored plain string or the joined word texts.
    public var text: String {
        switch content {
        case .plain(let value):
            return value
        case .timed(let words):
            return words.map(\.text).joined()
        }
    }

    /// Timed words if this layer is word-timed; empty array for plain text layers.
    public var words: [LyricWord] {
        switch content {
        case .plain:
            return []
        case .timed(let words):
            return words
        }
    }

    /// True when this layer carries timed word tokens.
    public var isWordTimed: Bool {
        if case .timed(let words) = content {
            return !words.isEmpty
        }
        return false
    }

    public init(language: String = "", content: Content) {
        self.language = language
        self.content = content
    }

    /// Convenience initializer for whole-line translations or romanizations.
    public init(language: String = "", text: String) {
        self.language = language
        self.content = .plain(text)
    }

    /// Convenience initializer for word-timed translations or romanizations.
    public init(language: String = "", words: [LyricWord]) {
        self.language = language
        self.content = .timed(words)
    }
}
