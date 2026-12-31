import Foundation
import MelismaFormats

/// Host integration example: file selection is external to the package. Use an explicit hint
/// only when the user's selected profile is ambiguous; the importer detects subtitle cues.
func importTimedText(_ file: Data, saltPlayerProfile: Bool = false) throws -> LyricsDocument {
    let imported = try LyricsImporter(format: saltPlayerProfile ? .spl : nil).parse(file)
    return try LyricsPipeline(.standard).process(imported: imported).document
}
