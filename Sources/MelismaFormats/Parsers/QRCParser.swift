// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// packages/lyric (formats/qrc.ts), licensed AGPL-3.0-only, and adapted for native Apple platforms.
// See NOTICE.

import Foundation
import MelismaModel

/// Parses QQ Music word-timed QRC lyrics (both plain text and `<QrcInfos>` XML containers)
/// directly into `MelismaModel.LyricsDocument`.
///
/// Example:
/// ```text
/// [190871,1984]For (190871,361)the (191232,172)first(191404,376)
/// ```
internal enum QRCParser {
    private static let lineTag = LyricsPattern(#"^\[(\d+),(\d+)\]"#)
    private static let xmlLyricContent = LyricsPattern(#"(?s)LyricContent="(.*?)"\s*/?>"#)

    internal static func parse(_ text: String) throws -> LyricsDocument {
        let content = unwrappedContent(of: text)
        var metadata: [String: [String]] = [:]
        var groups: [LyricGroup] = []

        for rawLine in content.components(separatedBy: .newlines) {
            try Task.checkCancellation()
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            if LyricsTimestamp.extractMetadata(from: trimmed, into: &metadata) {
                continue
            }

            if let line = parseLine(trimmed) {
                groups.append(LyricGroup(main: line))
            }
        }

        metadata[LyricsMetadataKey.sourceFormat] = [LyricsFormat.qrc.rawValue]
        return LyricsDocument(
            groups: groups,
            title: metadata[LyricsMetadataKey.title]?.first,
            mediaDuration: nil,
            declaredTimingMode: nil,
            metadata: metadata
        )
    }

    private static func parseLine(_ trimmedLine: String) -> LyricLine? {
        guard let tag = lineTag.firstMatch(in: trimmedLine),
              let startMs = Int(tag[1]),
              let durationMs = Int(tag[2]) else {
            return nil
        }

        let words = TrailingTimedWords.parse(String(trimmedLine.dropFirst(tag[0].count)))
        guard !words.isEmpty else { return nil }

        let range = LyricRange(
            start: Double(startMs) / 1000.0,
            end: (Double(startMs) + Double(durationMs)) / 1000.0
        )
        var line = LyricLine(
            range: range,
            words: words,
            isWordTimed: true
        )
        line.extractBackgroundParentheses()
        return line
    }

    private static func unwrappedContent(of text: String) -> String {
        guard let match = xmlLyricContent.firstMatch(in: text) else {
            return text
        }
        return LyricsTextDecoder.normalizeNewlinesAndBOM(XMLEntityDecoder.unescape(match[1]))
    }
}
