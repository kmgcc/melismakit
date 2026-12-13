// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// packages/lyric (formats/yrc.ts), licensed AGPL-3.0-only, and adapted for native Apple platforms.
// See NOTICE.

import Foundation
import MelismaModel

/// Parses NetEase Cloud Music word-timed YRC lyrics directly into `MelismaModel.LyricsDocument`.
///
/// Example:
/// ```text
/// [190871,1984](190871,361,0)For (191232,172,0)the (191404,376,0)first
/// ```
internal enum YRCParser {
    private static let lineTag = LyricsPattern(#"^\[(\d+),(\d+)\]"#)
    private static let wordTag = LyricsPattern(#"\((\d+),(\d+),\d+\)"#)

    /// Lines that do not start with `[start,duration]` (such as prepended JSON credit lines) are skipped.
    internal static func parse(_ text: String) throws -> LyricsDocument {
        let groups = try text.components(separatedBy: .newlines).compactMap { rawLine -> LyricGroup? in
            try Task.checkCancellation()
            return parseLine(rawLine).map { LyricGroup(main: $0) }
        }
        return LyricsDocument(
            groups: groups,
            title: nil,
            mediaDuration: nil,
            declaredTimingMode: nil,
            metadata: [LyricsMetadataKey.sourceFormat: [LyricsFormat.yrc.rawValue]]
        )
    }

    private static func parseLine(_ rawLine: String) -> LyricLine? {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let tag = lineTag.firstMatch(in: trimmed),
              let startMs = Int(tag[1]),
              let durationMs = Int(tag[2]) else {
            return nil
        }

        var words: [LyricWord] = []
        var currentTiming: LyricRange?
        for token in wordTag.tokens(in: String(trimmed.dropFirst(tag[0].count))) {
            switch token {
            case .match(let groups):
                if let wordStartMs = Int(groups[1]), let wordDurationMs = Int(groups[2]) {
                    currentTiming = LyricRange(
                        start: Double(wordStartMs) / 1000.0,
                        end: (Double(wordStartMs) + Double(wordDurationMs)) / 1000.0
                    )
                } else {
                    currentTiming = nil
                }
            case .text(let chunk):
                guard let timing = currentTiming, !chunk.isEmpty else { continue }
                words.append(LyricWord(text: chunk, range: timing))
            }
        }
        guard !words.isEmpty else { return nil }

        let lineRange = LyricRange(
            start: Double(startMs) / 1000.0,
            end: (Double(startMs) + Double(durationMs)) / 1000.0
        )
        var line = LyricLine(
            range: lineRange,
            words: words,
            isWordTimed: true
        )
        line.extractBackgroundParentheses()
        return line
    }
}
