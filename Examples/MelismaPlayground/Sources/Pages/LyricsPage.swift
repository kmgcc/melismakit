import MelismaBackground
import MelismaControls
import MelismaKit
import MelismaStage
import SwiftUI
import UniformTypeIdentifiers

struct LyricsPage: View {
    @Bindable var state: PlaygroundState
    @Binding var showCodeSheet: Bool

    @State private var viewportPreset: PlaygroundViewportPreset = .custom
    @State private var customViewportSize = CGSize(width: 760, height: 600)

    @State private var showFolderImporter = false
    @State private var showLyricImporter = false
    @State private var showAudioImporter = false
    @State private var showArtworkImporter = false

    var body: some View {
        VStack(spacing: 0) {
            topToolbar
            Divider()
            stageArea
            Divider()
            LiveTransportFooter(state: state, audioEngine: state.audioEngine, showsLyricsFollow: true)
        }
        .sheet(isPresented: $showCodeSheet) {
            SwiftCodeExportSheet(configuration: state.lyricsConfiguration)
        }
        .fileImporter(
            isPresented: $showFolderImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                state.importSongFolder(from: url)
            }
        }
        .fileImporter(
            isPresented: $showLyricImporter,
            allowedContentTypes: [.plainText, .xml, .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                state.importLyricFile(from: url)
            }
        }
        .fileImporter(
            isPresented: $showAudioImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                state.importAudioFile(from: url)
            }
        }
        .fileImporter(
            isPresented: $showArtworkImporter,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                state.importArtworkFile(from: url)
            }
        }
    }

    // MARK: - Top Toolbar

    private var topToolbar: some View {
        FlowLayout(spacing: 8, lineSpacing: 6) {
            HStack(spacing: 6) {
                if let cgImage = state.artworkImage {
                    Image(decorative: cgImage, scale: 1.0)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 24, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }

                if !state.loadedSongFolders.isEmpty {
                    Button {
                        state.switchActiveTrack(offset: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .controlSize(.small)
                    .help("上一首测试歌曲")
                }

                Menu {
                    if !state.loadedSongFolders.isEmpty {
                        Section("测试文件夹（\(state.loadedSongFolders.count) 首）") {
                            ForEach(Array(state.loadedSongFolders.enumerated()), id: \.element.id) { idx, item in
                                Button {
                                    state.selectSongFolderItem(item)
                                } label: {
                                    HStack {
                                        Text("\(idx + 1). \(item.displayTitle)")
                                        if item.id == state.selectedSongFolderID {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Section("内置样例") {
                        ForEach(PlaygroundLyricSample.all) { sample in
                            Button {
                                state.selectSample(sample)
                            } label: {
                                HStack {
                                    Text("[\(sample.localizedCategory)] \(sample.localizedTitle)")
                                    if state.selectedSongFolderID == nil && sample.id == state.selectedSampleID {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    Label(state.currentDocumentTitle, systemImage: state.selectedSongFolderID != nil ? "folder.fill" : "music.note.list")
                        .lineLimit(1)
                }
                .controlSize(.small)

                if !state.loadedSongFolders.isEmpty {
                    Button {
                        state.switchActiveTrack(offset: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .controlSize(.small)
                    .help("下一首测试歌曲")
                }
            }

            Picker("视口", selection: $viewportPreset) {
                ForEach(PlaygroundViewportPreset.allCases) { preset in
                    Text(preset.localizedTitle).tag(preset)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)

            CapsuleSegmentedPicker(
                options: Array(StageBackdropMode.allCases),
                selection: $state.stageBackdrop
            ) { $0.localizedTitle }

            Menu {
                Button("导入测试歌曲文件夹…", systemImage: "folder.badge.plus") {
                    showFolderImporter = true
                }
                if !state.loadedSongFolders.isEmpty {
                    Button("移除测试文件夹（恢复内置样例）", role: .destructive) {
                        state.clearSongFolder()
                    }
                }
                Divider()
                Button("导入单个歌词文件 (TTML/LRC/YRC/QRC…)", systemImage: "doc.text") {
                    showLyricImporter = true
                }
                Button("导入单个音频 (MP3/M4A/FLAC/WAV)", systemImage: "waveform") {
                    showAudioImporter = true
                }
                Button("导入单个封面图片", systemImage: "photo") {
                    showArtworkImporter = true
                }
                if state.audioEngine.loadedAudioName != nil {
                    Divider()
                    Button("卸载音频（改用合成时钟）", role: .destructive) {
                        state.audioEngine.clearAudio()
                    }
                }
            } label: {
                Label("导入", systemImage: "square.and.arrow.down")
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Stage

    private var stageArea: some View {
        ViewportSimulatorContainer(preset: viewportPreset, customSize: $customViewportSize) {
            ZStack {
                if state.stageBackdrop == .fluid {
                    state.fluidLyricsStage()
                } else {
                    stageBackdropView
                    lyricsCanvas
                }
                focusGuideOverlay
            }
            .environment(\.colorScheme, stageColorScheme)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomTrailing) {
            if state.showsPerformanceHUD {
                PerformanceHUDView(state: state)
                    .padding(14)
            }
        }
    }

    private var focusGuideOverlay: some View {
        GeometryReader { proxy in
            let layout = state.lyricsConfiguration.layout
            let offset = layout.focusOffset.isFinite ? layout.focusOffset : LyricsConfiguration.Layout().focusOffset
            // Both the Metal stage and plain surface use this logical (unscaled) viewport.
            let guideY = state.lyricsConfiguration.resolvedFocusLineY(for: proxy.size.height)
            let isOnscreen = (0...Double(proxy.size.height)).contains(guideY)
            let preferredLabelY = guideY > 36 ? guideY - 16 : guideY + 16
            let labelY = min(max(16, proxy.size.height - 16), max(16, preferredLabelY))
            let anchorText: String = {
                switch layout.focusAnchor {
                case .top: return String(localized: "顶部对齐")
                case .center: return String(localized: "居中对齐")
                case .bottom: return String(localized: "底部对齐")
                }
            }()
            let offsetLabel = abs(offset) >= 0.5
                ? " (\(offset.formatted(.number.sign(strategy: .always()).precision(.fractionLength(0)))) pt)"
                : ""
            let isLight = stageColorScheme == .light
            let lineColor = isLight ? Color.black.opacity(0.62) : Color.white.opacity(0.78)
            let pillFill = isLight ? Color.black.opacity(0.76) : Color.black.opacity(0.56)

            ZStack(alignment: .topLeading) {
                if isOnscreen {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: guideY))
                        path.addLine(to: CGPoint(x: proxy.size.width, y: guideY))
                    }
                    .stroke(lineColor, style: StrokeStyle(lineWidth: 1.25, dash: [6, 5]))
                }

                HStack(spacing: 4) {
                    if !isOnscreen {
                        Image(systemName: guideY < 0 ? "arrow.up" : "arrow.down")
                    }
                    Text("焦点线 \(anchorText)\(offsetLabel)")
                }
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(pillFill, in: Capsule())
                .position(
                    x: proxy.size.width - 96,
                    y: labelY
                )
            }
        }
        .opacity(state.isFocusGuideVisible ? 1 : 0)
        .animation(
            state.isFocusGuideVisible
                ? .easeOut(duration: 0.18)
                : .easeInOut(duration: 0.35),
            value: state.isFocusGuideVisible
        )
        .allowsHitTesting(false)
    }

    /// Lyrics over a plain colour, exercising the standalone `LyricsView` path.
    private var lyricsCanvas: some View {
        state.lyricsPlayer(configuration: state.stageLyricsConfiguration(light: state.stageBackdrop == .light))
            .rowVisibilityMenu(translationTitle: String(localized: "翻译"), romanizationTitle: String(localized: "音译"))
            .onRowVisibilityChange { visibility in
                state.lyricsConfiguration.content.showsTranslation = visibility.showsTranslation
                state.lyricsConfiguration.content.showsRomanization = visibility.showsRomanization
            }
            .onLineTap { event in
                state.seek(to: event.seekTime, motion: .cascade, playAfter: state.audioEngine.isPlaying)
            }
            .onOutroStateChange { outroState in
                state.activeOutroState = outroState
            }
    }

    @ViewBuilder
    private var stageBackdropView: some View {
        switch state.stageBackdrop {
        case .fluid:
            LiveFluidBackdropLeaf(
                artwork: state.artworkImage,
                configuration: state.backdropConfiguration,
                audioEngine: state.audioEngine
            )
        case .dark:
            Color(red: 0.08, green: 0.09, blue: 0.12)
        case .light:
            Color(red: 0.96, green: 0.96, blue: 0.97)
        }
    }

    private var stageColorScheme: ColorScheme {
        switch state.stageBackdrop {
        case .fluid, .dark: return .dark
        case .light: return .light
        }
    }
}

@MainActor
extension PlaygroundState {
    func stageLyricsConfiguration(light: Bool) -> LyricsConfiguration {
        var config = lyricsConfiguration
        if config.appearance.palette == nil {
            config.appearance.palette = light ? .light : .dark
        }
        return config
    }

    /// Backdrop and lyrics on one Metal canvas.
    func fluidLyricsStage(lyricsFrame: CGRect? = nil) -> MelismaStage {
        let engine = audioEngine
        return MelismaStage(
            controller: lyricsController,
            configuration: stageLyricsConfiguration(light: false),
            stageConfiguration: MelismaStageConfiguration(
                backdrop: backdropConfiguration,
                backdropFrameStride: stageBackdropStride,
                isPlaying: stageIsPlaying,
                lyricsFrame: lyricsFrame
            ),
            artwork: artworkImage,
            audioEnergyProvider: { engine.currentEnergy() }
        )
        .rowVisibilityMenu(translationTitle: "翻译", romanizationTitle: "音译")
        .onRowVisibilityChange { visibility in
            self.lyricsConfiguration.content.showsTranslation = visibility.showsTranslation
            self.lyricsConfiguration.content.showsRomanization = visibility.showsRomanization
        }
        .onLineTap { event in
            self.seek(to: event.seekTime, motion: .cascade, playAfter: engine.isPlaying)
        }
        .onOutroStateChange { outroState in
            self.activeOutroState = outroState
        }
        .onFrame { frame in
            guard self.showsPerformanceHUD else { return }
            self.performanceStore.record(frame)
        }
    }
}
