import Foundation
import MelismaModel

/// Serializes `MelismaModel.LyricsDocument` to standard line-timed LRC with exact loss diagnostics.
internal enum LRCExporter {
    internal static func export(
        _ document: LyricsDocument,
        options: LyricsExportOptions
    ) -> LyricsExportResult {
        var lines = ExportFormatting.buildLRCMetadataHeaders(
            from: document,
            includeMetadata: options.includeMetadata
        )

        for group in document.groups {
            let mainText = group.main.text
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !mainText.isEmpty else { continue }

            let timestamp = ExportFormatting.lrcTimestamp(
                group.main.range.start,
                precision: options.lrcTimestampPrecision
            )
            lines.append("[\(timestamp)]\(mainText)")

            if options.includeTranslations, options.lrcBilingualMode == .sameTimestamp {
                for layer in group.main.translations {
                    let transText = layer.text
                        .replacingOccurrences(of: "\n", with: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !transText.isEmpty else { continue }
                    lines.append("[\(timestamp)]\(transText)")
                }
            }
        }

        let diagnostics = ExportFormatting.collectLRCDiagnostics(
            for: document,
            options: options,
            preservesWordTiming: false
        )

        return LyricsExportResult(
            text: lines.joined(separator: "\n"),
            format: .lrc,
            diagnostics: diagnostics
        )
    }
}
