import Foundation
import MelismaModel

/// An optional side track (translation or romanization) supplied to `LyricsPipeline`.
public struct LyricsSideTrackInput: Equatable, Hashable, Sendable {
    /// Input payload for a translation or romanization side track.
    public enum Source: Equatable, Hashable, Sendable {
        /// Raw lyric text decoded with the supplied parse options.
        case text(String, parseOptions: LyricsParseOptions = .init())
        /// Raw lyric bytes decoded with automatic encoding detection.
        case data(Data, parseOptions: LyricsParseOptions = .init())
        /// Pre-parsed `LyricsDocument` ready for merging.
        case document(LyricsDocument)
    }

    public var source: Source
    public var mergeOptions: LyricsTrackMergeOptions

    public init(source: Source, mergeOptions: LyricsTrackMergeOptions) {
        self.source = source
        self.mergeOptions = mergeOptions
    }
}

/// Complete pipeline configuration combining Parse, Repair, and Clean/Infer options.
public struct LyricsPipelineConfiguration: Equatable, Hashable, Sendable {
    public var parse: LyricsParseOptions
    public var repair: LyricsRepairOptions
    public var clean: LyricsCleanOptions

    public init(
        parse: LyricsParseOptions = .init(),
        repair: LyricsRepairOptions = .standard,
        clean: LyricsCleanOptions = .playback
    ) {
        self.parse = parse
        self.repair = repair
        self.clean = clean
    }

    /// Raw lossless parsing: no offset application, no timing mutations, no content cleaning.
    public static let raw = LyricsPipelineConfiguration(
        parse: .init(),
        repair: .none,
        clean: .none
    )

    /// Deterministic structural and timing repair without semantic deletion or heuristic inference.
    public static let standard = LyricsPipelineConfiguration(
        parse: .init(),
        repair: .standard,
        clean: .none
    )

    /// Recommended player preset: full structural repair plus bilingual folding, credit stripping,
    /// instrumental placeholder detection, and interlude truncation on open line-timed lyrics.
    public static let playback = LyricsPipelineConfiguration(
        parse: .init(),
        repair: .standard,
        clean: .playback
    )
}

/// A side track left out because it could not be parsed.
public struct LyricsSkippedSideTrack: Equatable, Hashable, Sendable {
    /// Position in the `sideTracks` array passed to the pipeline.
    public var index: Int
    public var role: LyricsTrackRole
    public var error: LyricsFormatError

    public init(index: Int, role: LyricsTrackRole, error: LyricsFormatError) {
        self.index = index
        self.role = role
        self.error = error
    }
}

/// What a processed lyric source turned out to hold.
public enum LyricsContent: Equatable, Hashable, Sendable {
    /// Lyrics to show; the document has at least one group.
    case lyrics(LyricsDocument)
    /// The source only says that the track is instrumental (e.g. `"Instrumental"` or `"纯音乐，请欣赏"`).
    case instrumentalPlaceholder
    /// Nothing is left after cleaning.
    case empty
}

/// Aggregated output of `LyricsPipeline`, including the final `LyricsDocument` and audit reports from each stage.
public struct LyricsPipelineResult: Equatable, Hashable, Sendable {
    public var document: LyricsDocument
    /// Original 1.x format, or `nil` for extended imports and bare in-memory documents.
    public var detectedFormat: LyricsFormat? {
        didSet { extendedFormat = nil }
    }
    fileprivate var extendedFormat: LyricsInputFormat?
    /// Exact input profile for parsed text, bytes or an explicit import; `nil` for bare documents.
    public var inputFormat: LyricsInputFormat? {
        detectedFormat.map(LyricsInputFormat.init) ?? extendedFormat
    }
    public var repairReport: LyricsRepairReport
    public var cleanReport: LyricsCleanReport
    /// One report per side track, in input order. A skipped track has an all-zero report.
    public var mergeReports: [LyricsTrackMergeReport]
    /// Side tracks that could not be parsed. They never prevent the primary lyrics from being returned.
    public var skippedSideTracks: [LyricsSkippedSideTrack] = []

