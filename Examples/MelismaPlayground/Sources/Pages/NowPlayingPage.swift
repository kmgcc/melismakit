import MelismaBackground
import MelismaControls
import MelismaKit
import SwiftUI
import UniformTypeIdentifiers

/// Full-featured integrated player mockup combining `MelismaBackground`, `MelismaKit`,
/// `MelismaControls`, and `MelismaFormats` using exclusively public APIs.
struct NowPlayingPage: View {
    @ObservedObject var state: PlaygroundState
    @ObservedObject var audioEngine: PlaygroundAudioEngine

    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0
    @State private var showFolderImporter = false
    @State private var showLyricImporter = false
    @State private var showAudioImporter = false
    @State private var showArtworkImporter = false

    var body: some View {
        ZStack {
            MelismaBackdropView(
                artwork: state.artworkImage,
                configuration: state.backdropConfiguration,
                audioEnergy: audioEngine.audioEnergy,
                isPlaying: audioEngine.isPlaying
            )
            .ignoresSafeArea()

            GeometryReader { proxy in
                let wide = proxy.size.width >= 820
                if wide {
                    HStack(spacing: 36) {
                        leftDeckColumn
                            .frame(width: min(360, proxy.size.width * 0.38))
                        lyricsColumn
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(32)
                } else {
                    VStack(spacing: 16) {
                        compactHeader
                        lyricsColumn
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        compactDeckFooter
                    }
                    .padding(18)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .sheet(
            isPresented: Binding(
                get: { state.longPressedLyricText != nil },
                set: { if !$0 { state.longPressedLyricText = nil } }
            )
        ) {
            VStack(spacing: 16) {
                Text("歌词卡片分享预览")
                    .font(.headline)
                Text(state.longPressedLyricText ?? "")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(20)
                    .frame(maxWidth: .infinity)
                    .background(Color.primary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Button("完成") { state.longPressedLyricText = nil }
                    .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .frame(minWidth: 320)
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

    // MARK: - Wide Layout Columns

    private var leftDeckColumn: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 8)

            artworkCard(size: 270)

            VStack(spacing: 4) {
                Menu {
                    if !state.loadedSongFolders.isEmpty {
                        Section("测试文件夹（\(state.loadedSongFolders.count) 首）") {
                            ForEach(Array(state.loadedSongFolders.enumerated()), id: \.element.id) { idx, item in
                                Button("\(idx + 1). \(item.displayTitle)") {
                                    state.selectSongFolderItem(item)
                                }
                            }
                        }
                    }
                    Section("内置样例") {
                        ForEach(PlaygroundLyricSample.all) { sample in
                            Button("[\(sample.category)] \(sample.title)") {
                                state.selectSample(sample)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(state.currentDocumentTitle)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
                .buttonStyle(.plain)

                Text(state.currentDocumentSubtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }

            progressScrubber

            TransportControls(
                isPlaying: audioEngine.isPlaying,
                canSkipPrevious: true,
                canSkipNext: true,
                configuration: ControlConfiguration(
                    metrics: .large,
                    style: ControlStyle(tintColor: .white(1, alpha: 0.96))
                ),
                onPrevious: { state.switchActiveTrack(offset: -1) },
                onPlayPause: { audioEngine.togglePlayPause() },
                onNext: { state.switchActiveTrack(offset: 1) }
            )

            FlowLayout(spacing: 8, lineSpacing: 6) {
                Button("歌曲文件夹", systemImage: "folder") { showFolderImporter = true }
                Button("歌词", systemImage: "doc.text") { showLyricImporter = true }
                Button("音频", systemImage: "waveform") { showAudioImporter = true }
                Button("封面", systemImage: "photo") { showArtworkImporter = true }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(.white)

            Spacer(minLength: 8)
        }
    }

    private var effectiveNowPlayingLyricsConfiguration: LyricsConfiguration {
        var config = state.lyricsConfiguration
        if config.appearance.palette == nil {
            config.appearance.palette = .dark
        }
        return config
    }

    private var lyricsColumn: some View {
        ZStack {
            LyricsPlayer(
                controller: state.lyricsController,
                configuration: effectiveNowPlayingLyricsConfiguration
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

            if state.activeOutroState.visibility == .hidden {
                VStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.65))
                    Text("纯音乐尾奏")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                    Text("上滑可重新浏览歌词")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.5))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .background(.ultraThinMaterial, in: Capsule())
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: state.activeOutroState.visibility)
    }

    // MARK: - Compact Layout

    private var compactHeader: some View {
        HStack(spacing: 12) {
            artworkCard(size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.currentDocumentTitle)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(audioEngine.loadedAudioName ?? state.selectedSample?.category ?? "MelismaKit 1.0")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer()
            Menu {
                Button("导入测试歌曲文件夹…", systemImage: "folder") { showFolderImporter = true }
                Divider()
                Button("导入歌词", systemImage: "doc.text") { showLyricImporter = true }
                Button("导入音频", systemImage: "waveform") { showAudioImporter = true }
                Button("导入封面", systemImage: "photo") { showArtworkImporter = true }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
    }

    private var compactDeckFooter: some View {
        VStack(spacing: 10) {
            progressScrubber
            TransportControls(
                isPlaying: audioEngine.isPlaying,
                configuration: ControlConfiguration(
                    metrics: .regular,
                    style: ControlStyle(tintColor: .white(1, alpha: 0.96))
                ),
                onPrevious: { state.switchActiveTrack(offset: -1) },
                onPlayPause: { audioEngine.togglePlayPause() },
                onNext: { state.switchActiveTrack(offset: 1) }
            )
        }
        .padding(.bottom, 6)
    }

    // MARK: - Shared Pieces

    @ViewBuilder
    private func artworkCard(size: CGFloat) -> some View {
        Group {
            if let cgImage = state.artworkImage {
                Image(decorative: cgImage, scale: 1.0)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [.indigo, .purple, .pink],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size > 100 ? 18 : 10, style: .continuous))
        .shadow(color: .black.opacity(0.32), radius: size > 100 ? 24 : 8, y: size > 100 ? 12 : 4)
    }

    private var progressScrubber: some View {
        VStack(spacing: 4) {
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
            .tint(.white)

            HStack {
                Text(formatTime(isScrubbing ? scrubTime : audioEngine.currentTime))
                Spacer()
                Text(formatTime(audioEngine.duration))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.68))
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}
