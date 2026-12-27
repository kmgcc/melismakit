import MelismaBackground
import SwiftUI
import UniformTypeIdentifiers

struct BackgroundPreviewOptions: Equatable {
    var manualEnergy = BackdropAudioEnergy(bass: 0.35, lowMid: 0.25, midHigh: 0.20, presence: 0.15)
    var useSimulatedBeat = true
}

struct BackgroundPage: View {
    @Bindable var state: PlaygroundState
    @Binding var options: BackgroundPreviewOptions

    // The standalone MTKView needs a frame rate rather than a stage stride.
    private var previewConfiguration: BackdropConfiguration {
        var config = state.backdropConfiguration
        #if os(macOS)
        let native = NSScreen.main?.maximumFramesPerSecond ?? 60
        #else
        let native = UIScreen.main.maximumFramesPerSecond
        #endif
        let cap = state.lyricsConfiguration.performance.fpsCap
        let fps = cap > 0 ? min(native, cap) : native
        config.preferredFramesPerSecond = fps / max(1, state.stageBackdropStride)
        return config
    }

    var body: some View {
        VStack(spacing: 0) {
            LiveFluidBackdropLeaf(
                artwork: state.artworkImage,
                configuration: previewConfiguration,
                audioEngine: state.audioEngine,
                useSimulatedBeat: options.useSimulatedBeat,
                manualEnergy: options.manualEnergy
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            LiveTransportFooter(state: state, audioEngine: state.audioEngine, showsLyricsFollow: false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct BackgroundInspectorView: View {
    @Bindable var state: PlaygroundState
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
                        state.stageBackdropStride = 2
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
                                Button(preset.localizedTitle) {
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

                    CapsulePickerRow(
                        title: "背景帧率",
                        options: [1, 2],
                        selection: $state.stageBackdropStride,
                        info: "同步时每帧更新背景，半速时每两帧更新一次，降低 GPU 开销。不会改变流动速度、歌词或音频播放速度。"
                    ) { $0 == 1 ? String(localized: "同步") : String(localized: "半速") }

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
                            state.backdropConfiguration.audioReactivity = BackdropConfiguration.standard.audioReactivity
                            state.backdropConfiguration.audioResponse = .init()
                            options.useSimulatedBeat = true
                            options.manualEnergy = BackdropAudioEnergy(bass: 0.35, lowMid: 0.25, midHigh: 0.20, presence: 0.15)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.mini)
                    }

                    floatSnapSlider("音频响应强度", value: $state.backdropConfiguration.audioReactivity, defaultValue: BackdropConfiguration.standard.audioReactivity, range: 0.0...2.0, info: "控制音乐鼓点驱动背景呼吸缩放、对比度与饱和度起伏的幅度。")
                    let defaults = BackdropConfiguration.standard.audioResponse
                    floatSnapSlider("低频门槛", value: $state.backdropConfiguration.audioResponse.threshold, defaultValue: defaults.threshold, range: 0...0.8, info: "提高门槛可过滤弱低音。超过门槛后平滑增强，强拍仍可达到满幅。")
                    floatSnapSlider("中低频混入", value: $state.backdropConfiguration.audioResponse.lowMidMix, defaultValue: defaults.lowMidMix, range: 0...1, info: "0 只跟随低频缩放。调高后更多跟随中低频，也更容易受到人声影响。")
                    floatSnapSlider("呼吸缩放幅度", value: $state.backdropConfiguration.audioResponse.zoom, defaultValue: defaults.zoom, range: 0...0.4, info: "响应强度为 1 时，0.12 表示最强拍放大 12%。设为 0 可关闭缩放。")
                    floatSnapSlider("低频回落（秒）", value: $state.backdropConfiguration.audioResponse.decay, defaultValue: defaults.decay, range: 0.15...1.5, info: "低频峰值的衰减时间常数。调大后回落更舒缓，不影响起拍。")
                    floatSnapSlider("中高频染色", value: $state.backdropConfiguration.audioResponse.colorResponse, defaultValue: defaults.colorResponse, range: 0...1, info: "中高频对饱和度的影响。设为 0 可关闭人声引起的色彩起伏。")

                    HStack {
                        Text("自动输入（音频或模拟节拍）")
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

    private func floatSnapSlider(_ title: LocalizedStringKey, value: Binding<Float>, defaultValue: Float, range: ClosedRange<Float>, info: LocalizedStringKey? = nil) -> some View {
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
