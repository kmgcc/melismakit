import Foundation

/// A supported input for ``LyricsImporter``. Unlike the original ``LyricsFormat`` enum,
/// this value can gain formats without invalidating a client's exhaustive switch.
public struct LyricsInputFormat: Hashable, Sendable, CaseIterable {
    enum Kind: Hashable, Sendable {
        case legacy(LyricsFormat), krc, spl, srt, webVTT
    }

    let kind: Kind
    private init(kind: Kind) { self.kind = kind }

    /// Selects any format supported by the original 1.x parser, e.g. `.init(.ttml)`.
    public init(_ format: LyricsFormat) { self.kind = .legacy(format) }

    /// Plain-text KuGou word timing. Protected binary containers are not supported.
    public static let krc = Self(kind: .krc)
    /// Salt Player Lyrics. Its syntax overlaps LRC, so request this format explicitly.
    public static let spl = Self(kind: .spl)
    /// SubRip subtitle cues.
    public static let srt = Self(kind: .srt)
    /// WebVTT cues, including inline timestamps but not display styling.
    public static let webVTT = Self(kind: .webVTT)

    /// Every format accepted by the importer, including profiles that require a hint.
    /// Use this list for an input picker, not the detector's content-matching priority.
    public static let allCases: [Self] = LyricsFormat.allCases.map(Self.init) + [.krc, .spl, .srt, .webVTT]

    /// Conventional spelling for an input badge or menu; use ``identifier`` for metadata.
    public var displayName: String {
        switch kind {
        case .legacy(.lrcA2): return "LRC-A2"
        case .webVTT: return "WebVTT"
        default: return identifier.uppercased()
        }
    }

    /// The corresponding 1.x format, or `nil` for an additional import profile.
    public var legacyFormat: LyricsFormat? {
        guard case .legacy(let format) = kind else { return nil }
        return format
    }

    /// The format identifier used in the document's source-format metadata.
    public var identifier: String {
        switch kind {
        case .legacy(let format): return format.rawValue
        case .krc: return "krc"
        case .spl: return "spl"
        case .srt: return "srt"
        case .webVTT: return "webvtt"
        }
    }

    /// Common filename extensions. Content detection does not use these hints.
    public var fileExtensions: [String] {
        switch kind {
        case .legacy(.lrcA2): return ["lrc", "alrc"]
        case .legacy(let format): return format.fileExtensions
        case .krc: return ["krc"]
        case .spl: return ["spl", "lrc"]
        case .srt: return ["srt"]
        case .webVTT: return ["vtt"]
        }
    }

    /// Whether this format natively supports word-level timestamp fields.
    public var supportsWordTiming: Bool {
        switch kind {
        case .legacy(let format): return format.supportsWordTiming
        case .krc, .spl, .webVTT: return true
        case .srt: return false
        }
    }
}

/// Detailed errors produced by the additional import profiles. Generic input and TTML
/// failures still use ``LyricsFormatError``; cancellation propagates as `CancellationError`.
public enum LyricsImportError: Error, LocalizedError, Equatable, Hashable, Sendable {
    /// The supplied bytes are a protected binary container, not a supported text export.
    case unsupportedBinaryContainer(LyricsInputFormat)
    /// A recognized input contains an invalid structure or timing field.
    case malformedInput(LyricsInputFormat)
    /// The parser's line, cue or expansion budget was exceeded.
    case structureLimitExceeded(LyricsInputFormat)

    public var errorDescription: String? {
        switch self {
        case .unsupportedBinaryContainer(let format):
            return "Protected binary \(format.identifier.uppercased()) is unsupported. Import an authorized plain-text export."
        case .malformedInput(let format):
            return "Malformed \(format.identifier.uppercased()) lyric data."
        case .structureLimitExceeded(let format):
            return "\(format.identifier.uppercased()) data exceeds the supported structural limits."
        }
    }
}
