import Foundation
import MelismaModel

/// Supported serialization output formats in `MelismaFormats`.
public enum LyricsExportFormat: String, CaseIterable, Hashable, Codable, Sendable {
    case ttml
    case lrc
    case lrcA2
}

/// How translations are serialized when exporting to LRC or LRC-A2.
public enum LRCBilingualExportMode: String, CaseIterable, Hashable, Codable, Sendable {
    /// Emit translated lines immediately after the primary line using the same line timestamp.
    case sameTimestamp
    /// Emit only primary lyric lines and omit translations.
    case omitTranslations
}

/// Fractional timestamp precision for LRC and LRC-A2 output.
public enum LRCTimestampPrecision: String, CaseIterable, Hashable, Codable, Sendable {
    /// Two-digit centiseconds (`[mm:ss.xx]`) for maximum compatibility with legacy players.
    case centiseconds
    /// Three-digit milliseconds (`[mm:ss.xxx]`) for highest timing precision.
    case milliseconds
}

/// Configuration controlling lyric serialization.
public struct LyricsExportOptions: Equatable, Hashable, Sendable {
    /// Fallback language tag for translation layers with an empty `language` (default `""`; omitted in TTML when empty).
    public var defaultTranslationLanguage: String
    /// Whether to include document metadata (`amll:meta` / `ttm:title` in TTML; `[ti:]/[ar:]/[al:]/[by:]/[offset:]` in LRC).
    public var includeMetadata: Bool
    public var includeTranslations: Bool
    public var includeRomanizations: Bool
    /// Whether TTML output uses indentation and newlines (default `false` for compact single-line storage/caching).
    public var prettyPrintXML: Bool
    public var lrcBilingualMode: LRCBilingualExportMode
    public var lrcTimestampPrecision: LRCTimestampPrecision

    public init(
        defaultTranslationLanguage: String = "",
        includeMetadata: Bool = true,
        includeTranslations: Bool = true,
        includeRomanizations: Bool = true,
        prettyPrintXML: Bool = false,
        lrcBilingualMode: LRCBilingualExportMode = .sameTimestamp,
        lrcTimestampPrecision: LRCTimestampPrecision = .milliseconds
    ) {
        self.defaultTranslationLanguage = defaultTranslationLanguage
        self.includeMetadata = includeMetadata
        self.includeTranslations = includeTranslations
        self.includeRomanizations = includeRomanizations
        self.prettyPrintXML = prettyPrintXML
        self.lrcBilingualMode = lrcBilingualMode
        self.lrcTimestampPrecision = lrcTimestampPrecision
    }
}

/// Categories of information that cannot be faithfully represented in a target export format.
public enum LyricsExportLossKind: String, CaseIterable, Hashable, Codable, Sendable {
    case wordTiming
    case lineEndTime
    case backgroundVocals
    case duetAlignment
    case rubyAnnotations
    case translations
    case romanizations
    case songStructure
    case wordAttributes
    case metadata
    case openLineAutoClosed
}

/// Structured loss or transformation diagnostic produced during lyric export.
public struct LyricsExportDiagnostic: Equatable, Hashable, Codable, Sendable {
    public var kind: LyricsExportLossKind
    /// Number of affected lines, words, layers, or metadata keys.
    public var affectedCount: Int
    public var message: String

    public init(kind: LyricsExportLossKind, affectedCount: Int, message: String) {
        self.kind = kind
        self.affectedCount = affectedCount
        self.message = message
    }
}

/// Result of exporting a `LyricsDocument`, pairing serialized text with exact loss diagnostics.
public struct LyricsExportResult: Equatable, Hashable, Sendable {
    public var text: String
    public var format: LyricsExportFormat
    public var diagnostics: [LyricsExportDiagnostic]

    /// True when no supported loss diagnostic was triggered; not a byte-for-byte equality check.
    public var isLossless: Bool {
        diagnostics.isEmpty
    }

