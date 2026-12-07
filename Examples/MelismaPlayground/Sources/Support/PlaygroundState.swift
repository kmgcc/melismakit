import CoreGraphics
import Foundation
import ImageIO
import MelismaBackground
import MelismaControls
import MelismaFormats
import MelismaKit
import SwiftUI

enum PlaygroundPage: String, CaseIterable, Identifiable {
    case lyrics = "Lyrics"
    case formats = "Formats"
    case controls = "Controls"
    case background = "Background"
    case nowPlaying = "Now Playing"
    case performance = "Performance"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .lyrics: return "music.note.list"
        case .formats: return "doc.text.magnifyingglass"
        case .controls: return "playpause.circle"
        case .background: return "sparkles"
        case .nowPlaying: return "music.quarternote.3"
        case .performance: return "gauge.with.dots.needle.67percent"
        }
    }
}

enum StageBackdropMode: String, CaseIterable, Identifiable {
    case fluid = "流体背景"
    case dark = "深色纯底"
    case light = "浅色纯底"

    var id: String { rawValue }
}

@MainActor
final class PlaygroundState: ObservableObject {
    @Published var selectedPage: PlaygroundPage = .lyrics
    @Published var lyricsConfiguration = LyricsConfiguration()
    @Published var backdropConfiguration = BackdropConfiguration.standard
    @Published var controlConfiguration = ControlConfiguration()

    @Published var selectedSampleID: String = PlaygroundLyricSample.all[0].id
    @Published var currentDocumentTitle: String = PlaygroundLyricSample.all[0].title
    @Published var currentDocument: LyricsDocument?
    @Published var activeOutroState = LyricsOutroState()
    @Published var stageBackdrop: StageBackdropMode = .fluid
    @Published var selectedArtworkPreset: PlaygroundArtworkPreset = .sunsetNeon
    @Published var artworkImage: CGImage?
    @Published var savedPresets: [SavedLyricsPreset] = []
    @Published var statusBanner: String?
    @Published var longPressedLyricText: String?

    /// Authoritative zero-redraw controller shared by Lyrics & Now Playing pages.
    let lyricsController = LyricsController()
    let audioEngine = PlaygroundAudioEngine()

    private let presetsDefaultsKey = "MelismaPlayground.SavedLyricsPresets.v1"

    init() {
        artworkImage = selectedArtworkPreset.makeImage()
        loadSavedPresets()
        audioEngine.onTick = { [weak self] time, playing, isSeek in
            guard let self else { return }
            self.lyricsController.synchronize(
                time: time,
                playing: playing,
                seek: isSeek,
                motion: isSeek ? .immediate : .immediate
            )
        }
        if let first = PlaygroundLyricSample.all.first {
            selectSample(first)
        }
    }

    var selectedSample: PlaygroundLyricSample? {
        PlaygroundLyricSample.all.first { $0.id == selectedSampleID }
    }

    func selectSample(_ sample: PlaygroundLyricSample) {
        selectedSampleID = sample.id
        currentDocumentTitle = sample.title
        let doc = sample.makeDocument()
        installDocument(
            doc,
            title: sample.title,
            mediaDuration: sample.defaultMediaDuration ?? doc.mediaDuration ?? ((doc.lastKnownLyricTime ?? 20) + 4),
            initialTime: sample.initialPreviewTime
        )
    }

    func installDocument(
        _ document: LyricsDocument,
        title: String,
        mediaDuration: Double?,
        initialTime: Double = 0,
        switchToLyricsPage: Bool = false
    ) {
        audioEngine.setPlaying(false)
        currentDocument = document
        currentDocumentTitle = title
        let resolvedDuration = max(1, mediaDuration ?? document.mediaDuration ?? ((document.lastKnownLyricTime ?? 20) + 4))
        audioEngine.duration = resolvedDuration
        let startTime = min(max(0, initialTime), resolvedDuration)
        audioEngine.seek(to: startTime, notify: false)
        lyricsController.install(
            document: document,
            mediaDuration: mediaDuration,
            time: startTime,
            playing: false
        )
        activeOutroState = lyricsController.outroState
        if switchToLyricsPage {
            selectedPage = .lyrics
        }
    }

