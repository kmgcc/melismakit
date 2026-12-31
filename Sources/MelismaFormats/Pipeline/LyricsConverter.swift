import Foundation
import MelismaModel

/// Combined result of a one-step lyric format conversion performed by `LyricsConverter`.
///
/// Preserves the serialized output text, detected input format, intermediate `LyricsDocument`,
/// pipeline audit reports, and structured export loss diagnostics.
public struct LyricsConversionResult: Equatable, Hashable, Sendable {
    /// Complete parse, repair, clean, and merge output produced before serialization.
    public var pipelineResult: LyricsPipelineResult
    /// Serialized target text and loss diagnostics produced by `LyricsExporter`.
    public var exportResult: LyricsExportResult

    /// Serialized lyric text in `format`.
    public var text: String {
        exportResult.text
    }

    /// Target format requested for conversion.
    public var format: LyricsExportFormat {
        exportResult.format
    }

    /// Source format detected during parsing, or `nil` when parsing an in-memory document.
    public var detectedFormat: LyricsFormat? {
        pipelineResult.detectedFormat
    }

    /// Exact input profile, including additional formats imported with ``LyricsImporter``.
    public var inputFormat: LyricsInputFormat? { pipelineResult.inputFormat }

    /// Intermediate document produced by the pipeline before export.
    public var document: LyricsDocument {
        pipelineResult.document
    }

    /// Lyrics, instrumental placeholder, or nothing. Check it before storing `text`, which is a valid
    /// but empty document when a placeholder was removed.
    public var content: LyricsContent {
        pipelineResult.content
    }

    /// Structured diagnostics describing any information that could not be faithfully encoded in `format`.
    public var diagnostics: [LyricsExportDiagnostic] {
        exportResult.diagnostics
    }

    /// `true` when export triggered no loss diagnostics.
    public var isLossless: Bool {
        exportResult.isLossless
    }

    public init(
        pipelineResult: LyricsPipelineResult,
        exportResult: LyricsExportResult
    ) {
        self.pipelineResult = pipelineResult
        self.exportResult = exportResult
    }
}

/// High-level convenience entry point for converting lyric text or bytes into another format.
///
/// `LyricsConverter` composes `LyricsPipeline` and `LyricsExporter` without introducing a second
/// parsing or serialization implementation. Its default pipeline configuration is `.standard`,
/// which applies deterministic structural and timing repair without deleting original lines
/// (such as credit lines or instrumental placeholders). Pass `.raw` for lossless zero-mutation
/// parsing or `.playback` when you explicitly want player-oriented cleaning.
public struct LyricsConverter: Sendable {
    public let configuration: LyricsPipelineConfiguration
    public let exportOptions: LyricsExportOptions

    public init(
        configuration: LyricsPipelineConfiguration = .standard,
        exportOptions: LyricsExportOptions = .init()
    ) {
        self.configuration = configuration
        self.exportOptions = exportOptions
    }

    /// Converts lyric text into the requested export format synchronously.
    public func convert(
        _ text: String,
        to format: LyricsExportFormat,
        sideTracks: [LyricsSideTrackInput] = []
    ) throws -> LyricsConversionResult {
        let pipelineResult = try LyricsPipeline(configuration).process(text, sideTracks: sideTracks)
        return try export(pipelineResult, to: format)
    }

    /// Converts raw lyric bytes into the requested export format synchronously.
    public func convert(
        _ data: Data,
        to format: LyricsExportFormat,
        sideTracks: [LyricsSideTrackInput] = []
    ) throws -> LyricsConversionResult {
        let pipelineResult = try LyricsPipeline(configuration).process(data, sideTracks: sideTracks)
        return try export(pipelineResult, to: format)
    }

    /// Converts an existing import, preserving its detected profile and applying the configured
    /// repair, clean, side-track merge and export options without parsing the input again.
    public func convert(
        imported input: LyricsImportResult,
        to format: LyricsExportFormat,
        sideTracks: [LyricsSideTrackInput] = []
    ) throws -> LyricsConversionResult {
        let result = try LyricsPipeline(configuration).process(imported: input, sideTracks: sideTracks)
        return try export(result, to: format)
    }

    private func export(_ pipelineResult: LyricsPipelineResult, to format: LyricsExportFormat) throws -> LyricsConversionResult {
        try Task.checkCancellation()
        let exportResult = try LyricsExporter().export(
            pipelineResult.document,
            as: format,
            options: exportOptions
        )
        return LyricsConversionResult(pipelineResult: pipelineResult, exportResult: exportResult)
    }

    /// Converts lyric text off the caller's executor while honoring structured concurrency cancellation.
    public func convertAsync(
        _ text: String,
        to format: LyricsExportFormat,
        sideTracks: [LyricsSideTrackInput] = []
    ) async throws -> LyricsConversionResult {
        try Task.checkCancellation()
        async let output = try convert(text, to: format, sideTracks: sideTracks)
        let result = try await output
        try Task.checkCancellation()
        return result
    }

    /// Converts raw lyric bytes off the caller's executor while honoring structured concurrency cancellation.
    public func convertAsync(
        _ data: Data,
        to format: LyricsExportFormat,
        sideTracks: [LyricsSideTrackInput] = []
    ) async throws -> LyricsConversionResult {
        try Task.checkCancellation()
        async let output = try convert(data, to: format, sideTracks: sideTracks)
        let result = try await output
        try Task.checkCancellation()
        return result
    }

    /// Convenience one-shot synchronous conversion from lyric text.
    public static func convert(
        _ text: String,
        to format: LyricsExportFormat,
        sideTracks: [LyricsSideTrackInput] = [],
        configuration: LyricsPipelineConfiguration = .standard,
        exportOptions: LyricsExportOptions = .init()
    ) throws -> LyricsConversionResult {
        try LyricsConverter(configuration: configuration, exportOptions: exportOptions)
            .convert(text, to: format, sideTracks: sideTracks)
    }

    /// Convenience one-shot synchronous conversion from raw lyric bytes.
    public static func convert(
        _ data: Data,
        to format: LyricsExportFormat,
        sideTracks: [LyricsSideTrackInput] = [],
        configuration: LyricsPipelineConfiguration = .standard,
        exportOptions: LyricsExportOptions = .init()
    ) throws -> LyricsConversionResult {
        try LyricsConverter(configuration: configuration, exportOptions: exportOptions)
            .convert(data, to: format, sideTracks: sideTracks)
    }

    /// Convenience one-shot asynchronous conversion from lyric text.
    public static func convertAsync(
        _ text: String,
        to format: LyricsExportFormat,
        sideTracks: [LyricsSideTrackInput] = [],
        configuration: LyricsPipelineConfiguration = .standard,
        exportOptions: LyricsExportOptions = .init()
    ) async throws -> LyricsConversionResult {
        try await LyricsConverter(configuration: configuration, exportOptions: exportOptions)
            .convertAsync(text, to: format, sideTracks: sideTracks)
    }

    /// Convenience one-shot asynchronous conversion from raw lyric bytes.
    public static func convertAsync(
        _ data: Data,
        to format: LyricsExportFormat,
        sideTracks: [LyricsSideTrackInput] = [],
        configuration: LyricsPipelineConfiguration = .standard,
        exportOptions: LyricsExportOptions = .init()
    ) async throws -> LyricsConversionResult {
        try await LyricsConverter(configuration: configuration, exportOptions: exportOptions)
            .convertAsync(data, to: format, sideTracks: sideTracks)
    }
}
