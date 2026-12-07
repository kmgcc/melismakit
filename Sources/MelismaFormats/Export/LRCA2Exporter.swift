import Foundation
import MelismaModel

/// Serializes `MelismaModel.LyricsDocument` to Enhanced LRC-A2 (`<mm:ss.xxx>` word tags)
/// with exact loss diagnostics.
internal enum LRCA2Exporter {
    internal static func export(
        _ document: LyricsDocument,
        options: LyricsExportOptions
    ) -> LyricsExportResult {
        var lines = ExportFormatting.buildLRCMetadataHeaders(
            from: document,
            includeMetadata: options.includeMetadata
        )

        for group in document.groups {
            let main = group.main
            let visibleText = main.text
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !visibleText.isEmpty else { continue }

            let lineStamp = ExportFormatting.lrcTimestamp(
                main.range.start,
                precision: options.lrcTimestampPrecision
            )

            if main.isWordTimed || main.hasEffectiveWordTiming {
                var body = ""
                var lastVisibleEnd: Double?
                for word in main.words {
                    if word.text == "\n" {
                        body += " "
                        continue
                    }
                    if word.isHorizontalSpacing {
                        body += " "
                        continue
                    }
                    let wordText = word.text.replacingOccurrences(of: "\n", with: " ")
                    let wordStartStamp = ExportFormatting.lrcTimestamp(
                        word.range.start,
                        precision: options.lrcTimestampPrecision
                    )
                    body += "<\(wordStartStamp)>\(wordText)"
                    lastVisibleEnd = word.range.end
                }
                if let trailingEnd = lastVisibleEnd ?? main.range.end, trailingEnd.isFinite {
                    let endStamp = ExportFormatting.lrcTimestamp(
                        trailingEnd,
                        precision: options.lrcTimestampPrecision
                    )
                    body += "<\(endStamp)>"
                }
                lines.append("[\(lineStamp)]\(body)")
            } else {
                lines.append("[\(lineStamp)]\(visibleText)")
            }

            if options.includeTranslations, options.lrcBilingualMode == .sameTimestamp {
                for layer in main.translations {
                    let transText = layer.text
                        .replacingOccurrences(of: "\n", with: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !transText.isEmpty else { continue }
                    lines.append("[\(lineStamp)]\(transText)")
                }
            }
        }

        let diagnostics = ExportFormatting.collectLRCDiagnostics(
            for: document,
            options: options,
            preservesWordTiming: true
        )

        return LyricsExportResult(
            text: lines.joined(separator: "\n"),
            format: .lrcA2,
            diagnostics: diagnostics
        )
    }
}
