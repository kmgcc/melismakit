import Foundation
import MelismaFormats

/// Host integration example: file selection is external to the package. Use an explicit hint
/// only when the user's selected profile is ambiguous; the normal pipeline detects subtitle cues.
func importTimedText(_ file: Data, saltPlayerProfile: Bool = false) throws -> LyricsDocument {
    var configuration = LyricsPipelineConfiguration.standard
    configuration.parse.format = saltPlayerProfile ? .spl : nil
    return try LyricsPipeline(configuration).process(file).document
}