    public init(
        text: String,
        format: LyricsExportFormat,
        diagnostics: [LyricsExportDiagnostic]
    ) {
        self.text = text
        self.format = format
        self.diagnostics = diagnostics
    }
}

/// Unified serializer for exporting `MelismaModel.LyricsDocument` to TTML, LRC, or LRC-A2.
public struct LyricsExporter: Sendable {
    public init() {}

    public func export(
        _ document: LyricsDocument,
        as format: LyricsExportFormat,
        options: LyricsExportOptions = .init()
    ) throws -> LyricsExportResult {
        switch format {
        case .ttml:
            return TTMLExporter.export(document, options: options)
        case .lrc:
            return LRCExporter.export(document, options: options)
        case .lrcA2:
            return LRCA2Exporter.export(document, options: options)
        }
    }
}

// MARK: - Shared Formatting & Diagnostic Helpers

internal enum ExportFormatting {
    static func isRepresentable(_ time: Double?, precision: LRCTimestampPrecision) -> Bool {
        guard let time else { return true }
        let scale = precision == .milliseconds ? 1000.0 : 100.0
        let ticks = (time * scale).rounded()
        guard time >= 0, ticks <= maximumTicks else { return false }
        return abs(time - ticks / scale) < 1e-9
    }

    /// Largest tick count written out; every integer up to it is exact as a `Double`.
    private static let maximumTicks = 9e15

    /// Saturates instead of wrapping to zero, so a later time never prints before an earlier one.
    private static func ticks(_ time: Double, scale: Double) -> Int {
        Int(min((time * scale).rounded(), maximumTicks))
    }

    /// Formats seconds as `mm:ss.xx` or `mm:ss.xxx` with exact integer rounding (no `00:60.000` rollover bug).
    internal static func lrcTimestamp(_ seconds: Double, precision: LRCTimestampPrecision) -> String {
        let clamped = (seconds.isFinite && seconds > 0) ? seconds : 0
        switch precision {
        case .centiseconds:
            let totalCs = ticks(clamped, scale: 100)
            let minutes = totalCs / 6_000
            let secs = (totalCs % 6_000) / 100
            let cs = totalCs % 100
            return String(format: "%02lld:%02d.%02d", minutes, secs, cs)
        case .milliseconds:
            let totalMs = ticks(clamped, scale: 1000)
            let minutes = totalMs / 60_000
            let secs = (totalMs % 60_000) / 1_000
            let ms = totalMs % 1_000
            return String(format: "%02lld:%02d.%03d", minutes, secs, ms)
        }
    }

    /// Formats seconds for TTML clock attributes (`mm:ss.mmm`, or `hh:mm:ss.mmm` when >= 1 hour).
    internal static func ttmlTimestamp(_ seconds: Double) -> String {
        let clamped = (seconds.isFinite && seconds > 0) ? seconds : 0
        let totalMs = ticks(clamped, scale: 1000)
        let hours = totalMs / 3_600_000
        let minutes = (totalMs % 3_600_000) / 60_000
        let secs = (totalMs % 60_000) / 1_000
        let ms = totalMs % 1_000
        if hours > 0 {
            return String(format: "%02lld:%02d:%02d.%03d", hours, minutes, secs, ms)
        }
        return String(format: "%02lld:%02d.%03d", minutes, secs, ms)
    }

    internal static func escapeXML(_ text: String) -> String {
        var result = text
        if result.contains("&") { result = result.replacingOccurrences(of: "&", with: "&amp;") }
        if result.contains("<") { result = result.replacingOccurrences(of: "<", with: "&lt;") }
        if result.contains(">") { result = result.replacingOccurrences(of: ">", with: "&gt;") }
        if result.contains("\"") { result = result.replacingOccurrences(of: "\"", with: "&quot;") }
        if result.contains("'") { result = result.replacingOccurrences(of: "'", with: "&apos;") }
        return result
    }

