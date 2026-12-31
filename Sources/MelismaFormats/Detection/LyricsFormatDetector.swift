import Foundation

/// Content-based lyric format detection.
///
/// File extensions are unreliable (plain LRC and enhanced LRC-A2 share `.lrc`,
/// and embedded audio tags have no extension), so detection inspects only text content.
public enum LyricsFormatDetector {
    /// Deterministic detection priority resolving overlapping format signatures.
    public static let detectionOrder: [LyricsFormat] = [
        .ttml, .lqe, .yrc, .qrc, .lys, .lyl, .lrcA2, .lrc,
    ]

    /// Detects the lyric format from text content, or returns `nil` if unrecognized.
    public static func detect(in text: String) -> LyricsFormat? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return detectionOrder.first { matches($0, in: text) }
    }

    /// Content detection order used by ``LyricsImporter``. Ambiguous SPL must be requested explicitly.
    public static let inputDetectionOrder: [LyricsInputFormat] = [
        .webVTT, .srt, .init(.ttml), .init(.lqe), .krc, .init(.yrc), .init(.qrc),
        .init(.lys), .init(.lyl), .init(.lrcA2), .init(.lrc),
    ]

    /// Identifies a text input across all supported import formats, without relying on a filename.
    public static func detectInputFormat(in text: String) -> LyricsInputFormat? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return inputDetectionOrder.first { format in
            switch format.kind {
            case .legacy(let legacy): return matches(legacy, in: text)
            case .webVTT: return webVTTHeader.matches(text)
            case .srt: return srtEnvelope.matches(text)
            case .krc: return krcSignature.matches(text)
            case .spl: return false
            }
        } ?? (srtSignature.matches(text) ? .srt : nil)
    }

    static func containsInputTimeTags(_ text: String) -> Bool {
        containsTimeTags(text) || srtSignature.matches(text) || vttCueTiming.matches(text)
    }

    /// Returns whether the text contains any known timestamp syntax.
    ///
    /// Distinguishes plain unsynced lyrics (`.missingTimeline`) from timed payloads
    /// in an unsupported syntax (`.unrecognizedFormat`).
    public static func containsTimeTags(_ text: String) -> Bool {
        anyTimeTag.matches(text)
    }

    /// Single-pass UTF-8 tag scanner recognizing `<tt>` and `<prefix:tt>` (case-insensitive).
    internal static func looksLikeTTML(_ text: String) -> Bool {
        let utf8 = text.utf8
        var index = utf8.startIndex
        let end = utf8.endIndex

        func folded(_ byte: UInt8) -> UInt8 {
            (byte >= 65 && byte <= 90) ? (byte + 32) : byte
        }

        func isNameByte(_ byte: UInt8) -> Bool {
            byte != UInt8(ascii: ">")
                && byte != UInt8(ascii: "/")
                && byte != UInt8(ascii: " ")
                && byte != UInt8(ascii: "\t")
                && byte != UInt8(ascii: "\n")
                && byte != UInt8(ascii: "\r")
        }

        while index < end {
            guard utf8[index] == UInt8(ascii: "<") else {
                index = utf8.index(after: index)
                continue
            }
            var cursor = utf8.index(after: index)
            guard cursor < end else { break }

            // Skip closing tags, XML declarations (<?...?>), and comments/DOCTYPE (<!...>).
            let first = utf8[cursor]
            if first == UInt8(ascii: "/") || first == UInt8(ascii: "?") || first == UInt8(ascii: "!") {
                index = utf8.index(after: cursor)
                continue
            }

            let nameStart = cursor
            while cursor < end, isNameByte(utf8[cursor]) {
                cursor = utf8.index(after: cursor)
            }
            guard cursor > nameStart else {
                index = utf8.index(after: index)
                continue
            }

            // Extract local name after optional namespace prefix (`prefix:tt`).
            var localStart = nameStart
            var probe = nameStart
            while probe < cursor {
                if utf8[probe] == UInt8(ascii: ":") {
                    localStart = utf8.index(after: probe)
                }
                probe = utf8.index(after: probe)
            }

            if utf8.distance(from: localStart, to: cursor) == 2 {
                let second = utf8.index(after: localStart)
                if folded(utf8[localStart]) == UInt8(ascii: "t")
                    && folded(utf8[second]) == UInt8(ascii: "t") {
                    return true
                }
            }

            index = cursor
        }
        return false
    }

    private static func matches(_ format: LyricsFormat, in text: String) -> Bool {
        switch format {
        case .ttml:
            return looksLikeTTML(text)
        case .lqe:
            return lqeSignature.matches(text)
        case .yrc:
            return yrcSignature.matches(text)
        case .qrc:
            return text.contains("LyricContent=") || qrcSignature.matches(text)
        case .lys:
            return lysSignature.matches(text)
        case .lyl:
            return lylSignature.matches(text)
        case .lrcA2:
            return lrcA2Signature.matches(text)
        case .lrc:
            return lrcSignature.matches(text)
        }
    }

    private static let lrcTag = #"\["# + LyricsTimestamp.lrcTimePattern + #"\]"#
    private static let lrcSignature = LyricsPattern(#"(?m)^\s*"# + lrcTag)
    private static let lrcA2Signature = LyricsPattern(
        #"(?m)^\s*"# + lrcTag + #".*<"# + LyricsTimestamp.lrcTimePattern + #">"#
    )
    private static let webVTTHeader = LyricsPattern(#"^(?:\uFEFF)?WEBVTT(?:[\t ]|[\r\n]|$)"#)
    private static let vttCueTiming = LyricsPattern(#"(?m)^(?:[0-9]{2,}:)?[0-5][0-9]:[0-5][0-9]\.[0-9]{3}[\t ]+-->"#)
    // Strong outer cue syntax outranks arbitrary lyric-like labels inside the caption. A cue
    // timestamp merely inside TTML or another container is not an SRT document signature.
    private static let lineEnd = #"(?:\r\n|[\r\n])"#
    private static let srtEnvelope = LyricsPattern(
        #"\A(?:\uFEFF)?(?:[\t ]*[\r\n])*(?:[0-9]+"# + lineEnd + #")?"#
        + SubtitleParser.srtClock + #"[\t ]+-->[\t ]+"# + SubtitleParser.srtClock + #"(?=[\t \r\n]|\z)"#
    )
    private static let srtSignature = LyricsPattern(#"(?m)^"# + SubtitleParser.srtClock + #"[\t ]+-->[\t ]+"# + SubtitleParser.srtClock + #"(?:[\t ]|$)"#)
    private static let krcSignature = LyricsPattern(#"(?m)^[\t ]*\[[0-9]{1,10},[0-9]{1,10}\][\t ]*<[0-9]{1,10},[0-9]{1,10},[0-9]{1,10}>"#)
    private static let yrcSignature = LyricsPattern(#"(?m)^\s*\[\d+,\d+\]\s*\(\d+,\d+,\d+\)"#)
    private static let qrcSignature = LyricsPattern(#"(?m)^\s*\[\d+,\d+\].*\(\d+,\d+\)"#)
    private static let lysSignature = LyricsPattern(#"(?m)^\s*\[\d\].*\(\d+,\d+\)"#)
    private static let lylSignature = LyricsPattern(#"(?m)^\s*\[(?:type:LyricifyLines|\d+,\d+)\]"#)
    private static let lqeSignature = LyricsPattern(#"(?m)^\s*\[(?:Lyricify Quick Export|lyrics:\s*format@)"#)
    private static let anyTimeTag = LyricsPattern(
        lrcTag + #"|<"# + LyricsTimestamp.lrcTimePattern + #">|\[\d+,\d+\]|\(\d+,\d+(?:,\d+)?\)"#
    )
}