    /// The result as one value to switch over, so a placeholder or an empty document cannot pass for lyrics.
    ///
    /// Prefer this to `document`, which is merely empty for a placeholder, or still holds the
    /// placeholder text when `dropInstrumentalPlaceholder` is `false`.
    public var content: LyricsContent {
        if cleanReport.isInstrumentalPlaceholder { return .instrumentalPlaceholder }
        return document.isEmpty ? .empty : .lyrics(document)
    }

    public init(
        document: LyricsDocument,
        detectedFormat: LyricsFormat?,
        repairReport: LyricsRepairReport,
        cleanReport: LyricsCleanReport,
        mergeReports: [LyricsTrackMergeReport]
    ) {
        self.document = document
        self.detectedFormat = detectedFormat
        self.repairReport = repairReport
        self.cleanReport = cleanReport
        self.mergeReports = mergeReports
    }
}

/// Authoritative orchestrator executing Parse -> Repair A -> Clean A -> Interlude/Close/Overlap/Background
/// -> Clean B -> Side Track Merge -> Clean C -> Finalize in causal order.
public struct LyricsPipeline: Sendable {
    public let configuration: LyricsPipelineConfiguration

    public init(_ configuration: LyricsPipelineConfiguration = .playback) {
        self.configuration = configuration
    }

    /// Side tracks that cannot be parsed are left out and listed in `skippedSideTracks`; only the
    /// primary text throws `LyricsFormatError`.
    public func process(
        _ text: String,
        sideTracks: [LyricsSideTrackInput] = []
    ) throws -> LyricsPipelineResult {
        let parsed = try LyricsParser().parse(text, options: configuration.parse)
        return try runStages(
            document: parsed.document,
            detectedFormat: parsed.detectedFormat,
            sideTracks: sideTracks
        )
    }

    public func process(
        _ data: Data,
        sideTracks: [LyricsSideTrackInput] = []
    ) throws -> LyricsPipelineResult {
        let parsed = try LyricsParser().parse(data, options: configuration.parse)
        return try runStages(
            document: parsed.document,
            detectedFormat: parsed.detectedFormat,
            sideTracks: sideTracks
        )
    }

    /// Processes an import without reparsing or dropping its source format. To merge side tracks
    /// in an additional format, import them first and pass their documents as `.document` sources.
    public func process(
        imported input: LyricsImportResult,
        sideTracks: [LyricsSideTrackInput] = []
    ) throws -> LyricsPipelineResult {
        var result = try runStages(
            document: input.document, detectedFormat: input.format.legacyFormat, sideTracks: sideTracks
        )
        if input.format.legacyFormat == nil { result.extendedFormat = input.format }
        return result
    }

    /// Runs repair, cleaning, and side-track merging on an already-parsed in-memory `LyricsDocument`.
    public func process(
        _ document: LyricsDocument,
        sideTracks: [LyricsSideTrackInput] = []
    ) throws -> LyricsPipelineResult {
        try runStages(
            document: document,
            detectedFormat: nil,
            sideTracks: sideTracks
        )
    }

    /// Processes lyric bytes off the caller's executor while honoring structured concurrency cancellation.
    public func processAsync(
        _ data: Data,
        sideTracks: [LyricsSideTrackInput] = []
    ) async throws -> LyricsPipelineResult {
        try Task.checkCancellation()
        async let output = try process(data, sideTracks: sideTracks)
        let result = try await output
        try Task.checkCancellation()
        return result
    }

    /// Processes lyric text off the caller's executor while honoring structured concurrency cancellation.
    public func processAsync(
        _ text: String,
        sideTracks: [LyricsSideTrackInput] = []
    ) async throws -> LyricsPipelineResult {
        try Task.checkCancellation()
        async let output = try process(text, sideTracks: sideTracks)
        let result = try await output
        try Task.checkCancellation()
        return result
    }

