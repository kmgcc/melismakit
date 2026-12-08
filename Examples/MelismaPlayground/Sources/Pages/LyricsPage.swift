import MelismaBackground
import MelismaControls
import MelismaKit
import MelismaStage
import SwiftUI
import UniformTypeIdentifiers

struct LyricsPage: View {
    @ObservedObject var state: PlaygroundState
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
            LiveLyricsTransportFooter(state: state, audioEngine: state.audioEngine)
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
                                    Text("[\(sample.category)] \(sample.title)")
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
                    Text(preset.rawValue).tag(preset)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)

            CapsuleSegmentedPicker(
                options: Array(StageBackdropMode.allCases),
                selection: $state.stageBackdrop
            ) { $0.rawValue }

            if state.stageBackdrop == .fluid {
                Picker("背景帧率", selection: $state.stageBackdropStride) {
                    Text("同步").tag(1)
                    Text("半速").tag(2)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
            }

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

    private var effectiveStageLyricsConfiguration: LyricsConfiguration {
        var config = state.lyricsConfiguration
        if config.appearance.palette == nil {
            config.appearance.palette = (state.stageBackdrop == .light) ? .light : .dark
        }
        return config
    }

    private var stageArea: some View {
        ViewportSimulatorContainer(preset: viewportPreset, customSize: $customViewportSize) {
            ZStack {
                if state.stageBackdrop == .fluid {
                    stageCanvas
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
            let pos = (layout.focusPosition?.isFinite == true)
                ? min(1, max(0, layout.focusPosition!))
                : 0.32
            let offset = layout.focusOffset.isFinite ? layout.focusOffset : 0
            // Matches `LyricsView.swift` focus origin: `bounds.height * focusPosition - focusOffset`
            let rawY = Double(proxy.size.height) * pos - offset
            let clampedY = min(Double(proxy.size.height) - 1, max(1, rawY))
            let anchorText: String = {
                switch layout.focusAnchor {
                case .top: return "顶部对齐"
                case .center: return "居中对齐"
                case .bottom: return "底部对齐"
                }
            }()
            let offsetLabel = abs(offset) >= 0.5
                ? " (\(offset > 0 ? "+" : "")\(Int(offset.rounded())) pt)"
                : ""
            let isLight = stageColorScheme == .light
            let lineColor = isLight ? Color.black.opacity(0.62) : Color.white.opacity(0.78)
            let pillFill = isLight ? Color.black.opacity(0.76) : Color.black.opacity(0.56)

            ZStack(alignment: .topLeading) {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: clampedY))
                    path.addLine(to: CGPoint(x: proxy.size.width, y: clampedY))
                }
                .stroke(
                    lineColor,
                    style: StrokeStyle(lineWidth: 1.25, dash: [6, 5])
                )

                Text("焦点线 \(anchorText)\(offsetLabel)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(pillFill, in: Capsule())
                    .position(
                        x: proxy.size.width - 96,
                        y: clampedY > 36 ? clampedY - 16 : clampedY + 16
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

    /// Backdrop and lyrics on one Metal canvas.
    private var stageCanvas: some View {
        let engine = state.audioEngine
        return MelismaStage(
            controller: state.lyricsController,
            configuration: effectiveStageLyricsConfiguration,
            stageConfiguration: MelismaStageConfiguration(
                backdrop: state.backdropConfiguration,
                backdropFrameStride: state.stageBackdropStride,
                isPlaying: engine.isPlaying
            ),
            artwork: state.artworkImage,
            audioEnergyProvider: { engine.energyBox.load() }
        )
        .rowVisibilityMenu(translationTitle: "翻译", romanizationTitle: "音译")
        .onRowVisibilityChange { visibility in
            state.lyricsConfiguration.content.showsTranslation = visibility.showsTranslation
            state.lyricsConfiguration.content.showsRomanization = visibility.showsRomanization
        }
        .onLineTap { event in
            state.seek(to: event.seekTime, motion: .cascade, playAfter: engine.isPlaying)
        }
        .onOutroStateChange { outroState in
            state.activeOutroState = outroState
        }
        .onFrame { frame in
            guard state.showsPerformanceHUD else { return }
            state.performanceStore.record(frame)
        }
    }

    /// Lyrics over a plain colour, exercising the standalone `LyricsView` path.
    private var lyricsCanvas: some View {
        state.lyricsPlayer(configuration: effectiveStageLyricsConfiguration)
            .rowVisibilityMenu(translationTitle: "翻译", romanizationTitle: "音译")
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
