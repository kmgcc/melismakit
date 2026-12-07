import MelismaBackground
import MelismaControls
import MelismaKit
import SwiftUI
import UniformTypeIdentifiers

struct LyricsPage: View {
    @ObservedObject var state: PlaygroundState
    @ObservedObject var audioEngine: PlaygroundAudioEngine

    @State private var viewportPreset: PlaygroundViewportPreset = .actual
    @State private var showInspector = true
    @State private var showInspectorSheet = false
    @State private var showCodeSheet = false
    @State private var showOutroBar = false
    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0
    @State private var customMediaDuration: Double = 70
    @State private var mediaDurationEnabled = true

    @State private var showFolderImporter = false
    @State private var showLyricImporter = false
    @State private var showAudioImporter = false
    @State private var showArtworkImporter = false

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    private var isCompactLayout: Bool {
        #if os(iOS)
        return horizontalSizeClass == .compact
        #else
        return false
        #endif
    }

    private var shouldShowOutroControls: Bool {
        showOutroBar || (state.selectedSample?.isOutroSample == true) || state.activeOutroState.outroRange != nil
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                topToolbar
                Divider()
                stageArea
                if shouldShowOutroControls {
                    Divider()
                    outroQuickJumpBar
                }
                Divider()
                transportFooter
            }

