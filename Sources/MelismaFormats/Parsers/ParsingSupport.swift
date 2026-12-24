import Foundation
import MelismaModel

/// Precompiled `Sendable` regular expression wrapper for static constant patterns.
internal struct LyricsPattern: @unchecked Sendable {
    internal enum Token: Equatable, Sendable {
        case text(String)
        /// Capture groups of a match; index 0 is the full match.
        case match([String])
    }

    private let regex: NSRegularExpression

    /// Initializes from a caller-supplied pattern; `nil` when it is not a valid ICU expression.
    internal init?(untrusted pattern: String) {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        self.regex = regex
    }

    /// Initializes from a compile-time constant pattern string.
    internal init(_ pattern: String, options: NSRegularExpression.Options = []) {
        self.regex = try! NSRegularExpression(pattern: pattern, options: options)
    }

    internal func matches(_ text: String) -> Bool {
        regex.firstMatch(in: text, options: [], range: fullRange(of: text)) != nil
    }

    /// Capture groups of the first match. Non-participating groups are empty strings.
    internal func firstMatch(in text: String) -> [String]? {
        regex.firstMatch(in: text, options: [], range: fullRange(of: text))
            .map { captures($0, in: text) }
    }

    internal func allMatches(in text: String) -> [[String]] {
        regex.matches(in: text, options: [], range: fullRange(of: text))
            .map { captures($0, in: text) }
    }

