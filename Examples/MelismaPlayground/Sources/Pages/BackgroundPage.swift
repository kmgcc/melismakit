import MelismaBackground
import SwiftUI
import UniformTypeIdentifiers

struct BackgroundPage: View {
    @ObservedObject var state: PlaygroundState

    @State private var manualEnergy = BackdropAudioEnergy(bass: 0.35, lowMid: 0.25, midHigh: 0.20, presence: 0.15)
    @State private var useSimulatedBeat = true
    @State private var isPlaying = true
    @State private var showArtworkImporter = false
    @State private var showInspector = true

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LiveFluidBackdropLeaf(
                artwork: state.artworkImage,
                configuration: state.backdropConfiguration,
                audioEngine: state.audioEngine,
                overrideIsPlaying: isPlaying,
                useSimulatedBeat: useSimulatedBeat,
                manualEnergy: manualEnergy
            )

            VStack(alignment: .leading, spacing: 6) {
                Text("丝绸流体背景预览")
                    .font(.title.bold())
                    .foregroundStyle(.white)
                Text("用于验证高饱和、暗色低对比、柔粉与纯白封面下的层次与文字可读性。")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.8))
            }
            .padding(28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .inspector(isPresented: $showInspector) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Backdrop 参数")
                            .font(.headline)
                        Spacer()
                        Button("恢复 .standard") {
                            state.backdropConfiguration = .standard
                        }
                        .controlSize(.small)
                    }

                    HStack(spacing: 10) {
                        if let cgImage = state.artworkImage {
                            Image(decorative: cgImage, scale: 1.0)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 52, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                                )
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当前封面")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(state.artworkSourceLabel)
                                .font(.caption.weight(.semibold))
                                .lineLimit(2)
                        }
                        Spacer()
                    }
                    .padding(8)
                    .background(Color.primary.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    if !state.loadedSongFolders.isEmpty {
                        HStack(spacing: 6) {
                            Button {
                                state.switchActiveTrack(offset: -1)
                            } label: {
                                Image(systemName: "chevron.left")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Menu {
                                ForEach(Array(state.loadedSongFolders.enumerated()), id: \.element.id) { idx, item in
                                    Button("\(idx + 1). \(item.displayTitle)") {
                                        state.selectSongFolderItem(item)
                                    }
                                }
                            } label: {
                                Label("测试歌曲（\(state.loadedSongFolders.count) 首）", systemImage: "photo.stack")
                                    .frame(maxWidth: .infinity)
                            }
                            .controlSize(.small)

                            Button {
                                state.switchActiveTrack(offset: 1)
                            } label: {
                                Image(systemName: "chevron.right")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("合成封面预设")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                            ForEach(PlaygroundArtworkPreset.allCases) { preset in
                                Button(preset.rawValue) {
                                    state.selectArtworkPreset(preset)
                                }
                                .buttonStyle(.bordered)
                                .tint(state.selectedArtworkPreset == preset ? .accentColor : .secondary)
                                .controlSize(.small)
                            }
                        }
                        Button("导入本地封面图片…", systemImage: "photo") {
                            showArtworkImporter = true
                        }
                        .controlSize(.small)
                    }

                    Divider()

                    HStack {
                        Text("播放态驱动 (isPlaying)")
                            .font(.caption)
                        Spacer()
                        Toggle("", isOn: $isPlaying)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                    HStack {
                        Text("空闲暂停渲染 (pauseWhenIdle)")
                            .font(.caption)
                        Spacer()
                        Toggle("", isOn: $state.backdropConfiguration.pauseWhenIdle)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }

                    Divider()

                    HStack {
                        Text("色彩与流动参数")
                            .font(.subheadline.bold())
                        Spacer()
                        Button("恢复默认") {
                            state.backdropConfiguration = .standard
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.mini)
                        .tint(state.backdropConfiguration != .standard ? .accentColor : .secondary)
                        .disabled(state.backdropConfiguration == .standard)
                    }

                    floatSnapSlider("亮度", value: $state.backdropConfiguration.brightness, defaultValue: BackdropConfiguration.standard.brightness, range: 0.2...1.8)
                    floatSnapSlider("饱和度", value: $state.backdropConfiguration.saturation, defaultValue: BackdropConfiguration.standard.saturation, range: 0.4...2.6)
                    floatSnapSlider("压暗", value: $state.backdropConfiguration.dimAmount, defaultValue: BackdropConfiguration.standard.dimAmount, range: 0.0...0.85)
                    floatSnapSlider("暗部雾感提亮", value: $state.backdropConfiguration.shadowLift, defaultValue: BackdropConfiguration.standard.shadowLift, range: 0.0...0.35)
                    floatSnapSlider("模糊倍率", value: $state.backdropConfiguration.blurScale, defaultValue: BackdropConfiguration.standard.blurScale, range: 0.25...2.0)
                    floatSnapSlider("虚实折皱", value: $state.backdropConfiguration.foldIntensity, defaultValue: BackdropConfiguration.standard.foldIntensity, range: 0.0...1.0)
                    floatSnapSlider("流动速度", value: $state.backdropConfiguration.flowSpeed, defaultValue: BackdropConfiguration.standard.flowSpeed, range: 0.0...2.5)
                    floatSnapSlider("音频响应", value: $state.backdropConfiguration.audioReactivity, defaultValue: BackdropConfiguration.standard.audioReactivity, range: 0.0...1.5)

                    Divider()

                    HStack {
                        Text("音频能量输入")
                            .font(.subheadline.bold())
                        Spacer()
                        Button("恢复默认") {
                            useSimulatedBeat = true
                            manualEnergy = BackdropAudioEnergy(bass: 0.35, lowMid: 0.25, midHigh: 0.20, presence: 0.15)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.mini)
                    }

                    HStack {
                        Text("实时 / 模拟节拍能量")
                            .font(.caption)
                        Spacer()
                        Toggle("", isOn: $useSimulatedBeat)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .onChange(of: useSimulatedBeat) { _, newValue in
                                state.audioEngine.simulateBeat = newValue
                            }
                    }

                    if !useSimulatedBeat {
                        floatSnapSlider("Bass", value: $manualEnergy.bass, defaultValue: 0.35, range: 0...1)
                        floatSnapSlider("LowMid", value: $manualEnergy.lowMid, defaultValue: 0.25, range: 0...1)
                        floatSnapSlider("MidHigh", value: $manualEnergy.midHigh, defaultValue: 0.20, range: 0...1)
                        floatSnapSlider("Presence", value: $manualEnergy.presence, defaultValue: 0.15, range: 0...1)
                    }
                }
                .padding(14)
            }
            .inspectorColumnWidth(min: 330, ideal: 368, max: 440)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showInspector.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .help(showInspector ? "隐藏参数面板" : "显示参数面板")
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

    private func floatSnapSlider(_ title: String, value: Binding<Float>, defaultValue: Float, range: ClosedRange<Float>) -> some View {
        SnapSliderRow(
            title: title,
            value: Binding(
                get: { Double(value.wrappedValue) },
                set: { value.wrappedValue = Float($0) }
            ),
            range: Double(range.lowerBound)...Double(range.upperBound),
            defaultValue: Double(defaultValue),
            step: 0.01,
            fractionDigits: 2
        )
    }
}
