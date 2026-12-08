import MelismaBackground
import SwiftUI
import UniformTypeIdentifiers

struct BackgroundPreviewOptions: Equatable {
    var manualEnergy = BackdropAudioEnergy(bass: 0.35, lowMid: 0.25, midHigh: 0.20, presence: 0.15)
    var useSimulatedBeat = true
    var isPlaying = true
}

struct BackgroundPage: View {
    @ObservedObject var state: PlaygroundState
    @Binding var options: BackgroundPreviewOptions

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LiveFluidBackdropLeaf(
                artwork: state.artworkImage,
                configuration: state.backdropConfiguration,
                audioEngine: state.audioEngine,
                overrideIsPlaying: options.isPlaying,
                useSimulatedBeat: options.useSimulatedBeat,
                manualEnergy: options.manualEnergy
            )

            Text("丝绸流体背景")
                .font(.title.bold())
                .foregroundStyle(.white)
                .padding(28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct BackgroundInspectorView: View {
    @ObservedObject var state: PlaygroundState
    @Binding var options: BackgroundPreviewOptions

    @State private var showArtworkImporter = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.accentColor.opacity(0.14))
                        )
                    Text("流体背景参数")
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    Button("恢复默认") {
                        state.backdropConfiguration = .standard
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.mini)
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
                        Text("示例封面预设")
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
                        Text("模拟播放状态")
                            .font(.caption)
                        Spacer()
                        Toggle("", isOn: $options.isPlaying)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                    HStack {
                        HStack(spacing: 4) {
                            Text("空闲时暂停渲染")
                                .font(.caption)
                            ParameterInfoBadge(text: "暂停播放且过渡稳定后，将流体舒展开并停帧以降低 GPU 占用。")
                        }
                        Spacer()
                        Toggle("", isOn: $state.backdropConfiguration.pauseWhenIdle)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }

                    Divider()

                    HStack(spacing: 8) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 24, height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.14))
                            )
                        Text("色彩与流动参数")
                            .font(.system(size: 14, weight: .bold))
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

                    floatSnapSlider("亮度", value: $state.backdropConfiguration.brightness, defaultValue: BackdropConfiguration.standard.brightness, range: 0.2...2.0)
                    floatSnapSlider("饱和度", value: $state.backdropConfiguration.saturation, defaultValue: BackdropConfiguration.standard.saturation, range: 0.2...3.2)
                    floatSnapSlider("背景压暗", value: $state.backdropConfiguration.dimAmount, defaultValue: BackdropConfiguration.standard.dimAmount, range: 0.0...0.85)
                    floatSnapSlider("暗部柔雾提亮", value: $state.backdropConfiguration.shadowLift, defaultValue: BackdropConfiguration.standard.shadowLift, range: 0.0...0.35, info: "为背景暗部叠加轻柔雾白提亮，保持深色封面的通透感与层次。")
                    floatSnapSlider("模糊缩放", value: $state.backdropConfiguration.blurScale, defaultValue: BackdropConfiguration.standard.blurScale, range: 0.25...2.0)
                    floatSnapSlider("流体褶皱", value: $state.backdropConfiguration.foldIntensity, defaultValue: BackdropConfiguration.standard.foldIntensity, range: 0.0...1.0, info: "控制丝绸波纹的明暗聚拢强度；0 为平铺漫散色雾，1 为立体褶皱。")
                    floatSnapSlider("流动速度", value: $state.backdropConfiguration.flowSpeed, defaultValue: BackdropConfiguration.standard.flowSpeed, range: 0.0...3.0)
                    floatSnapSlider("音频响应强度", value: $state.backdropConfiguration.audioReactivity, defaultValue: BackdropConfiguration.standard.audioReactivity, range: 0.0...2.0, info: "控制音乐鼓点驱动背景呼吸缩放、对比度与饱和度起伏的幅度。")

                    Divider()

                    HStack(spacing: 8) {
                        Image(systemName: "waveform")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 24, height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.14))
                            )
                        Text("音频能量输入")
                            .font(.system(size: 14, weight: .bold))
                        Spacer()
                        Button("恢复默认") {
                            options.useSimulatedBeat = true
                            options.manualEnergy = BackdropAudioEnergy(bass: 0.35, lowMid: 0.25, midHigh: 0.20, presence: 0.15)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.mini)
                    }

                    HStack {
                        Text("自动模拟节拍")
                            .font(.caption)
                        Spacer()
                        Toggle("", isOn: $options.useSimulatedBeat)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .onChange(of: options.useSimulatedBeat) { _, newValue in
                                state.audioEngine.simulateBeat = newValue
                            }
                    }

                    if !options.useSimulatedBeat {
                        floatSnapSlider("低频", value: $options.manualEnergy.bass, defaultValue: 0.35, range: 0...1)
                        floatSnapSlider("中低频", value: $options.manualEnergy.lowMid, defaultValue: 0.25, range: 0...1)
                        floatSnapSlider("中高频", value: $options.manualEnergy.midHigh, defaultValue: 0.20, range: 0...1)
                        floatSnapSlider("高频临场", value: $options.manualEnergy.presence, defaultValue: 0.15, range: 0...1)
                    }
                }
                .padding(14)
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

    private func floatSnapSlider(_ title: String, value: Binding<Float>, defaultValue: Float, range: ClosedRange<Float>, info: String? = nil) -> some View {
        SnapSliderRow(
            title: title,
            value: Binding(
                get: { Double(value.wrappedValue) },
                set: { value.wrappedValue = Float($0) }
            ),
            range: Double(range.lowerBound)...Double(range.upperBound),
            defaultValue: Double(defaultValue),
            step: 0.01,
            fractionDigits: 2,
            info: info
        )
    }
}