    /// Splits text into alternating plain text segments and regex matches in source order.
    internal func tokens(in text: String) -> [Token] {
        var tokens: [Token] = []
        var cursor = text.startIndex
        for match in regex.matches(in: text, options: [], range: fullRange(of: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            if cursor < range.lowerBound {
                tokens.append(.text(String(text[cursor..<range.lowerBound])))
            }
            tokens.append(.match(captures(match, in: text)))
            cursor = range.upperBound
        }
        if cursor < text.endIndex {
            tokens.append(.text(String(text[cursor...])))
        }
        return tokens
    }

    internal func replacingMatches(in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(
            in: text,
            options: [],
            range: fullRange(of: text),
            withTemplate: template
        )
    }

    private func fullRange(of text: String) -> NSRange {
        NSRange(text.startIndex..., in: text)
    }

    private func captures(_ match: NSTextCheckingResult, in text: String) -> [String] {
        (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}

/// Timestamp parsing and LRC metadata tag helpers shared across parsers.
internal enum LyricsTimestamp {
    /// Body of an LRC time tag: `mm:ss`, `mm:ss.xx`, `mm:ss.xxx`, `mm:ss,xxx`, or `hh:mm:ss.xxx`.
    internal static let lrcTimePattern = #"(?:\d+:)?\d+:\d{1,2}(?:[.,]\d+)?"#

    private static let leadingLineTag = LyricsPattern(#"^\[("# + lrcTimePattern + #")\]"#)
    private static let metadataTag = LyricsPattern(#"\[([A-Za-z]+):([^\]]*)\]"#)

    internal static let lrcMetadataKeyMap: [String: String] = [
        "ti": LyricsMetadataKey.title,
        "ar": LyricsMetadataKey.artist,
        "al": LyricsMetadataKey.album,
        "by": LyricsMetadataKey.by,
        "offset": LyricsMetadataKey.offset,
        "tool": "tool",
    ]

    /// Latest time (seconds, 100 hours) taken as a real lyric position. Later ones are corrupt tags
    /// such as `[9000000000000000:00.00]`.
    internal static let latestPlausibleTime = 360_000.0

    /// Parses `mm:ss(.fff)` or `hh:mm:ss(.fff)` (with `.` or `,` decimal separator) into seconds.
    internal static func seconds(from text: String) -> Double? {
        let normalized = text.replacingOccurrences(of: ",", with: ".")
        let parts = normalized.split(separator: ":", omittingEmptySubsequences: false)
        switch parts.count {
        case 2:
            guard let minutes = Double(parts[0]),
                  let secs = Double(parts[1]),
                  minutes.isFinite, secs.isFinite,
                  minutes >= 0, secs >= 0, secs < 60 else {
                return nil
            }
            let total = minutes * 60.0 + secs
            return total.isFinite ? total : nil
        case 3:
            guard let hours = Double(parts[0]),
                  let minutes = Double(parts[1]),
                  let secs = Double(parts[2]),
                  hours.isFinite, minutes.isFinite, secs.isFinite,
                  hours >= 0, minutes >= 0, minutes < 60, secs >= 0, secs < 60 else {
                return nil
            }
            let total = hours * 3600.0 + minutes * 60.0 + secs
            return total.isFinite ? total : nil
        default:
            return nil
        }
    }

    /// Strips every leading `[time]` tag from a line, returning parsed timestamps (seconds) and the rest.
    internal static func leadingLineTimes(of line: String) -> (times: [Double], rest: String) {
        var rest = Substring(line)
        var times: [Double] = []
        while let match = leadingLineTag.firstMatch(in: String(rest)),
              let sec = seconds(from: match[1]) {
            times.append(sec)
            rest = rest.dropFirst(match[0].count)
        }
        return (times, String(rest))
    }

    /// Extracts standard LRC header tags (`[ti:]`, `[ar:]`, `[al:]`, `[by:]`, `[offset:]`, `[tool:]`).
    /// Returns `true` if the line consists purely of recognized metadata tags.
    internal static func extractMetadata(
        from trimmedLine: String,
        into metadata: inout [String: [String]]
    ) -> Bool {
        let tokens = metadataTag.tokens(in: trimmedLine)
        guard !tokens.isEmpty else { return false }

        var matchedKnownTag = false
        var hasOtherContent = false
        var extracted: [(String, String)] = []

        for token in tokens {
            switch token {
            case .text(let text):
                if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                    hasOtherContent = true
                }
            case .match(let groups):
                let tagName = groups[1].lowercased()
                if let mappedKey = lrcMetadataKeyMap[tagName] {
                    matchedKnownTag = true
                    let value = groups[2].trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty {
                        extracted.append((mappedKey, value))
                    }
                } else {
                    hasOtherContent = true
                }
            }
        }

        guard matchedKnownTag else { return false }
        for (key, value) in extracted {
            appendMetadataValue(value, forKey: key, into: &metadata)
        }
        return !hasOtherContent
    }

    internal static func appendMetadataValue(
        _ value: String,
        forKey key: String,
        into metadata: inout [String: [String]]
    ) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !metadata[key, default: []].contains(trimmed) {
            metadata[key, default: []].append(trimmed)
        }
    }

    /// Parses line-timed LRC text into `(timeSeconds, text)` entries (expanding multi-tag lines).
    internal static func lineTimedEntries(in text: String) -> [(time: Double, text: String)] {
        text.components(separatedBy: .newlines).flatMap { rawLine -> [(time: Double, text: String)] in
            let (times, rest) = leadingLineTimes(of: rawLine.trimmingCharacters(in: .whitespaces))
            let content = rest.trimmingCharacters(in: .whitespaces)
            guard !content.isEmpty else { return [] }
            return times.map { ($0, content) }
        }
    }
}

/// Parses `text(startMs,durationMs)` word tokens directly into `MelismaModel.LyricWord`.
/// Shared by QRC and Lyricify Syllable (LYS).
internal enum TrailingTimedWords {
    private static let timeTag = LyricsPattern(#"\((\d+),(\d+)\)"#)

    /// Trailing text after the last `(start,duration)` tag has no timing and is dropped.
    internal static func parse(_ content: String) -> [LyricWord] {
        var words: [LyricWord] = []
        var pendingText = ""
        for token in timeTag.tokens(in: content) {
            switch token {
            case .text(let text):
                pendingText = text
            case .match(let groups):
                if !pendingText.isEmpty,
                   let startMs = Int(groups[1]),
                   let durationMs = Int(groups[2]) {
                    let start = Double(startMs) / 1000.0
                    let end = (Double(startMs) + Double(durationMs)) / 1000.0
                    words.append(LyricWord(text: pendingText, range: LyricRange(start: start, end: end)))
                }
                pendingText = ""
            }
        }
        return words
    }
}

/// XML entity unescaping (named entities plus decimal/hex numeric character references).
internal enum XMLEntityDecoder {
    private static let entityPattern = LyricsPattern(#"&(?:#(\d+)|#[xX]([0-9A-Fa-f]+)|(amp|lt|gt|quot|apos));"#)

    internal static func unescape(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var output = ""
        output.reserveCapacity(text.count)
        for token in entityPattern.tokens(in: text) {
            switch token {
            case .text(let plain):
                output.append(plain)
            case .match(let groups):
                if !groups[1].isEmpty,
                   let codePoint = UInt32(groups[1]),
                   let scalar = Unicode.Scalar(codePoint) {
                    output.unicodeScalars.append(scalar)
                } else if !groups[2].isEmpty,
                          let codePoint = UInt32(groups[2], radix: 16),
                          let scalar = Unicode.Scalar(codePoint) {
                    output.unicodeScalars.append(scalar)
                } else {
                    switch groups[3] {
                    case "amp": output.append("&")
                    case "lt": output.append("<")
                    case "gt": output.append(">")
                    case "quot": output.append("\"")
                    case "apos": output.append("'")
                    default: output.append(groups[0])
                    }
                }
            }
        }
        return output
    }
}

internal extension LyricWord {
    /// True when the word consists exclusively of horizontal spaces or tabs (not newlines or visible text).
    var isHorizontalSpacing: Bool {
        !text.isEmpty && text.allSatisfy { $0 == " " || $0 == "\t" }
    }

    /// True when the word consists exclusively of whitespace characters.
    var isWhitespaceOnly: Bool {
        text.allSatisfy(\.isWhitespace)
    }

    static func spacing(at time: Double) -> LyricWord {
        LyricWord(text: " ", range: LyricRange(start: time, end: time))
    }
}

internal extension LyricLine {
    /// YRC, QRC, LYS, and LYL mark background vocals by wrapping the whole line in parentheses.
    ///
    /// Strips outer parentheses, sets `isBackground = true`, and returns whether the line matched.
    /// When `knownBackground == true` (LYS properties 6–8), strips whichever opening/closing
    /// parenthesis is present (tolerating exporters that omit the closing parenthesis).
    @discardableResult
    mutating func extractBackgroundParentheses(knownBackground: Bool = false) -> Bool {
        let opening: Set<Character> = ["(", "（"]
        let closing: Set<Character> = [")", "）"]
        guard let firstIndex = words.firstIndex(where: { !$0.isWhitespaceOnly }),
              let lastIndex = words.lastIndex(where: { !$0.isWhitespaceOnly }) else {
            return false
        }

        let firstText = words[firstIndex].text
        let lastText = words[lastIndex].text
        var open = firstText.firstIndex { !$0.isWhitespace }
        if let idx = open, !opening.contains(firstText[idx]) { open = nil }
        var close = lastText.lastIndex { !$0.isWhitespace }
        if let idx = close, !closing.contains(lastText[idx]) { close = nil }

        guard knownBackground || (open != nil && close != nil) else {
            return false
        }

        func removing(_ removed: [String.Index?], from text: String) -> String {
            String(text.indices.filter { !removed.contains($0) }.map { text[$0] })
        }

        if firstIndex == lastIndex {
            words[firstIndex].text = removing([open, close], from: firstText)
        } else {
            words[firstIndex].text = removing([open], from: firstText)
            words[lastIndex].text = removing([close], from: lastText)
        }
        isBackground = true
        return true
    }
}

internal extension LyricGroup {
    /// True when the group has a lead line and a free background slot.
    var acceptsBackground: Bool {
        !main.isBackground && background == nil
    }

    /// Fills the background slot, widening the main bounds when the background extends outside them.
    mutating func attachBackground(_ line: LyricLine) {
        background = line
        main.range.start = min(main.range.start, line.range.start)
        if let lineEnd = line.range.end, let mainEnd = main.range.end, lineEnd > mainEnd {
            main.range.end = lineEnd
            if line.isEndEstimated { main.isEndEstimated = true }
        }
    }
}
