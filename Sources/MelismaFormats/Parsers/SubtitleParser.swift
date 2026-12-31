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
            // An identifier may itself be STYLE, REGION or NOTE. A valid timing line in the
            // first two rows takes precedence over those strings as non-cue block headers.
            let i = head.contains("-->") ? 0 : 1
            let cue = i < block.count ? timing.firstMatch(in: block[i]) : nil
            if vtt, cue == nil {
                let header = head.prefix { $0 != " " && $0 != "\t" }
                if (header == "STYLE" || header == "REGION") && head.dropFirst(header.count).allSatisfy({ $0 == " " || $0 == "\t" }) { return }
                if header == "NOTE" { return }
            }
            guard (vtt || i == 0 || head.utf8.allSatisfy({ (48...57).contains($0) })), let match = cue,
                  let start = LyricsTimestamp.seconds(from: match[1]), let end = LyricsTimestamp.seconds(from: match[2]),
                  end > start, block.count > i + 1 else { dropped = true; return }
            let text = block.dropFirst(i + 1).joined(separator: "\n")
            var words: [LyricWord] = [], segment = "", current = start, hasInnerTime = false
            var markup = WebVTTCueMarkup()
            func flushSegment(_ next: Double) {
                guard !segment.isEmpty else { return }
                words.append(.init(text: segment, range: .init(start: current, end: next)))
                segment = ""
            }
            for token in tag.tokens(in: text) {
                switch token {
                case .text(let run):
                    guard !markup.isReading else { continue }
                    if vtt {
                        segment += WebVTTCharacterReferences.decode(run)
                        continue
                    }
                    // Decode once after tokenization: an escaped markup-like string remains visible.
                    let named = run.replacingOccurrences(of: "&nbsp;", with: "\u{00A0}")
                        .replacingOccurrences(of: "&lrm;", with: "\u{200E}").replacingOccurrences(of: "&rlm;", with: "\u{200F}")
                    segment += XMLEntityDecoder.unescape(named)
                case .match(let fields):
                    let value = fields[1]
                    if vtt && !internalClock.matches(value) {
                        markup.consume(value)
                        continue
                    }
                    guard !markup.isReading else { continue }
                    if vtt {
                        guard let next = LyricsTimestamp.seconds(from: value), next > current, next < end else { continue }
                        flushSegment(next)
                        current = next
                        hasInnerTime = true
                    } else {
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
            // WebVTT blocks are separated by an empty line, not by a line of spaces.
            if vtt ? value.isEmpty : value.trimmingCharacters(in: .whitespaces).isEmpty {
                header = false
                try flush()
                return
            }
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

/// Tracks the subset of WebVTT cue nodes relevant to plain text. Keep ruby base text but omit
/// readings. A final </rt> may be omitted before </ruby> (WebVTT §4.2.2 / §6.4).
private struct WebVTTCueMarkup {
    private enum Element: String { case c, i, b, u, ruby, rt, v, lang }
    private var stack: [Element] = []
    private var readingDepth = 0
    var isReading: Bool { readingDepth != 0 }

    mutating func consume(_ token: String) {
        let closing = token.first == "/"
        let body = closing ? token.dropFirst() : token[...]
        let name = closing ? body : body.prefix { $0 != "." && !$0.isWhitespace }
        guard let element = Element(rawValue: String(name)) else { return }
        if closing {
            if element == .ruby && stack.last == .rt {
                pop() // Implicit last ruby annotation close.
            }
            if stack.last == element { pop() }
        } else {
            if element == .rt {
                guard stack.last == .ruby else { return }
                readingDepth += 1
            }
            stack.append(element)
        }
    }

    private mutating func pop() {
        if stack.popLast() == .rt { readingDepth -= 1 }
    }
}
