import Foundation
import MelismaModel
import MelismaTTML

/// Parsed lyrics and the exact input profile. Pass this to a pipeline or converter to reuse the parsed document.
public struct LyricsImportResult: Equatable, Hashable, Sendable {
    public var document: LyricsDocument
    public var format: LyricsInputFormat

    public init(document: LyricsDocument, format: LyricsInputFormat) {
        self.document = document
        self.format = format
    }
}

/// Imports the original 1.x formats plus plain-text KRC, SPL, SRT and WebVTT on supported
/// platforms. This stateless, synchronous parser can run off the main actor and honors task
/// cancellation between parsing steps. It does not fetch remote lyrics or unpack protected files.
public struct LyricsImporter: Sendable {
    /// An explicit hint, or `nil` to detect the format from its contents.
    public let format: LyricsInputFormat?
    /// Timing semantics for TTML; ignored by other formats.
    public let ttmlProfile: TTMLTimingProfile
    /// Maximum accepted size in bytes, measured before text decoding.
    public let maxInputBytes: Int

    /// Creates an importer with automatic detection, absolute TTML timing and a 10 MiB limit by default.
    public init(
        format: LyricsInputFormat? = nil,
        ttmlProfile: TTMLTimingProfile = .absolute,
        maxInputBytes: Int = 10 * 1024 * 1024
    ) {
        self.format = format
        self.ttmlProfile = ttmlProfile
        self.maxInputBytes = max(1, maxInputBytes)
    }

    /// Imports bytes using encoding detection; binary KRC fails explicitly before text decoding.
    public func parse(_ data: Data) throws -> LyricsImportResult {
        try Task.checkCancellation()
        let text = try LyricsTextDecoder.decode(data, maximumBytes: maxInputBytes)
        return try parseNormalized(text)
    }

    /// Imports text, measuring the UTF-8 representation against the configured byte limit.
    public func parse(_ text: String) throws -> LyricsImportResult {
        try Task.checkCancellation()
        let count = text.utf8.count
        guard count <= maxInputBytes else {
            throw LyricsFormatError.inputTooLarge(byteCount: count, limit: maxInputBytes)
        }
        return try parseNormalized(LyricsTextDecoder.normalizeNewlinesAndBOM(text))
    }

    private func parseNormalized(_ text: String) throws -> LyricsImportResult {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LyricsFormatError.emptyInput
        }
        try Task.checkCancellation()
        guard let format = format ?? LyricsFormatDetector.detectInputFormat(in: text) else {
            throw LyricsFormatDetector.containsInputTimeTags(text) ? LyricsFormatError.unrecognizedFormat : .missingTimeline
        }

        let document: LyricsDocument
        switch format.kind {
        case .legacy(let legacy):
            let options = LyricsParseOptions(format: legacy, ttmlProfile: ttmlProfile, maxInputBytes: maxInputBytes)
            let parsed = try LyricsParser().parseNormalized(text, options: options)
            return .init(document: parsed.document, format: format)
        case .krc: document = try KRCParser.parse(text)
        case .spl: document = try SPLParser.parse(text)
        case .srt, .webVTT: document = try SubtitleParser.parse(text, format: format)
        }
        return .init(document: try LyricsParser.finalize(document, format: format), format: format)
    }
}