    // MARK: - Canonical 8-Stage Execution

    private func runStages(
        document initialDocument: LyricsDocument,
        detectedFormat: LyricsFormat?,
        sideTracks: [LyricsSideTrackInput]
    ) throws -> LyricsPipelineResult {
        let parser = LyricsParser()
        let repairer = LyricsRepairer()
        let cleaner = LyricsCleaner()
        let merger = LyricsTrackMerger()

        // Stage 1: Parse any side tracks up front.
        var parsedSideTracks: [(document: LyricsDocument?, mergeOptions: LyricsTrackMergeOptions)] = []
        var skippedSideTracks: [LyricsSkippedSideTrack] = []
        parsedSideTracks.reserveCapacity(sideTracks.count)
        for (index, side) in sideTracks.enumerated() {
            try Task.checkCancellation()
            var sideDoc: LyricsDocument?
            do {
                switch side.source {
                case .text(let text, let parseOptions):
                    sideDoc = try parser.parseDocument(text, options: parseOptions)
                case .data(let data, let parseOptions):
                    sideDoc = try parser.parseDocument(data, options: parseOptions)
                case .document(let doc):
                    sideDoc = doc
                }
            } catch let error as LyricsFormatError {
                skippedSideTracks.append(LyricsSkippedSideTrack(index: index, role: side.mergeOptions.role, error: error))
            }
            var mergeOptions = side.mergeOptions
            if mergeOptions.creditRules == .standard { mergeOptions.creditRules = configuration.clean.creditRules }
            parsedSideTracks.append((sideDoc, mergeOptions))
        }

        var doc = initialDocument
        var repairReport = LyricsRepairReport()
        var cleanReport = LyricsCleanReport()

        try Task.checkCancellation()
        // Stage 2: Repair A (offset, bounds, whitespace, chronological sort) — preserves `isOpen`.
        repairer.repairPhaseA(&doc, options: configuration.repair, report: &repairReport)

        try Task.checkCancellation()
        // Stage 3: Clean A (bilingual folding, credit stripping, instrumental detection, speaker duet).
        cleaner.cleanPhaseA(&doc, options: configuration.clean, report: &cleanReport)

        try Task.checkCancellation()
        // Stage 4: Interlude truncation (while lines are still `isOpen`) -> close open lines -> fix overlaps -> attach backgrounds.
        if configuration.clean.truncateLongInterludes {
            cleaner.truncateLongInterludes(
                &doc,
                threshold: configuration.clean.interludeThreshold,
                report: &cleanReport
            )
        }
        repairer.repairPhaseB(&doc, options: configuration.repair, report: &repairReport)

        try Task.checkCancellation()
        // Stage 5: Clean B (bracket-based background and duet inference).
        cleaner.cleanPhaseB(&doc, options: configuration.clean, report: &cleanReport)

        // Stage 6: Merge side tracks (with trailing parenthetical background translation splitting).
        var mergeReports: [LyricsTrackMergeReport] = []
        mergeReports.reserveCapacity(parsedSideTracks.count)
        for (sideDoc, mergeOptions) in parsedSideTracks {
            try Task.checkCancellation()
            guard let sideDoc else {
                mergeReports.append(LyricsTrackMergeReport())
                continue
            }
            let merged = merger.merge(sideDoc, into: doc, options: mergeOptions)
            doc = merged.document
            mergeReports.append(merged.report)
        }

        try Task.checkCancellation()
        // Stage 7: Clean C (round brackets split across two lines), once translations are matched per line.
        cleaner.cleanPhaseC(&doc, options: configuration.clean, report: &cleanReport)

        // Stage 8: Finalize document-level metrics.
        repairer.finalizeMetrics(&doc, options: configuration.repair)

        var result = LyricsPipelineResult(
            document: doc,
            detectedFormat: detectedFormat,
            repairReport: repairReport,
            cleanReport: cleanReport,
            mergeReports: mergeReports
        )
        result.skippedSideTracks = skippedSideTracks
        return result
    }
}