    func updateMediaDurationLive(_ duration: Double?) {
        if let duration, duration.isFinite, duration > 0 {
            audioEngine.duration = duration
        }
        lyricsController.setMediaDuration(duration)
    }

    func seek(to time: Double, motion: LyricsSeekMotion = .immediate, playAfter: Bool = false) {
        let clamped = min(max(0, time), max(1, audioEngine.duration))
        audioEngine.seek(to: clamped, notify: false)
        if playAfter {
            audioEngine.setPlaying(true)
        }
        lyricsController.synchronize(
            time: clamped,
            playing: audioEngine.isPlaying,
            seek: true,
            motion: motion
        )
    }

    func selectArtworkPreset(_ preset: PlaygroundArtworkPreset) {
        selectedArtworkPreset = preset
        artworkImage = preset.makeImage()
    }

    func importLyricFile(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let result = try LyricsPipeline(.standard).process(data)
            let title = result.document.resolvedTitle ?? url.deletingPathExtension().lastPathComponent
            let duration = result.document.mediaDuration ?? ((result.document.lastKnownLyricTime ?? 30) + 5)
            installDocument(result.document, title: title, mediaDuration: duration, initialTime: 0)
            let formatLabel = result.detectedFormat?.rawValue.uppercased() ?? "LYRICS"
            statusBanner = "已导入 \(url.lastPathComponent)（\(formatLabel)）"
        } catch {
            statusBanner = "导入歌词失败：\(error.localizedDescription)"
        }
    }

    func importAudioFile(from url: URL) {
        do {
            try audioEngine.loadAudio(from: url)
            lyricsController.setMediaDuration(audioEngine.duration)
            statusBanner = "已载入音频 \(url.lastPathComponent)"
        } catch {
            statusBanner = "导入音频失败：\(error.localizedDescription)"
        }
    }

    func importArtworkFile(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            if let source = CGImageSourceCreateWithData(data as CFData, nil),
               let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                artworkImage = image
                statusBanner = "已载入封面 \(url.lastPathComponent)"
            }
        } catch {
            statusBanner = "导入封面失败：\(error.localizedDescription)"
        }
    }

    func resetLyricsConfiguration() {
        lyricsConfiguration = LyricsConfiguration()
        statusBanner = "已恢复 LyricsConfiguration 默认值"
    }

    func applyComparisonPreset(_ preset: CandidateComparisonPreset) {
        lyricsConfiguration = preset.configuration
        statusBanner = "已应用预设：\(preset.rawValue)"
    }

    func saveCurrentPreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        savedPresets.removeAll { $0.name == trimmed }
        savedPresets.insert(SavedLyricsPreset(name: trimmed, configuration: lyricsConfiguration), at: 0)
        persistSavedPresets()
        statusBanner = "已保存预设「\(trimmed)」"
    }

    func deletePreset(_ preset: SavedLyricsPreset) {
        savedPresets.removeAll { $0.id == preset.id }
        persistSavedPresets()
    }

    func exportConfigurationJSON() throws -> Data {
        try LyricsConfigurationCodeGenerator.encodeJSON(lyricsConfiguration)
    }

    func importConfigurationJSON(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            lyricsConfiguration = try LyricsConfigurationCodeGenerator.decodeJSON(data)
            statusBanner = "已导入配置 \(url.lastPathComponent)"
        } catch {
            statusBanner = "导入配置失败：\(error.localizedDescription)"
        }
    }

    private func loadSavedPresets() {
        guard let data = UserDefaults.standard.data(forKey: presetsDefaultsKey),
              let decoded = try? JSONDecoder().decode([SavedLyricsPreset].self, from: data) else {
            return
        }
        savedPresets = decoded
    }

    private func persistSavedPresets() {
        if let data = try? JSONEncoder().encode(savedPresets) {
            UserDefaults.standard.set(data, forKey: presetsDefaultsKey)
        }
    }
}