            if !isCompactLayout && showInspector {
                Divider()
                LyricsInspectorView(state: state, showCodeSheet: $showCodeSheet)
                    .frame(width: 348)
                    .background(inspectorBackground)
            }
        }
        .onAppear {
            syncMediaDurationControl()
        }
        .onChange(of: state.selectedSampleID) { _, _ in
            syncMediaDurationControl()
        }
        .onChange(of: state.selectedSongFolderID) { _, _ in
            syncMediaDurationControl()
        }
        .sheet(isPresented: $showInspectorSheet) {
            NavigationStack {
                LyricsInspectorView(state: state, showCodeSheet: $showCodeSheet)
                    .navigationTitle("歌词参数")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showInspectorSheet = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showCodeSheet) {
            SwiftCodeExportSheet(configuration: state.lyricsConfiguration)
        }
        .sheet(
            isPresented: Binding(
                get: { state.longPressedLyricText != nil },
                set: { if !$0 { state.longPressedLyricText = nil } }
            )
        ) {
            longPressPreviewSheet
        }
        .fileImporter(
            isPresented: $showFolderImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                state.importSongFolder(from: url)
                syncMediaDurationControl()
            }
        }
        .fileImporter(
            isPresented: $showLyricImporter,
            allowedContentTypes: [.plainText, .xml, .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                state.importLyricFile(from: url)
                syncMediaDurationControl()
            }
        }
        .fileImporter(
            isPresented: $showAudioImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                state.importAudioFile(from: url)
                syncMediaDurationControl()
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
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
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
                    if let cgImage = state.artworkImage {
                    Image(decorative: cgImage, scale: 1.0)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 24, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }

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

                if let cgImage = state.artworkImage {
                    Image(decorative: cgImage, scale: 1.0)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 24, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }

                if !state.loadedSongFolders.isEmpty {
                    Button {
                        state.switchActiveTrack(offset: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .controlSize(.small)
                    .help("下一首测试歌曲")
                }

                Picker("视口", selection: $viewportPreset) {
                    ForEach(PlaygroundViewportPreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)

                Picker("底图", selection: $state.stageBackdrop) {
                    ForEach(StageBackdropMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 210)
                .controlSize(.small)

                Menu {
                    Button("导入测试歌曲文件夹…", systemImage: "folder.badge.plus") {
                        showFolderImporter = true
                    }
                    if let cgImage = state.artworkImage {
                    Image(decorative: cgImage, scale: 1.0)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 24, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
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
                    if audioEngine.loadedAudioName != nil {
                        Divider()
                        Button("卸载音频（改用合成时钟）", role: .destructive) {
                            audioEngine.clearAudio()
                        }
                    }
                } label: {
                    Label("导入", systemImage: "square.and.arrow.down")
                }
                .controlSize(.small)

                Toggle("尾奏调试条", isOn: $showOutroBar)
                    .toggleStyle(.button)
                    .controlSize(.small)

                Button {
                    if isCompactLayout {
                        showInspectorSheet = true
                    } else {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showInspector.toggle()
                        }
                    }
                } label: {
                    Label("参数面板", systemImage: "slider.horizontal.3")
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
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
        ViewportSimulatorContainer(preset: viewportPreset) {
            ZStack {
                stageBackdropView

                LyricsPlayer(
                    controller: state.lyricsController,
                    configuration: effectiveStageLyricsConfiguration
                )
                .onLineTap { event in
                    state.seek(to: event.seekTime, motion: .cascade, playAfter: audioEngine.isPlaying)
                }
                .onLongPress { event in
                    state.longPressedLyricText = event.group.main.text
                }
                .onOutroStateChange { outroState in
                    state.activeOutroState = outroState
                }
            }
            .environment(\.colorScheme, stageColorScheme)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var stageBackdropView: some View {
        switch state.stageBackdrop {
        case .fluid:
            MelismaBackdropView(
                artwork: state.artworkImage,
                configuration: state.backdropConfiguration,
                audioEnergy: audioEngine.audioEnergy,
                isPlaying: audioEngine.isPlaying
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

    // MARK: - Outro Quick Jump & Dynamic Media Duration Bar

    private var outroQuickJumpBar: some View {
        let reliableEnd = state.currentDocument?.reliableLyricEndTime
        let lastKnown = state.currentDocument?.lastKnownLyricTime
        let outro = state.activeOutroState
        let hideDelay = state.lyricsConfiguration.behavior.outro.hideDelay

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Text("尾奏验证")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if let anchor = reliableEnd ?? lastKnown {
                    Button("末句前 5s") {
                        state.seek(to: max(0, anchor - 5), motion: .immediate)
                    }
                    Button("末句结束") {
                        state.seek(to: anchor, motion: .immediate)
                    }
                    Button("淡出起点") {
                        state.seek(to: anchor + hideDelay, motion: .immediate)
                    }
                    Button("尾奏中段") {
                        let target = min(max(anchor + hideDelay + 4, (anchor + audioEngine.duration) * 0.5), audioEngine.duration - 0.5)
                        state.seek(to: max(0, target), motion: .immediate)
                    }
                }

                Divider().frame(height: 16)

                Toggle("提供 mediaDuration", isOn: $mediaDurationEnabled)
                    .toggleStyle(.checkboxOrSwitch)
                    .controlSize(.mini)
                    .onChange(of: mediaDurationEnabled) { _, enabled in
                        state.updateMediaDurationLive(enabled ? customMediaDuration : nil)
                    }

                if mediaDurationEnabled {
                    HStack(spacing: 6) {
                        Text("\(Int(customMediaDuration))s")
                            .font(.caption.monospacedDigit())
                            .frame(width: 34, alignment: .trailing)
                        Slider(value: $customMediaDuration, in: 10...180, step: 1) { _ in }
                            .frame(width: 110)
                            .onChange(of: customMediaDuration) { _, newValue in
                                state.updateMediaDurationLive(newValue)
                            }
                    }
                }

                Divider().frame(height: 16)

                statusPill(
                    title: "reliableEnd",
                    value: reliableEnd.map { String(format: "%.1fs", $0) } ?? "nil",
                    tint: reliableEnd == nil ? .orange : .green
                )
                statusPill(
                    title: "phase",
                    value: outro.phase.rawValue,
                    tint: outro.phase == .outro ? .purple : .blue
                )
                statusPill(
                    title: "visibility",
                    value: outro.visibility.rawValue,
                    tint: outro.visibility == .hidden ? .pink : .secondary
                )
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .background(Color.primary.opacity(0.03))
    }

    // MARK: - Transport Footer

    private var transportFooter: some View {
        HStack(spacing: 12) {
            PlayPauseButton(
                isPlaying: audioEngine.isPlaying,
                configuration: ControlConfiguration(metrics: .compact),
                action: { audioEngine.togglePlayPause() }
            )

            Text(formatTime(isScrubbing ? scrubTime : audioEngine.currentTime))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)

            Slider(
                value: Binding(
                    get: { isScrubbing ? scrubTime : audioEngine.currentTime },
                    set: { newValue in
                        scrubTime = newValue
                        state.seek(to: newValue, motion: .immediate)
                    }
                ),
                in: 0...max(1, audioEngine.duration),
                onEditingChanged: { editing in
                    isScrubbing = editing
                    if !editing {
                        state.seek(to: scrubTime, motion: .immediate)
                    }
                }
            )

            Text(formatTime(audioEngine.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)

            Menu {
                ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                    Button(String(format: "%.2g×", rate)) {
                        audioEngine.setPlaybackRate(rate)
                    }
                }
            } label: {
                Text(String(format: "%.2g×", audioEngine.playbackRate))
                    .font(.caption.monospacedDigit())
                    .frame(minWidth: 32)
            }
            .controlSize(.small)

            Button("跟随当前") {
                state.lyricsController.followCurrentLyrics()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // MARK: - Helpers

    private var longPressPreviewSheet: some View {
        VStack(spacing: 16) {
            Text("长按歌词事件回调 (onLongPress)")
                .font(.headline)
            Text(state.longPressedLyricText ?? "")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Button("关闭") {
                state.longPressedLyricText = nil
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .frame(minWidth: 340)
    }

    private func statusPill(title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .foregroundStyle(.secondary)
            Text(value)
                .fontWeight(.semibold)
                .foregroundStyle(tint)
        }
        .font(.caption2.monospaced())
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(tint.opacity(0.12))
        .clipShape(Capsule())
    }

    private var inspectorBackground: Color {
        #if os(macOS)
        return Color(nsColor: .windowBackgroundColor)
        #else
        return Color(uiColor: .secondarySystemBackground)
        #endif
    }

    private func syncMediaDurationControl() {
        let dur = state.lyricsController.mediaDuration
        if let dur {
            mediaDurationEnabled = true
            customMediaDuration = min(max(dur, 10), 180)
        } else {
            mediaDurationEnabled = false
            customMediaDuration = min(max(audioEngine.duration, 10), 180)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}

private extension ToggleStyle where Self == SwitchToggleStyle {
    static var checkboxOrSwitch: SwitchToggleStyle { .switch }
}
