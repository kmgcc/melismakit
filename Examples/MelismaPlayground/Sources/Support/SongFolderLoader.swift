import Foundation
import MelismaFormats

/// A single local song bundle discovered inside a user-selected test songs folder.
///
/// Expected layout:
/// ```
/// <RootFolder>/
///   <SongSubfolder>/
///     audio.mp3 (or .m4a / .flac / .wav / .aac)
///     cover.jpg (or .png / .webp / .heic)
///     lyrics.ttml (or .lrc / .yrc / .qrc / .lys / .lyl / .lqe / .krc / .spl / .srt / .vtt)
/// ```
struct PlaygroundSongFolderItem: Identifiable, Hashable {
    let id: String
    let folderURL: URL
    let displayTitle: String
    let audioURL: URL?
    let artworkURL: URL?
    let lyricsURL: URL?

    var summaryBadge: String {
        var parts: [String] = []
        if let audioURL {
            parts.append(audioURL.pathExtension.uppercased())
        }
        if let lyricsURL {
            parts.append(lyricsURL.pathExtension.uppercased())
        }
        if artworkURL != nil {
            parts.append(String(localized: "封面"))
        }
        return parts.joined(separator: " · ")
    }
}

enum PlaygroundSongFolderLoader {
    private static let audioExtensions: Set<String> = [
        "mp3", "m4a", "flac", "wav", "aac", "aiff", "aif", "caf", "alac",
    ]
    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "webp", "heic", "tiff",
    ]
    private static let lyricPriority: [String] = [
        "ttml", "xml", "lrc", "yrc", "qrc", "lys", "lyl", "lqe", "krc", "spl", "srt", "vtt",
    ]

    // A line-only KRC is indistinguishable from Lyricify Lines, and SPL intentionally overlaps LRC.
    // Only these ambiguous profiles need a hint; preserve content detection for all legacy imports.
    static func lyricHint(for url: URL) -> LyricsInputFormat? {
        switch url.pathExtension.lowercased() {
        case "spl": .spl
        case "krc": .krc
        default: nil
        }
    }

    static func scan(rootURL: URL) -> [PlaygroundSongFolderItem] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let subfolders = entries
            .filter { url in
                (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            }
            .sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }

        var items = subfolders.compactMap { parseSongFolder($0) }

        // If the user selected a single song folder directly rather than a parent container, support it too.
        if items.isEmpty, let single = parseSongFolder(rootURL) {
            items = [single]
        }
        return items
    }

    private static func parseSongFolder(_ folderURL: URL) -> PlaygroundSongFolderItem? {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        let sorted = files.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }

        let audioURL = sorted.first { audioExtensions.contains($0.pathExtension.lowercased()) }

        let imageCandidates = sorted.filter { imageExtensions.contains($0.pathExtension.lowercased()) }
        let artworkURL = imageCandidates.first {
            let stem = $0.deletingPathExtension().lastPathComponent.lowercased()
            return stem == "cover" || stem == "artwork" || stem == "folder" || stem == "front"
        } ?? imageCandidates.first

        var lyricsURL: URL?
        for ext in lyricPriority {
            if let match = sorted.first(where: { $0.pathExtension.lowercased() == ext }) {
                lyricsURL = match
                break
            }
        }

        guard audioURL != nil || artworkURL != nil || lyricsURL != nil else {
            return nil
        }

        return PlaygroundSongFolderItem(
            id: folderURL.path,
            folderURL: folderURL,
            displayTitle: cleanedTitle(from: folderURL.lastPathComponent),
            audioURL: audioURL,
            artworkURL: artworkURL,
            lyricsURL: lyricsURL
        )
    }

    private static func cleanedTitle(from folderName: String) -> String {
        // Strip leading numeric ordering prefixes like "01_" or "01 - " for clean display.
        if let range = folderName.range(of: #"^\d{1,3}[_\.\s]+"#, options: .regularExpression) {
            let trimmed = String(folderName[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return folderName
    }
}
