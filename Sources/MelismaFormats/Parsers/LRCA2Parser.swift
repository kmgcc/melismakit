// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// packages/lyric (formats/lrca2.ts), licensed AGPL-3.0-only, and adapted for native Apple platforms.
// See NOTICE.

import Foundation
import MelismaModel

/// Parses Enhanced LRC (A2) with angle-bracket word timing (`<mm:ss.xxx>`)
/// directly into `MelismaModel.LyricsDocument`.
///
/// Example:
/// ```text
/// [02:38.850]<02:38.850>Words <02:39.030>are <02:39.120>made<02:39.360>
/// ```
internal enum LRCA2Parser {
    private static let lineTag = LyricsPattern(#"^\[("# + LyricsTimestamp.lrcTimePattern + #")\]"#)
    private static let wordTag = LyricsPattern(#"<("# + LyricsTimestamp.lrcTimePattern + #")>"#)

    internal static func parse(_ text: String) throws -> LyricsDocument {
        var metadata: [String: [String]] = [:]
        var groups: [LyricGroup] = []

        for rawLine in text.components(separatedBy: .newlines) {
            try Task.checkCancellation()
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            if LyricsTimestamp.extractMetadata(from: trimmed, into: &metadata) {
                continue
            }

            guard let tag = lineTag.firstMatch(in: trimmed),
                  let lineStart = LyricsTimestamp.seconds(from: tag[1]) else {
                continue
            }

            let rest = String(trimmed.dropFirst(tag[0].count))
            let hasWordTag = wordTag.matches(rest)

            if !hasWordTag {
                let content = rest.trimmingCharacters(in: .whitespaces)
                if content.isEmpty {
                    // Empty timestamp line closes the immediately preceding open line.
                    if var lastGroup = groups.last,
                       lastGroup.main.range.isOpen,
                       lineStart >= lastGroup.main.range.start {
                        lastGroup.main.range.end = lineStart
                        if lastGroup.main.words.count == 1, lastGroup.main.words[0].range.isOpen {
                            lastGroup.main.words[0].range.end = lineStart
                        } else if let lastIdx = lastGroup.main.words.indices.last,
                                  lastGroup.main.words[lastIdx].range.isOpen,
                                  lineStart >= lastGroup.main.words[lastIdx].range.start {
                            lastGroup.main.words[lastIdx].range.end = lineStart
                        }
                        groups[groups.count - 1] = lastGroup
                    }
                    continue
                }
                let range = LyricRange(start: lineStart, end: nil)
                let line = LyricLine(
                    range: range,
                    words: [LyricWord(text: content, range: range)],
                    isWordTimed: false
                )
                groups.append(LyricGroup(main: line))
                continue
            }

            let words = parseWordTimedContent(rest, lineStart: lineStart)
            guard let lastVisibleWord = words.last(where: { !$0.isWhitespaceOnly }) else {
                continue
            }
            let line = LyricLine(
                range: LyricRange(start: lineStart, end: lastVisibleWord.range.end),
                words: words,
                isWordTimed: true
            )
            groups.append(LyricGroup(main: line))
        }

        metadata[LyricsMetadataKey.sourceFormat] = [LyricsFormat.lrcA2.rawValue]
        return LyricsDocument(
            groups: groups,
            title: metadata[LyricsMetadataKey.title]?.first,
            mediaDuration: nil,
            declaredTimingMode: nil,
            metadata: metadata
        )
    }

    private static func parseWordTimedContent(_ content: String, lineStart: Double) -> [LyricWord] {
        let tokens = wordTag.tokens(in: content)

        func time(at index: Int) -> Double? {
            guard tokens.indices.contains(index),
                  case .match(let groups) = tokens[index] else {
                return nil
            }
            return LyricsTimestamp.seconds(from: groups[1])
        }

        var words: [LyricWord] = []
        func appendSpacing(at seconds: Double) {
            guard let last = words.last, !last.isWhitespaceOnly else { return }
            words.append(.spacing(at: seconds))
        }

        for (index, token) in tokens.enumerated() {
            guard case .text(let raw) = token else { continue }
            let start = time(at: index - 1) ?? lineStart
            let end = time(at: index + 1)

            if raw.first?.isWhitespace == true {
                appendSpacing(at: start)
            }
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                words.append(LyricWord(text: trimmed, range: LyricRange(start: start, end: end)))
            }
            if raw.last?.isWhitespace == true {
                appendSpacing(at: end ?? start)
            }
        }

        // Remove any trailing spacing token after the last visible word.
        while words.last?.isWhitespaceOnly == true {
            words.removeLast()
        }
        return words
    }
}