    internal static let lrcMetadataOrder: [(key: String, tag: String)] = [
        (LyricsMetadataKey.title, "ti"),
        (LyricsMetadataKey.artist, "ar"),
        (LyricsMetadataKey.album, "al"),
        (LyricsMetadataKey.by, "by"),
        (LyricsMetadataKey.offset, "offset"),
        ("tool", "tool"),
    ]

    internal static let lrcStandardKeys: Set<String> = Set(lrcMetadataOrder.map(\.key))

    internal static func isInternalMetadataKey(_ key: String) -> Bool {
        if key == LyricsMetadataKey.sourceFormat || key == "timingMode" || key == "language" {
            return true
        }
        if key.hasPrefix("agent."), (key.hasSuffix(".type") || key.hasSuffix(".name")) {
            return true
        }
        return false
    }

    internal static func buildLRCMetadataHeaders(
        from document: LyricsDocument,
        includeMetadata: Bool
    ) -> [String] {
        guard includeMetadata else { return [] }
        var lines: [String] = []
        for (key, tag) in lrcMetadataOrder {
            if key == LyricsMetadataKey.title {
                let value = document.title ?? document.metadata[key]?.first
                if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    lines.append("[\(tag):\(value)]")
                }
            } else if let value = document.metadata[key]?.first,
                      !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("[\(tag):\(value)]")
            }
        }
        return lines
    }

    /// Evaluates LRC / LRC-A2 export loss diagnostics, emitting entries only for features actually lost.
    internal static func collectLRCDiagnostics(
        for document: LyricsDocument,
        options: LyricsExportOptions,
        preservesWordTiming: Bool
    ) -> [LyricsExportDiagnostic] {
        var diagnostics: [LyricsExportDiagnostic] = []

        var wordTimedLineCount = 0
        var lostLineEndTimeCount = 0
        var backgroundCount = 0
        var duetCount = 0
        var rubyWordCount = 0
        var lostTranslationCount = 0
        var romanizationCount = 0
        var songStructureCount = 0
        var wordAttributeCount = 0

        for (index, group) in document.groups.enumerated() {
            let main = group.main
            let lineHasWordTiming = main.hasEffectiveWordTiming

            let emitsWordTags = preservesWordTiming && (main.isWordTimed || lineHasWordTiming)
            var endTimePreservedByFormat = false
            if emitsWordTags {
                // The A2 reader infers each visible word's end from the next tag.
                // Gaps, overlaps and a final word ending before the line cannot round-trip.
                let visible = main.words.filter { !$0.isWhitespaceOnly }
                let trailingEnd = visible.last?.range.end ?? main.range.end
                let precision = options.lrcTimestampPrecision
                if visible.indices.contains(where: { i in
                    let range = visible[i].range
                    let inferredEnd = i + 1 < visible.count ? visible[i + 1].range.start : trailingEnd
                    return range.end != inferredEnd || !isRepresentable(range.start, precision: precision)
                        || !isRepresentable(range.end, precision: precision)
                }) {
                    wordTimedLineCount += 1
                }
                endTimePreservedByFormat = trailingEnd == main.range.end
                    && isRepresentable(trailingEnd, precision: precision)
                if main.range.end == nil, trailingEnd != nil { lostLineEndTimeCount += 1 }
            } else if lineHasWordTiming {
                wordTimedLineCount += 1
            }

            if !endTimePreservedByFormat, let end = main.range.end, end.isFinite {
                if !main.isEndEstimated {
                    lostLineEndTimeCount += 1
                } else if index + 1 < document.groups.count {
                    let nextStart = document.groups[index + 1].main.range.start
                    if nextStart.isFinite && (nextStart - end) > 0.05 {
                        lostLineEndTimeCount += 1
                    }
                }
            }

            if group.background != nil || main.isBackground {
                backgroundCount += 1
            }
            if main.isDuet {
                duetCount += 1
            }
            if let part = main.songPart, !part.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                songStructureCount += 1
            }

            func inspectWords(_ words: [LyricWord]) {
                for word in words {
                    if !word.ruby.isEmpty {
                        rubyWordCount += 1
                    }
                    if word.isObscene || word.emptyBeat != nil || !word.romanization.isEmpty {
                        wordAttributeCount += 1
                    }
                }
            }
            inspectWords(main.words)
            if let bg = group.background {
                inspectWords(bg.words)
            }

            let nonEmptyMainTranslations = main.translations.filter {
                !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            let nonEmptyBgTranslations = (group.background?.translations ?? []).filter {
                !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }

            if !options.includeTranslations || options.lrcBilingualMode == .omitTranslations {
                lostTranslationCount += nonEmptyMainTranslations.count + nonEmptyBgTranslations.count
            } else {
                // In sameTimestamp mode, background translations and language metadata cannot be preserved.
                lostTranslationCount += nonEmptyBgTranslations.count
                for layer in nonEmptyMainTranslations where !layer.language.isEmpty || layer.isWordTimed {
                    lostTranslationCount += 1
                }
            }

            let nonEmptyRomans = main.romanizations.filter {
                !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }.count + (group.background?.romanizations ?? []).filter {
                !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }.count
            romanizationCount += nonEmptyRomans
        }

        // Metadata loss count.
        var lostMetadataCount = 0
        if !options.includeMetadata {
            var exportableKeys = Set(document.metadata.keys.filter { !isInternalMetadataKey($0) })
            if let title = document.title, !title.isEmpty {
                exportableKeys.insert(LyricsMetadataKey.title)
            }
            lostMetadataCount = exportableKeys.count
        } else {
            for (key, values) in document.metadata {
                guard !isInternalMetadataKey(key), !lrcStandardKeys.contains(key) else { continue }
                if values.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                    lostMetadataCount += 1
                }
            }
        }

        if wordTimedLineCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .wordTiming,
                affectedCount: wordTimedLineCount,
                message: "LRC cannot preserve all per-word timestamps (\(wordTimedLineCount) line(s))."
            ))
        }
        if lostLineEndTimeCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .lineEndTime,
                affectedCount: lostLineEndTimeCount,
                message: "Explicit line end times or interlude gaps cannot be encoded (\(lostLineEndTimeCount) line(s))."
            ))
        }
        if backgroundCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .backgroundVocals,
                affectedCount: backgroundCount,
                message: "Background vocal layers cannot be represented (\(backgroundCount) group(s))."
            ))
        }
        if duetCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .duetAlignment,
                affectedCount: duetCount,
                message: "Duet vocal alignment cannot be represented (\(duetCount) line(s))."
            ))
        }
        if rubyWordCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .rubyAnnotations,
                affectedCount: rubyWordCount,
                message: "Ruby phonetic annotations cannot be represented (\(rubyWordCount) word(s))."
            ))
        }
        if lostTranslationCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .translations,
                affectedCount: lostTranslationCount,
                message: "Translation content, timing or language tags were omitted or lost (\(lostTranslationCount) layer(s))."
            ))
        }
        if romanizationCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .romanizations,
                affectedCount: romanizationCount,
                message: "Romanization layers cannot be distinctly encoded in LRC (\(romanizationCount) layer(s))."
            ))
        }
        if songStructureCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .songStructure,
                affectedCount: songStructureCount,
                message: "Song section structure labels cannot be represented (\(songStructureCount) line(s))."
            ))
        }
        if wordAttributeCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .wordAttributes,
                affectedCount: wordAttributeCount,
                message: "Word-level attributes (obscene/empty-beat/romanization) cannot be represented (\(wordAttributeCount) word(s))."
            ))
        }
        if lostMetadataCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .metadata,
                affectedCount: lostMetadataCount,
                message: "Extended metadata entries were omitted or unsupported (\(lostMetadataCount) key(s))."
            ))
        }

        return diagnostics
    }
}
