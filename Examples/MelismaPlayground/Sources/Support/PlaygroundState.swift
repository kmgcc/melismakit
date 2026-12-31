import CoreGraphics
import Foundation
import ImageIO
import MelismaBackground
import MelismaControls
import MelismaFormats
import MelismaKit
import SwiftUI
#if os(macOS)
import AppKit
#endif

enum PlaygroundPage: String, CaseIterable, Identifiable {
    case lyrics = "Lyrics"
    case formats = "Formats"
    case controls = "Controls"
    case background = "Background"
    case nowPlaying = "Now Playing"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .lyrics: return String(localized: "Lyrics")
        case .formats: return String(localized: "Formats")
        case .controls: return String(localized: "Controls")
        case .background: return String(localized: "Background")
        case .nowPlaying: return String(localized: "Now Playing")
        }
    }

    var systemImage: String {
        switch self {
        case .lyrics: return "music.note.list"
        case .formats: return "doc.text.magnifyingglass"
        case .controls: return "playpause.circle"
        case .background: return "sparkles"
        case .nowPlaying: return "music.quarternote.3"
        }
    }
}

enum PlaygroundWindowAppearance: String, CaseIterable, Identifiable {
    case system = "跟随系统"
    case dark = "深色"
    case light = "浅色"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .system: return String(localized: "跟随系统")
        case .dark: return String(localized: "深色")
        case .light: return String(localized: "浅色")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

enum StageBackdropMode: String, CaseIterable, Identifiable {
    case fluid = "流体背景"
    case dark = "深色纯底"
    case light = "浅色纯底"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .fluid: return String(localized: "流体背景")
        case .dark: return String(localized: "深色纯底")
        case .light: return String(localized: "浅色纯底")
        }
    }
}

@MainActor
@Observable
final class PlaygroundState {
    var controlsOptions = ControlsPreviewOptions()
    var backgroundOptions = BackgroundPreviewOptions()
    var selectedPage: PlaygroundPage = .lyrics
    var windowAppearance: PlaygroundWindowAppearance = .system {
        didSet {
            UserDefaults.standard.set(windowAppearance.rawValue, forKey: windowAppearanceDefaultsKey)
        }
    }
    var lyricsConfiguration = CandidateComparisonPreset.standard.configuration
    var backdropConfiguration: BackdropConfiguration = .standard
    var controlConfiguration = ControlConfiguration()

    var selectedSampleID: String = PlaygroundLyricSample.defaultSample.id
    var loadedSongFolderURL: URL?
    var loadedSongFolders: [PlaygroundSongFolderItem] = []
    var selectedSongFolderID: String?
    var currentDocumentTitle: String = PlaygroundLyricSample.defaultSample.localizedTitle
    var currentDocumentSubtitle: String = PlaygroundLyricSample.defaultSample.localizedSubtitle
    var currentDocument: LyricsDocument?
    var activeOutroState = LyricsOutroState()
    var stageBackdrop: StageBackdropMode = .fluid
    /// Backdrop redraw stride on the shared stage: 1 = every frame, 2 = half rate.
    var stageBackdropStride: Int = 2
    var selectedArtworkPreset: PlaygroundArtworkPreset? = .sunsetNeon
    var artworkSourceLabel: String = PlaygroundArtworkPreset.sunsetNeon.localizedTitle
    var artworkImage: CGImage?
    var savedPresets: [SavedLyricsPreset] = []
    var statusBanner: String?
    var longPressedLyricText: String?
    /// Bumped whenever a document or its media duration is installed, so dependent controls can resync.
    var documentRevision: Int = 0
    var showsPerformanceHUD: Bool = false {
        didSet {
            UserDefaults.standard.set(showsPerformanceHUD, forKey: performanceHUDDefaultsKey)
        }
    }
    /// Controls the live dashed focus guide line overlay on `LyricsPage`.
    var isFocusGuideVisible: Bool = false

