// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// packages/lyric (formats/lys.ts, formats/lyl.ts, formats/lqe.ts), licensed AGPL-3.0-only,
// and adapted for native Apple platforms. See NOTICE.

import Foundation
import MelismaModel

/// Parses Lyricify Syllable (`[prop]text(startMs,durMs)`) directly into `MelismaModel.LyricsDocument`.
///
/// Property digits:
/// - `0...2`: infer background vocals from outer parentheses
/// - `3...5`: lead vocal line
/// - `6...8`: background vocal line (strips present opening/closing parentheses)
/// - `prop % 3 == 2`: duet vocal (`isDuet = true`, `agent = "v2"`)
internal enum LYSParser {
    private static let propertyTag = LyricsPattern(#"^\[(\d+)\]"#)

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

            if let line = parseLine(trimmed) {
                groups.append(LyricGroup(main: line))
            }
        }

        metadata[LyricsMetadataKey.sourceFormat] = [LyricsFormat.lys.rawValue]
        return LyricsDocument(
            groups: groups,
            title: metadata[LyricsMetadataKey.title]?.first,
            mediaDuration: nil,
            declaredTimingMode: nil,
            metadata: metadata
        )
    }

    private static func parseLine(_ trimmedLine: String) -> LyricLine? {
        guard let tag = propertyTag.firstMatch(in: trimmedLine),
              let rawProperty = Int(tag[1]) else {
            return nil
        }

        let words = TrailingTimedWords.parse(String(trimmedLine.dropFirst(tag[0].count)))
        guard let first = words.first, let last = words.last else { return nil }

        let property = (0...8).contains(rawProperty) ? rawProperty : 0
        let isDuet = (property % 3) == 2
        var line = LyricLine(
            range: LyricRange(start: first.range.start, end: last.range.end),
            words: words,
            isWordTimed: true,
            isBackground: false,
            isDuet: isDuet,
            agent: isDuet ? "v2" : "v1"
        )

        switch property {
        case 0...2:
            line.extractBackgroundParentheses(knownBackground: false)
        case 6...8:
            line.extractBackgroundParentheses(knownBackground: true)
        default:
            break
        }
        return line
    }
}

