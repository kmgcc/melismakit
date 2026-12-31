import Foundation
import MelismaModel
import MelismaTTML

/// Options controlling lyric parsing.
public struct LyricsParseOptions: Equatable, Hashable, Sendable {
    /// Explicit source format; when `nil`, format is detected automatically from content.
    public var format: LyricsFormat?
    /// Timing semantics forwarded directly to `MelismaTTML.TTMLDecoder` for TTML inputs.
    public var ttmlProfile: TTMLTimingProfile
    /// Maximum accepted input size in bytes (default 10 MB).
    public var maxInputBytes: Int

    public init(
        format: LyricsFormat? = nil,
        ttmlProfile: TTMLTimingProfile = .absolute,
        maxInputBytes: Int = 10 * 1024 * 1024
    ) {
        self.format = format
        self.ttmlProfile = ttmlProfile
        self.maxInputBytes = max(1, maxInputBytes)
    }
}

/// Output of `LyricsParser`, pairing the parsed `LyricsDocument` with its detected format.
public struct LyricsParseResult: Equatable, Hashable, Sendable {
    public var document: LyricsDocument
    public var detectedFormat: LyricsFormat

    public init(document: LyricsDocument, detectedFormat: LyricsFormat) {
        self.document = document
        self.detectedFormat = detectedFormat
    }
}

/// Unified multi-format lyric parser producing `MelismaModel.LyricsDocument` with raw fidelity.
///
/// The parser preserves source timestamps, open intervals (`end == nil`), metadata tags
/// (including `[offset:]`), and raw line order without heuristic deletion or mutation.
public struct LyricsParser: Sendable {
    public init() {}

    public func parse(
        _ text: String,
        options: LyricsParseOptions = .init()
    ) throws -> LyricsParseResult {
        let byteCount = text.utf8.count
        if byteCount > options.maxInputBytes {
            throw LyricsFormatError.inputTooLarge(byteCount: byteCount, limit: options.maxInputBytes)
        }
        let normalized = LyricsTextDecoder.normalizeNewlinesAndBOM(text)
        return try parseNormalized(normalized, options: options)
    }

    public func parse(
        _ data: Data,
        options: LyricsParseOptions = .init()
    ) throws -> LyricsParseResult {
        if data.count > options.maxInputBytes {
            throw LyricsFormatError.inputTooLarge(byteCount: data.count, limit: options.maxInputBytes)
        }
        guard !data.isEmpty else {
            throw LyricsFormatError.emptyInput
        }
        guard let decoded = LyricsTextDecoder.decode(data) else {
            throw LyricsFormatError.unreadableEncoding
        }
        return try parseNormalized(decoded, options: options)
    }

    public func parseDocument(
        _ text: String,
        options: LyricsParseOptions = .init()
    ) throws -> LyricsDocument {
        try parse(text, options: options).document
    }

    public func parseDocument(
        _ data: Data,
        options: LyricsParseOptions = .init()
    ) throws -> LyricsDocument {
        try parse(data, options: options).document
    }

    /// Parses lyric bytes off the caller's executor while honoring structured concurrency cancellation.
    public func parseAsync(
        _ data: Data,
        options: LyricsParseOptions = .init()
    ) async throws -> LyricsParseResult {
        try Task.checkCancellation()
        async let output = try parse(data, options: options)
        let result = try await output
        try Task.checkCancellation()
        return result
    }

    /// Parses lyric text off the caller's executor while honoring structured concurrency cancellation.
    public func parseAsync(
        _ text: String,
        options: LyricsParseOptions = .init()
    ) async throws -> LyricsParseResult {
        try Task.checkCancellation()
        async let output = try parse(text, options: options)
        let result = try await output
        try Task.checkCancellation()
        return result
    }

    internal func parseNormalized(
        _ text: String,
        options: LyricsParseOptions
    ) throws -> LyricsParseResult {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LyricsFormatError.emptyInput
        }

        try Task.checkCancellation()
        let format: LyricsFormat
        if let explicit = options.format {
            format = explicit
        } else if let detected = LyricsFormatDetector.detect(in: text) {
            format = detected
        } else if LyricsFormatDetector.containsTimeTags(text) {
            throw LyricsFormatError.unrecognizedFormat
        } else {
            throw LyricsFormatError.missingTimeline
        }

        try Task.checkCancellation()
        var document: LyricsDocument
        switch format {
        case .ttml:
            let decoderOptions = TTMLDecoderOptions(
                profile: options.ttmlProfile,
                maximumInputBytes: max(1024, options.maxInputBytes)
            )
            do {
                document = try TTMLDecoder(options: decoderOptions).decode(text)
            } catch let error as TTMLDecodingError {
                throw LyricsFormatError.ttmlDecoding(error)
            }
        case .lrc:
            document = try LRCParser.parse(text)
        case .lrcA2:
            document = try LRCA2Parser.parse(text)
        case .yrc:
            document = try YRCParser.parse(text)
        case .qrc:
            document = try QRCParser.parse(text)
        case .lys:
            document = try LYSParser.parse(text)
        case .lyl:
            document = try LYLParser.parse(text)
        case .lqe:
            document = try LQEParser.parse(text)
        }

        return LyricsParseResult(
            document: try Self.finalize(document, format: LyricsInputFormat(format)),
            detectedFormat: format
        )
    }

    /// Apply the same document-level invariants to both import entry points.
    static func finalize(_ parsed: LyricsDocument, format: LyricsInputFormat) throws -> LyricsDocument {
        var document = parsed
        if format.legacyFormat != .ttml, document.isEmpty {
            throw LyricsFormatError.emptyLyrics
        }
        if document.metadata[LyricsMetadataKey.sourceFormat]?.isEmpty ?? true {
            document.metadata[LyricsMetadataKey.sourceFormat] = [format.identifier]
        }
        if document.title == nil, let metaTitle = document.metadata[LyricsMetadataKey.title]?.first {
            document.title = metaTitle
        }
        return document
    }
}