    private var focusGuideDragging = false
    private var focusGuideHideTask: Task<Void, Never>?

    func flashFocusGuide(duration: TimeInterval = 2.0) {
        focusGuideHideTask?.cancel()
        isFocusGuideVisible = true
        guard !focusGuideDragging else { return }
        focusGuideHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            if !Task.isCancelled && !focusGuideDragging {
                isFocusGuideVisible = false
            }
        }
    }

    func setFocusGuideDragging(_ dragging: Bool) {
        focusGuideDragging = dragging
        focusGuideHideTask?.cancel()
        isFocusGuideVisible = dragging
    }

    /// Authoritative zero-redraw controller shared by Lyrics & Now Playing pages.
    let lyricsController = LyricsController()
    let audioEngine = PlaygroundAudioEngine()
    // Invalidate the shared stage on transport transitions, never on progress ticks.
    private(set) var stageIsPlaying = false
    /// Rolling `LyricsFrame` telemetry behind the Performance HUD.
    let performanceStore = LyricsPerformanceStore()

    private let presetsDefaultsKey = "MelismaPlayground.SavedLyricsPresets.v1"
    private let lastSongFolderDefaultsKey = "MelismaPlayground.LastSongFolderPath.v1"
    private let windowAppearanceDefaultsKey = "MelismaPlayground.WindowAppearance.v1"
    private let performanceHUDDefaultsKey = "MelismaPlayground.PerformanceHUD.v1"

    init() {
        if let rawAppearance = UserDefaults.standard.string(forKey: windowAppearanceDefaultsKey),
           let savedAppearance = PlaygroundWindowAppearance(rawValue: rawAppearance) {
            windowAppearance = savedAppearance
        }
        showsPerformanceHUD = UserDefaults.standard.bool(forKey: performanceHUDDefaultsKey)
        artworkImage = PlaygroundArtworkPreset.sunsetNeon.makeImage()
        loadSavedPresets()
        audioEngine.onTick = { [weak self] time, playing, isSeek in
            guard let self else { return }
            if self.stageIsPlaying != playing { self.stageIsPlaying = playing }
            self.lyricsController.synchronize(
                time: time,
                playing: playing,
                rate: self.audioEngine.playbackRate,
                seek: isSeek
            )
        }
        if let cliFolder = Self.commandLineSongsFolderURL() {
            importSongFolder(from: cliFolder, autoSelectFirst: true)
        } else if let savedPath = UserDefaults.standard.string(forKey: lastSongFolderDefaultsKey),
                  FileManager.default.fileExists(atPath: savedPath) {
            importSongFolder(from: URL(fileURLWithPath: savedPath), autoSelectFirst: true)
        }
        if currentDocument == nil {
            selectSample(PlaygroundLyricSample.defaultSample)
        }
    }

    private static func commandLineSongsFolderURL() -> URL? {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--songs-dir"), args.indices.contains(idx + 1) {
            let url = URL(fileURLWithPath: args[idx + 1])
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    var selectedSample: PlaygroundLyricSample? {
        guard selectedSongFolderID == nil else { return nil }
        return PlaygroundLyricSample.all.first { $0.id == selectedSampleID }
    }

    var selectedSongFolderItem: PlaygroundSongFolderItem? {
        guard let selectedSongFolderID else { return nil }
        return loadedSongFolders.first { $0.id == selectedSongFolderID }
    }

    func selectSample(_ sample: PlaygroundLyricSample) {
        selectedSongFolderID = nil
        selectedSampleID = sample.id
        currentDocumentTitle = sample.localizedTitle
        currentDocumentSubtitle = sample.localizedSubtitle
        audioEngine.clearAudio()
        let doc = sample.makeDocument()
        installDocument(
            doc,
            title: sample.localizedTitle,
            mediaDuration: sample.defaultMediaDuration ?? doc.mediaDuration ?? ((doc.lastKnownLyricTime ?? 20) + 4),
            initialTime: sample.initialPreviewTime
        )
    }

    func importSongFolder(from url: URL, autoSelectFirst: Bool = true) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let items = PlaygroundSongFolderLoader.scan(rootURL: url)
        guard !items.isEmpty else {
            statusBanner = String(localized: "该文件夹内未找到包含音频、封面或歌词的子文件夹")
            return
        }
        loadedSongFolderURL = url
        loadedSongFolders = items
        UserDefaults.standard.set(url.path, forKey: lastSongFolderDefaultsKey)
        statusBanner = String(localized: "已载入测试文件夹「\(url.lastPathComponent)」（共 \(items.count) 首）")
        if autoSelectFirst, let first = items.first {
            selectSongFolderItem(first, autoPlay: false)
        }
    }

    func clearSongFolder() {
        loadedSongFolderURL = nil
        loadedSongFolders = []
        selectedSongFolderID = nil
        UserDefaults.standard.removeObject(forKey: lastSongFolderDefaultsKey)
        selectSample(PlaygroundLyricSample.defaultSample)
        statusBanner = String(localized: "已切回内置样例")
    }

    func selectSongFolderItem(_ item: PlaygroundSongFolderItem, autoPlay: Bool = false) {
        let wasPlaying = audioEngine.isPlaying
        audioEngine.setPlaying(false)
        selectedSongFolderID = item.id
        currentDocumentTitle = item.displayTitle
        currentDocumentSubtitle = item.summaryBadge

        if let artworkURL = item.artworkURL, let img = loadCGImage(from: artworkURL) {
            selectedArtworkPreset = nil
            artworkSourceLabel = item.displayTitle
            artworkImage = img
        } else {
            let fallback = selectedArtworkPreset ?? .sunsetNeon
            selectedArtworkPreset = fallback
            artworkSourceLabel = fallback.localizedTitle
            artworkImage = fallback.makeImage()
        }

        var authoritativeDuration: Double?
        if let audioURL = item.audioURL {
            do {
                try audioEngine.loadAudio(from: audioURL, notify: false)
                authoritativeDuration = audioEngine.duration
            } catch {
                audioEngine.clearAudio()
                statusBanner = String(localized: "载入音频失败（\(item.displayTitle)）：\(error.localizedDescription)")
            }
        } else {
            audioEngine.clearAudio()
        }

        var loadedDoc: LyricsDocument?
        if let lyricsURL = item.lyricsURL {
            do {
                let data = try Data(contentsOf: lyricsURL, options: .mappedIfSafe)
                var config = LyricsPipelineConfiguration.standard
                config.parse.format = PlaygroundSongFolderLoader.lyricHint(for: lyricsURL)
                if let result = try? LyricsPipeline(config).process(data) {
                    loadedDoc = result.document
                } else {
                    var raw = LyricsPipelineConfiguration.raw
                    raw.parse.format = config.parse.format
                    loadedDoc = try LyricsPipeline(raw).process(data).document
                }
            } catch {
                statusBanner = String(localized: "解析歌词失败（\(item.displayTitle)）：\(error.localizedDescription)")
            }
        }

        let finalDoc = loadedDoc ?? LyricsDocument(groups: [
            LyricGroup(main: LyricLine(range: LyricRange(0, authoritativeDuration ?? 10), text: item.displayTitle))
        ])
        let resolvedDuration = authoritativeDuration ?? finalDoc.mediaDuration ?? ((finalDoc.lastKnownLyricTime ?? 30) + 5)
        installDocument(
            finalDoc,
            title: item.displayTitle,
            mediaDuration: resolvedDuration,
            initialTime: 0
        )
        if autoPlay || wasPlaying {
            audioEngine.setPlaying(true)
        }
    }

    func switchActiveTrack(offset: Int, preservePlayState: Bool = true) {
        let wasPlaying = preservePlayState && audioEngine.isPlaying
        if !loadedSongFolders.isEmpty {
            let currentIdx = loadedSongFolders.firstIndex { $0.id == selectedSongFolderID } ?? 0
            let nextIdx = (currentIdx + offset + loadedSongFolders.count) % loadedSongFolders.count
            selectSongFolderItem(loadedSongFolders[nextIdx], autoPlay: wasPlaying)
            return
        }
        let all = PlaygroundLyricSample.all
        guard !all.isEmpty else { return }
        let currentIdx = all.firstIndex { $0.id == selectedSampleID } ?? 0
        let nextIdx = (currentIdx + offset + all.count) % all.count
        selectSample(all[nextIdx])
        if wasPlaying {
            audioEngine.setPlaying(true)
        }
    }

    private func loadCGImage(from url: URL) -> CGImage? {
        guard let data = try? Data(contentsOf: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
        ]
        if let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return thumb
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Stage lyrics surface with frame telemetry attached for the Performance HUD.
    func lyricsPlayer(configuration: LyricsConfiguration) -> LyricsPlayer {
        LyricsPlayer(controller: lyricsController, configuration: configuration)
            .onFrame { [weak self] frame in
                guard let self, self.showsPerformanceHUD else { return }
                self.performanceStore.record(frame)
            }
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
        documentRevision &+= 1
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
            rate: audioEngine.playbackRate,
            seek: true,
            motion: motion
        )
    }

    func selectArtworkPreset(_ preset: PlaygroundArtworkPreset) {
        selectedArtworkPreset = preset
        artworkSourceLabel = preset.localizedTitle
        artworkImage = preset.makeImage()
    }

    func importLyricFile(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            var config = LyricsPipelineConfiguration.standard
            config.parse.format = PlaygroundSongFolderLoader.lyricHint(for: url)
            let result = try LyricsPipeline(config).process(data)
            let title = result.document.resolvedTitle ?? url.deletingPathExtension().lastPathComponent
            let duration = result.document.mediaDuration ?? ((result.document.lastKnownLyricTime ?? 30) + 5)
            installDocument(result.document, title: title, mediaDuration: duration, initialTime: 0)
            let formatLabel = result.detectedFormat?.rawValue.uppercased() ?? "LYRICS"
            statusBanner = String(localized: "已导入 \(url.lastPathComponent)（\(formatLabel)）")
        } catch {
            statusBanner = String(localized: "导入歌词失败：\(error.localizedDescription)")
        }
    }

    func importAudioFile(from url: URL) {
        do {
            try audioEngine.loadAudio(from: url)
            lyricsController.setMediaDuration(audioEngine.duration)
            documentRevision &+= 1
            statusBanner = String(localized: "已载入音频 \(url.lastPathComponent)")
        } catch {
            statusBanner = String(localized: "导入音频失败：\(error.localizedDescription)")
        }
    }

    func importArtworkFile(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        if let img = loadCGImage(from: url) {
            selectedArtworkPreset = nil
            artworkSourceLabel = url.lastPathComponent
            artworkImage = img
            statusBanner = String(localized: "已载入封面 \(url.lastPathComponent)")
        } else {
            statusBanner = String(localized: "导入封面失败：无法解析图片文件")
        }
    }

    func resetLyricsConfiguration() {
        applyComparisonPreset(.standard)
    }

    func applyComparisonPreset(_ preset: CandidateComparisonPreset) {
        lyricsConfiguration = preset.configuration
        statusBanner = String(localized: "已应用预设：\(preset.localizedTitle)")
    }

    func saveCurrentPreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        savedPresets.removeAll { $0.name == trimmed }
        savedPresets.insert(SavedLyricsPreset(name: trimmed, configuration: lyricsConfiguration), at: 0)
        persistSavedPresets()
        statusBanner = String(localized: "已保存预设「\(trimmed)」")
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
            statusBanner = String(localized: "已导入配置 \(url.lastPathComponent)")
        } catch {
            statusBanner = String(localized: "导入配置失败：\(error.localizedDescription)")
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
