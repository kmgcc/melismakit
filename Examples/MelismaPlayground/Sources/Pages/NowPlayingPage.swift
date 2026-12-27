import MelismaBackground
import MelismaControls
import MelismaKit
import MelismaStage
import SwiftUI
import UniformTypeIdentifiers

/// Full-featured integrated player mockup combining `MelismaBackground`, `MelismaKit`,
/// `MelismaControls`, and `MelismaFormats` using exclusively public APIs.
struct NowPlayingPage: View {
    @Bindable var state: PlaygroundState

    #if os(iOS)
    @State private var showSettings = false
    @State private var showCodeSheet = false
    #endif
    @State private var showFolderImporter = false
    @State private var showLyricImporter = false
    @State private var showAudioImporter = false
    @State private var showArtworkImporter = false

    var body: some View {
        GeometryReader { proxy in
            #if os(iOS)
            let short = proxy.size.height < 560 && proxy.size.width > proxy.size.height
            let wide = proxy.size.width >= 820 && proxy.size.height >= 680
            #else
            let short = false
            let wide = proxy.size.width >= 820
            #endif
            if short {
                HStack(spacing: 18) {
                    VStack(spacing: 12) {
                        compactHeader
                        compactDeckFooter
                    }.frame(width: min(proxy.size.width * 0.43, 320))
                    lyricsColumn.frame(maxWidth: .infinity, maxHeight: .infinity)
                }.padding(12)
            } else if wide {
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
        .backgroundPreferenceValue(LyricsColumnBounds.self) { anchor in
            GeometryReader { canvas in
                if let anchor {
                    state.fluidLyricsStage(lyricsFrame: canvas[anchor])
                        .onLongPress { event in
                            state.longPressedLyricText = event.group.main.text
                        }
                }
            }
            #if os(iOS)
            // Resolve the lyric anchor in the expanded canvas, leaving the
            // controls and the touch viewport inside the safe area.
            .ignoresSafeArea(.container, edges: .all)
            #endif
        }
        #if os(iOS)
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                LyricsInspectorView(state: state, showCodeSheet: $showCodeSheet)
                    .navigationTitle("歌词设置")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showSettings = false }
                        }
                    }
                    .sheet(isPresented: $showCodeSheet) {
                        SwiftCodeExportSheet(configuration: state.lyricsConfiguration)
                    }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        #endif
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
                            Button("[\(sample.localizedCategory)] \(sample.localizedTitle)") {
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

            LiveNowPlayingDeckControls(
                state: state,
                audioEngine: state.audioEngine,
                metrics: .large
            )

            #if os(iOS)
            HStack(spacing: 12) {
                settingsButton
                Button("完整 Playground", systemImage: "square.grid.2x2") { state.selectedPage = .lyrics }
            }
            .buttonStyle(.bordered)
            .tint(.white)
            #endif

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

    // SwiftUI lays out both deck variants. Pass the actual lyric column
    // to the single Metal canvas behind the controls, without a second clock.
    private struct LyricsColumnBounds: PreferenceKey {
        static var defaultValue: Anchor<CGRect>? { nil }
        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
            value = nextValue() ?? value
        }
    }

    private var lyricsColumn: some View {
        ZStack {
            Color.clear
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
        .allowsHitTesting(false)
        .anchorPreference(key: LyricsColumnBounds.self, value: .bounds) { $0 }
        .animation(.easeInOut(duration: 0.35), value: state.activeOutroState.visibility)
    }

    // MARK: - Compact Layout

    #if os(iOS)
    private var settingsButton: some View {
        Button("歌词设置", systemImage: "slider.horizontal.3") {
            showSettings = true
        }
        .accessibilityIdentifier("lyrics-settings")
    }
    #endif

    private var compactHeader: some View {
        HStack(spacing: 12) {
            artworkCard(size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.currentDocumentTitle)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(state.currentDocumentSubtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            #if os(iOS)
            settingsButton.labelStyle(.iconOnly)
                .foregroundStyle(.white)
                .frame(minWidth: 44, minHeight: 44)
            #endif
            Menu {
                #if os(iOS)
                Button("完整 Playground", systemImage: "square.grid.2x2") { state.selectedPage = .lyrics }
                if !state.loadedSongFolders.isEmpty {
                    Section("歌曲") {
                        ForEach(state.loadedSongFolders) { item in
                            Button(item.displayTitle) { state.selectSongFolderItem(item) }
                        }
                    }
                }
                #endif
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
        LiveNowPlayingDeckControls(
            state: state,
            audioEngine: state.audioEngine,
            metrics: .regular
        )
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
}