/// Parses Lyricify Lines (`[startMs,endMs]text`) directly into `MelismaModel.LyricsDocument`.
internal enum LYLParser {
    private static let timedLine = LyricsPattern(#"^\[(\d+),(\d+)\](.*)$"#)

    internal static func parse(_ text: String) throws -> LyricsDocument {
        var metadata: [String: [String]] = [:]
        var groups: [LyricGroup] = []

        for rawLine in text.components(separatedBy: .newlines) {
            try Task.checkCancellation()
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("[type:") { continue }

            if LyricsTimestamp.extractMetadata(from: trimmed, into: &metadata) {
                continue
            }

            if let line = parseLine(trimmed) {
                groups.append(LyricGroup(main: line))
            }
        }

        metadata[LyricsMetadataKey.sourceFormat] = [LyricsFormat.lyl.rawValue]
        return LyricsDocument(
            groups: groups,
            title: metadata[LyricsMetadataKey.title]?.first,
            mediaDuration: nil,
            declaredTimingMode: nil,
            metadata: metadata
        )
    }

    private static func parseLine(_ trimmedLine: String) -> LyricLine? {
        guard let match = timedLine.firstMatch(in: trimmedLine),
              let startMs = Int(match[1]),
              let endMs = Int(match[2]) else {
            return nil
        }

        let range = LyricRange(
            start: Double(startMs) / 1000.0,
            end: Double(endMs) / 1000.0
        )
        var line = LyricLine(
            range: range,
            words: [LyricWord(text: match[3], range: range)],
            isWordTimed: false
        )
        line.extractBackgroundParentheses()
        line.words[0].text = line.words[0].text.trimmingCharacters(in: .whitespaces)
        guard !line.words[0].text.isEmpty else { return nil }
        return line
    }
}

/// Parses Lyricify Quick Export (LQE) multi-section containers directly into `MelismaModel.LyricsDocument`.
///
/// Supports `[lyrics: ...]`, `[translation: ...]`, and `[pronunciation: ...]` sections with
/// `format@...` and `language@...` header directives.
internal enum LQEParser {
    private static let sectionHeader = LyricsPattern(#"^\[([A-Za-z]+):(.+)\]$"#)
    private static let formatDirective = LyricsPattern(#"(?i)\bformat@([^,\]]+)"#)
    private static let languageDirective = LyricsPattern(#"(?i)\blanguage@([^,\]]+)"#)

    private struct Section {
        var name: String
        var formatHint: String?
        var language: String
        var lines: [String]
    }

    internal static func parse(_ text: String) throws -> LyricsDocument {
        let sections = try parseSections(in: text)
        guard let lyricsSection = sections.first(where: { $0.name == "lyrics" }) else {
            return LyricsDocument(
                groups: [],
                metadata: [LyricsMetadataKey.sourceFormat: [LyricsFormat.lqe.rawValue]]
            )
        }

        let lyricsBody = lyricsSection.lines.joined(separator: "\n")
        var document: LyricsDocument
        if let hint = lyricsSection.formatHint?.lowercased(), hint == "lrc" {
            document = try LRCParser.parse(lyricsBody)
        } else {
            document = try LYSParser.parse(lyricsBody)
        }

        if !lyricsSection.language.isEmpty {
            for idx in document.groups.indices {
                document.groups[idx].main.language = lyricsSection.language
            }
        }

        for section in sections where section.name == "translation" || section.name == "pronunciation" {
            let entries = LyricsTimestamp.lineTimedEntries(in: section.lines.joined(separator: "\n"))
            try attachSectionEntries(
                entries,
                language: section.language,
                isRomanization: section.name == "pronunciation",
                into: &document.groups
            )
        }

        document.metadata[LyricsMetadataKey.sourceFormat] = [LyricsFormat.lqe.rawValue]
        return document
    }

    private static func parseSections(in text: String) throws -> [Section] {
        var sections: [Section] = []
        var currentIndex: Int?

        for rawLine in text.components(separatedBy: .newlines) {
            try Task.checkCancellation()
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line == "[Lyricify Quick Export]" { continue }

            if let header = sectionHeader.firstMatch(in: line) {
                let name = header[1].lowercased()
                if name == "lyrics" || name == "translation" || name == "pronunciation" {
                    let params = header[2]
                    let formatHint = formatDirective.firstMatch(in: params)?[1]
                        .trimmingCharacters(in: .whitespaces)
                    let language = languageDirective.firstMatch(in: params)?[1]
                        .trimmingCharacters(in: .whitespaces) ?? ""
                    sections.append(Section(name: name, formatHint: formatHint, language: language, lines: []))
                    currentIndex = sections.count - 1
                    continue
                }
            }

            if let idx = currentIndex {
                sections[idx].lines.append(line)
            }
        }
        return sections
    }

    /// Attaches side-section entries to main groups: exact millisecond match first,
    /// falling back to a 20 ms tolerance window (1-to-1 in source order).
    private static func attachSectionEntries(
        _ entries: [(time: Double, text: String)],
        language: String,
        isRomanization: Bool,
        into groups: inout [LyricGroup]
    ) throws {
        guard !entries.isEmpty, !groups.isEmpty else { return }

        // Reverse insertion keeps popLast() in source order for duplicate timestamps.
        var byTime: [Double: [Int]] = [:]
        for i in groups.indices.reversed() {
            let ms = (groups[i].main.range.start * 1000).rounded()
            if ms.isFinite { byTime[ms, default: []].append(i) }
        }
        var usedGroupIndices = Set<Int>()

        // Pass 1: exact millisecond match.
        var unmatchedAfterExact: [Int] = []
        for entryIndex in entries.indices {
            try Task.checkCancellation()
            let entry = entries[entryIndex]
            let entryMs = (entry.time * 1000).rounded()
            if let groupIndex = byTime[entryMs]?.popLast() {
                usedGroupIndices.insert(groupIndex)
                appendLayer(text: entry.text, language: language, isRomanization: isRomanization, to: &groups[groupIndex].main)
            } else {
                unmatchedAfterExact.append(entryIndex)
            }
        }

        // Pass 2: 20 ms tolerance fallback.
        for entryIndex in unmatchedAfterExact {
            try Task.checkCancellation()
            let entry = entries[entryIndex]
            var bestCandidate: (index: Int, distance: Double)?
            for groupIndex in groups.indices where !usedGroupIndices.contains(groupIndex) {
                let distance = abs(groups[groupIndex].main.range.start - entry.time)
                guard distance <= 0.020 else { continue }
                if let current = bestCandidate {
                    if distance < current.distance {
                        bestCandidate = (groupIndex, distance)
                    }
                } else {
                    bestCandidate = (groupIndex, distance)
                }
            }
            if let match = bestCandidate {
                usedGroupIndices.insert(match.index)
                appendLayer(text: entry.text, language: language, isRomanization: isRomanization, to: &groups[match.index].main)
            }
        }
    }

    private static func appendLayer(
        text: String,
        language: String,
        isRomanization: Bool,
        to line: inout LyricLine
    ) {
        let layer = LyricTextLayer(language: language, text: text)
        if isRomanization {
            line.romanizations.append(layer)
        } else {
            line.translations.append(layer)
        }
    }
}
