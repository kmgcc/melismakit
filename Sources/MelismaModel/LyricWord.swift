import Foundation

/// Phonetic ruby annotation attached to a lyric word (e.g. Japanese furigana).
public struct RubySyllable: Equatable, Hashable, Codable, Sendable {
    public var text: String
    public var range: LyricRange

    public init(text: String, range: LyricRange) {
        self.text = text
        self.range = range
    }
}

/// A timed text token inside a lyric line.
public struct LyricWord: Equatable, Hashable, Codable, Sendable {
    /// Optional identifier preserved from the source document (e.g. XML id).
    public var sourceID: String?
    public var text: String
    public var range: LyricRange
    public var ruby: [RubySyllable]
    public var romanization: String
    public var isObscene: Bool
    public var emptyBeat: Int?

    public init(
        sourceID: String? = nil,
        text: String,
        range: LyricRange,
        ruby: [RubySyllable] = [],
        romanization: String = "",
        isObscene: Bool = false,
        emptyBeat: Int? = nil
    ) {
        self.sourceID = sourceID
        self.text = text
        self.range = range
        self.ruby = ruby
        self.romanization = romanization
        self.isObscene = isObscene
        self.emptyBeat = emptyBeat
    }
}
