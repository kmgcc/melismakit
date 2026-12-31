import Foundation
import MelismaTTML

/// Supported lyric file and payload formats.
public enum LyricsFormat: String, CaseIterable, Hashable, Codable, Sendable {
    /// Timed Text Markup Language (absolute and W3C relative profiles).
    case ttml
    /// Standard line-timed LRC and bracket inline word-timed LRC (`[t1]word[t2]word[t3]`).
    case lrc
    /// Enhanced word-timed LRC with angle-bracket word tags (`<mm:ss.xxx>`).
    case lrcA2
    /// NetEase word-timed YRC (`[start,dur](wStart,wDur,0)text`).
    case yrc
    /// QQ Music word-timed QRC (`[start,dur]text(wStart,wDur)`, including `<QrcInfos>` XML containers).
    case qrc
    /// KuGou word-timed text. Protected binary containers are detected but not decoded.
    case krc
    /// Salt Player Lyrics profile. Request explicitly when its LRC syntax is ambiguous.
    case spl
    /// SubRip text cues.
    case srt
    /// WebVTT cues, including in-cue timestamps. Display styling is not rendered.
    case webVTT = "webvtt"
    /// Lyricify Syllable (`[prop]text(wStart,wDur)`).
    case lys
    /// Lyricify Lines (`[start,end]text`).
    case lyl
    /// Lyricify Quick Export multi-section container.
    case lqe

    /// Common filename extensions associated with this format (advisory only; detection never depends on extensions).
    public var fileExtensions: [String] {
        switch self {
        case .ttml: return ["ttml", "xml"]
        case .lrc: return ["lrc"]
        case .lrcA2: return ["lrc"]
        case .yrc: return ["yrc"]
        case .qrc: return ["qrc"]
        case .krc: return ["krc"]
        case .spl: return ["spl", "lrc"]
        case .srt: return ["srt"]
        case .webVTT: return ["vtt"]
        case .lys: return ["lys"]
        case .lyl: return ["lyl"]
        case .lqe: return ["lqe"]
        }
    }

    /// Whether the format syntax natively defines per-word timestamps.
    public var supportsWordTiming: Bool {
        switch self {
        case .ttml, .lrcA2, .yrc, .qrc, .krc, .spl, .webVTT, .lys, .lqe:
            return true
        case .lrc, .lyl, .srt:
            return false
        }
    }
}

/// Errors raised while decoding, parsing, or exporting lyric payloads.
public enum LyricsFormatError: Error, LocalizedError, Equatable, Hashable, Sendable {
    case emptyInput
    case inputTooLarge(byteCount: Int, limit: Int)
    case unreadableEncoding
    case missingTimeline
    case unrecognizedFormat
    case emptyLyrics
    /// A protected binary envelope was supplied instead of the format's text representation.
    case unsupportedBinaryContainer(LyricsFormat)
    /// An explicitly identified format contains an invalid structural or timing field.
    case malformedInput(LyricsFormat)
    /// A line, cue or expansion exceeded the format parser's resource budget.
    case structureLimitExceeded(LyricsFormat)
    case ttmlDecoding(TTMLDecodingError)
    case unsupportedExportFormat(LyricsFormat)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Lyrics input is empty."
        case .inputTooLarge(let byteCount, let limit):
            return "Lyrics input exceeds maximum size (\(byteCount) bytes > \(limit) bytes)."
        case .unreadableEncoding:
            return "Unable to decode lyrics data using any supported text encoding."
        case .missingTimeline:
            return "Lyrics text does not contain any recognizable timestamps."
        case .unrecognizedFormat:
            return "Lyrics text contains timestamps in an unrecognized format."
        case .unsupportedBinaryContainer(let format):
            return "Protected binary \(format.rawValue.uppercased()) is unsupported. Import an authorized plain-text export."
        case .malformedInput(let format):
            return "Malformed \(format.rawValue.uppercased()) lyric data."
        case .structureLimitExceeded(let format):
            return "\(format.rawValue.uppercased()) data exceeds the supported structural limits."
        case .emptyLyrics:
            return "Lyrics input did not contain any usable lyric lines."
        case .ttmlDecoding(let error):
            return error.errorDescription ?? "Failed to decode TTML document."
        case .unsupportedExportFormat(let format):
            return "Exporting to format '\(format.rawValue)' is not supported."
        }
    }
}
