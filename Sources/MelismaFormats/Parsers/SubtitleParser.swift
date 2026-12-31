import Foundation
import MelismaModel

/// Reads timed text, not rendering instructions. Cue positions and styles have no lyric-model equivalent.
internal enum SubtitleParser {
    static let srtClock = #"[0-9]{2,}:[0-5][0-9]:[0-5][0-9],[0-9]{3}"#
    private static let vttClock = #"(?:[0-9]{2,}:)?[0-5][0-9]:[0-5][0-9]\.[0-9]{3}"#
    private static let srtLine = LyricsPattern(#"^("# + srtClock + #")[\t ]+-->[\t ]+("# + srtClock + #")(?:[\t ].*)?$"#)
    private static let vttLine = LyricsPattern(#"^("# + vttClock + #")[\t ]+-->[\t ]+("# + vttClock + #")(?:[\t ].*)?$"#)
    private static let tag = LyricsPattern(#"<([^<>\n]+)>"#)
    private static let internalClock = LyricsPattern(#"^"# + vttClock + #"$"#)

    static func parse(_ text: String, format: LyricsInputFormat) throws -> LyricsDocument {
        let vtt = format == .webVTT
        let timing = vtt ? vttLine : srtLine
        var first = true, header = false, block: [String] = [], blockBytes = 0
        var groups: [LyricGroup] = [], dropped = false, budget = ImportText.Budget()
        func flush() throws {
            defer { block.removeAll(keepingCapacity: true); blockBytes = 0 }
            guard let head = block.first else { return }
            if vtt && (head == "STYLE" || head == "REGION" || head == "NOTE" || head.hasPrefix("NOTE ") || head.hasPrefix("NOTE\t")) { return }
            // Identifier (numeric sequence for SRT) is optional; it is never included in the caption text.
            let i = head.contains("-->") ? 0 : 1
            guard i < block.count, (vtt || i == 0 || head.utf8.allSatisfy({ (48...57).contains($0) })),
                  let match = timing.firstMatch(in: block[i]),
                  let start = LyricsTimestamp.seconds(from: match[1]), let end = LyricsTimestamp.seconds(from: match[2]),
                  end > start, block.count > i + 1 else { dropped = true; return }
            let text = block.dropFirst(i + 1).joined(separator: "\n")
            var words: [LyricWord] = [], segment = "", current = start, hasInnerTime = false, skipRT = false
            func flushSegment(_ next: Double) {
                guard !segment.isEmpty else { return }
                words.append(.init(text: segment, range: .init(start: current, end: next)))
                segment = ""
            }
            for token in tag.tokens(in: text) {
                switch token {
                case .text(let run):
                    guard !skipRT else { continue }
                    // Decode once after tokenization: an escaped markup-like string remains visible.
                    let named = run.replacingOccurrences(of: "&nbsp;", with: "\u{00A0}")
                        .replacingOccurrences(of: "&lrm;", with: "\u{200E}").replacingOccurrences(of: "&rlm;", with: "\u{200F}")
                    segment += XMLEntityDecoder.unescape(named)
                case .match(let fields):
                    let value = fields[1]
                    if vtt, value == "rt" { skipRT = true; continue }
                    if vtt, value == "/rt" { skipRT = false; continue }
                    guard !skipRT else { continue }
                    if vtt && internalClock.matches(value) {
                        guard let next = LyricsTimestamp.seconds(from: value), next > current, next < end else { continue }
                        flushSegment(next)
                        current = next
                        hasInnerTime = true
                    } else if !vtt {
                        let element = value.lowercased().drop(while: { $0 == "/" }).prefix(while: { !$0.isWhitespace })
                        if !["i", "b", "u", "font", "s"].contains(String(element)) { segment += fields[0] }
                    }
                }
            }
            flushSegment(end)
            try budget.use(words.count + 1, format)
            guard words.contains(where: { !$0.isWhitespaceOnly }) else { dropped = true; return }
            groups.append(.init(main: .init(range: .init(start: start, end: end), words: words, isWordTimed: hasInnerTime)))
        }
        try ImportText.eachLine(text) { raw in
            try ImportText.checkLine(raw, format)
            let value = String(raw)
            if first {
                first = false
                if vtt {
                    guard value == "WEBVTT" || value.hasPrefix("WEBVTT ") || value.hasPrefix("WEBVTT\t") else {
                        throw LyricsImportError.malformedInput(format)
                    }
                    header = true
                    return
                }
            }
            if value.trimmingCharacters(in: .whitespaces).isEmpty { header = false; try flush(); return }
            guard !header else { return }
            blockBytes += value.utf8.count + 1
            guard blockBytes <= 256 * 1024 else { throw LyricsImportError.structureLimitExceeded(format) }
            block.append(value)
        }
        try flush()
        if groups.isEmpty, dropped { throw LyricsImportError.malformedInput(format) }
        let diagnostics: [LyricsDiagnostic] = dropped ? [.init(severity: .warning, code: "subtitle.skippedCue", message: "Skipped a cue with invalid timing or no displayable text.")] : []
        return .init(groups: groups, diagnostics: diagnostics)
    }
}
