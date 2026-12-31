import MelismaBackground
import MelismaControls
import SwiftUI

enum ControlMetricsChoice: String, CaseIterable, Identifiable {
    case compact = "紧凑"
    case regular = "标准"
    case large = "大号"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .compact: return String(localized: "紧凑")
        case .regular: return String(localized: "标准")
        case .large: return String(localized: "大号")
        }
    }

    var metrics: ControlMetrics {
        switch self {
        case .compact: return .compact
        case .regular: return .regular
        case .large: return .large
        }
    }
}

enum ControlTintChoice: String, CaseIterable, Identifiable {
    case primary = "系统主色"
    case pureWhite = "纯白"
    case rose = "玫瑰粉"
    case amber = "暖琥珀"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .primary: return String(localized: "系统主色")
        case .pureWhite: return String(localized: "纯白")
        case .rose: return String(localized: "玫瑰粉")
        case .amber: return String(localized: "暖琥珀")
        }
    }

    var color: ControlColor {
        switch self {
        case .primary: return .primary
        case .pureWhite: return .white(1, alpha: 1)
        case .rose: return .srgb(red: 1.0, green: 0.34, blue: 0.52)
        case .amber: return .srgb(red: 1.0, green: 0.78, blue: 0.28)
        }
    }
}

struct ControlsPreviewOptions: Equatable {
    var playPause = ControlMotionConfiguration.standard.symbolEnter
    var skipRelease = ControlMotionConfiguration.standard.skipRelease
    var skipRelay = ControlMotionConfiguration.standard.skipRelay
    var showsPressHighlight = false
    var showsExternalPressHighlight = false
    var animatesExternalStateChanges = true
    var externalFeedback: ControlFeedbackEvent?
    var isPlaying = false
    var isEnabled = true
    var canSkipPrevious = true
    var canSkipNext = true
    var metricsChoice: ControlMetricsChoice = .large
    var metricsScale: Double = 1.0
    var disabledOpacity: Double = 0.35
    var blendMode: ControlBlendMode = .normal
    var tintChoice: ControlTintChoice = .pureWhite
    var reduceMotion: ControlReduceMotionBehavior = .system
    var backdropMode: StageBackdropMode = .fluid
    var actionLog: [String] = []

    var effectiveConfiguration: ControlConfiguration {
        var config = ControlConfiguration(
            metrics: metricsChoice.metrics.scaled(by: CGFloat(metricsScale)),
            style: ControlStyle(
                tintColor: tintChoice.color,
                disabledColor: nil,
                disabledOpacity: disabledOpacity,
                colorTransitionDuration: 0.35,
                blendMode: blendMode,
                showsPressHighlight: showsPressHighlight
            ),
            motion: .tuned(playPause: playPause, skipRelease: skipRelease, skipRelay: skipRelay)
        )
        config.style.showsExternalPressHighlight = showsExternalPressHighlight
        config.motion.animatesExternalStateChanges = animatesExternalStateChanges
        config.motion.reduceMotionBehavior = reduceMotion
        return config
    }

    mutating func resetDefaults() {
        playPause = ControlMotionConfiguration.standard.symbolEnter
        skipRelease = ControlMotionConfiguration.standard.skipRelease
        skipRelay = ControlMotionConfiguration.standard.skipRelay
        showsPressHighlight = false
        showsExternalPressHighlight = false
        animatesExternalStateChanges = true
        externalFeedback = nil
        isEnabled = true
        canSkipPrevious = true
        canSkipNext = true
        metricsChoice = .large
        metricsScale = 1.0
        disabledOpacity = 0.35
        blendMode = .normal
        tintChoice = .pureWhite
        reduceMotion = .system
        backdropMode = .fluid
    }

    mutating func log(_ entry: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        actionLog.insert("[\(formatter.string(from: Date()))] \(entry)", at: 0)
        if actionLog.count > 20 {
            actionLog.removeLast(actionLog.count - 20)
        }
    }
}

struct ControlsPage: View {
    @Bindable var state: PlaygroundState
    @Binding var options: ControlsPreviewOptions

    var body: some View {
        stage
    }

    private var stage: some View {
        ZStack {
            switch options.backdropMode {
            case .fluid:
                LiveFluidBackdropLeaf(
                    artwork: state.artworkImage,
                    configuration: state.backdropConfiguration,
                    audioEngine: state.audioEngine,
                    overrideIsPlaying: options.isPlaying,
                    useSimulatedBeat: true,
                    manualEnergy: .zero
                )
            case .dark:
                Color(red: 0.08, green: 0.09, blue: 0.12)
            case .light:
                Color(red: 0.95, green: 0.95, blue: 0.97)
            }

            VStack(spacing: 34) {
                VStack(spacing: 12) {
                    Text("播放控制栏")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TransportControls(
                        isPlaying: options.isPlaying,
                        isEnabled: options.isEnabled,
                        canSkipPrevious: options.canSkipPrevious,
                        canSkipNext: options.canSkipNext,
                        configuration: options.effectiveConfiguration,
                        onPrevious: { options.log(String(localized: "上一曲 触发")) },
                        onPlayPause: {
                            options.isPlaying.toggle()
                            options.log(options.isPlaying ? String(localized: "切换至播放") : String(localized: "切换至暂停"))
                        },
                        onNext: { options.log(String(localized: "下一曲 触发")) }
                    )
                    .controlFeedback(options.externalFeedback)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 18)
                    .background(.ultraThinMaterial, in: Capsule())
                }

                HStack(spacing: 28) {
                    VStack(spacing: 8) {
                        Text("播放/暂停按钮")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        PlayPauseButton(
                            isPlaying: options.isPlaying,
                            isEnabled: options.isEnabled,
                            configuration: options.effectiveConfiguration
                        ) {
                            options.isPlaying.toggle()
                            options.log(options.isPlaying ? String(localized: "播放/暂停 -> 播放") : String(localized: "播放/暂停 -> 暂停"))
                        }
                        .controlFeedback(options.externalFeedback)
                    }

                    VStack(spacing: 8) {
                        Text("切歌按钮")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        SkipButton(
                            direction: .next,
                            isEnabled: options.isEnabled && options.canSkipNext,
                            configuration: options.effectiveConfiguration
                        ) {
                            options.log(String(localized: "切歌按钮 触发"))
                        }
                        .controlFeedback(options.externalFeedback)
                    }
                }
            }
        }
        .environment(\.colorScheme, options.backdropMode == .light ? .light : .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ControlsInspectorView: View {
    @State private var showsSprings = false
    @Binding var options: ControlsPreviewOptions

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: "playpause.circle")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.accentColor.opacity(0.14))
                        )
                    Text("播控参数")
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    Button("恢复默认") {
                        options.resetDefaults()
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.mini)
                }

                CapsulePickerRow(
                    title: "预览背景",
                    options: Array(StageBackdropMode.allCases),
                    selection: $options.backdropMode
                ) { $0.localizedTitle }

                CapsulePickerRow(
                    title: "尺寸档位",
                    options: Array(ControlMetricsChoice.allCases),
                    selection: $options.metricsChoice
                ) { $0.localizedTitle }

                SnapSliderRow(
                    title: "等比缩放",
                    value: $options.metricsScale,
                    range: 0.5...2.0,
                    defaultValue: 1.0,
                    step: 0.05,
                    fractionDigits: 2,
                    unit: "×"
                )

                SnapSliderRow(
                    title: "禁用不透明度",
                    value: $options.disabledOpacity,
                    range: 0.1...0.85,
                    defaultValue: 0.35,
                    step: 0.01,
                    fractionDigits: 2
                )

                Divider()

                controlSwitchRow("按压圆形高亮", isOn: $options.showsPressHighlight)
                controlSwitchRow("外部操作动画", isOn: $options.animatesExternalStateChanges)
                controlSwitchRow("外部操作高亮", isOn: $options.showsExternalPressHighlight)
                controlSwitchRow("启用控件", isOn: $options.isEnabled)
                controlSwitchRow("启用上一曲", isOn: $options.canSkipPrevious)
                controlSwitchRow("启用下一曲", isOn: $options.canSkipNext)

                VStack(alignment: .leading, spacing: 6) {
                    Text("外部触发模拟")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Button("上一曲") {
                            options.externalFeedback = .previous()
                            options.log(String(localized: "外部按键: 上一曲"))
                        }
                        Button("播放/暂停") {
                            options.isPlaying.toggle()
                            options.log(options.isPlaying ? String(localized: "外部按键: 切换至播放") : String(localized: "外部按键: 切换至暂停"))
                        }
                        Button("下一曲") {
                            options.externalFeedback = .next()
                            options.log(String(localized: "外部按键: 下一曲"))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    Button("模拟自动播完下一曲（无动画）") {
                        options.log(String(localized: "自动播完 -> 下一曲（不触发切歌动画）"))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                Divider()

                HStack {
                    Text("图标着色")
                        .font(.caption)
                    Spacer()
                    Picker("", selection: $options.tintChoice) {
                        ForEach(ControlTintChoice.allCases) { tint in
                            Text(tint.localizedTitle).tag(tint)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 140)
                }

                HStack {
                    HStack(spacing: 4) {
                        Text("混合模式")
                            .font(.caption)
                        ParameterInfoBadge(text: "决定播控图标与背景融合的方式，提亮叠色或滤色可融入流体光影。")
                    }
                    Spacer()
                    Picker("", selection: $options.blendMode) {
                        ForEach([ControlBlendMode.normal, .plusLighter, .plusDarker, .screen, .overlay, .softLight], id: \.self) { mode in
                            Text(controlBlendModeLabel(mode)).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 140)
                }

                HStack {
                    HStack(spacing: 4) {
                        Text("减少动态效果")
                            .font(.caption)
                        ParameterInfoBadge(text: "控制减弱动态效果时的行为，可选跟随系统、强制减弱或保持完整动效。")
                    }
                    Spacer()
                    Picker("", selection: $options.reduceMotion) {
                        Text("跟随系统").tag(ControlReduceMotionBehavior.system)
                        Text("强制减弱").tag(ControlReduceMotionBehavior.forceReduced)
                        Text("保持完整动效").tag(ControlReduceMotionBehavior.ignore)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 140)
                }

                Divider()

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { showsSprings.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .rotationEffect(.degrees(showsSprings ? 90 : 0))
                            .foregroundStyle(.secondary)
                        Text("弹簧参数").font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(showsSprings ? LocalizedStringKey("已展开") : LocalizedStringKey("已折叠"))

                if showsSprings {
                    let defaults = ControlMotionConfiguration.standard
                    springRows("播放 / 暂停", $options.playPause, defaults.symbolEnter)
                    springRows("上一首、下一首 · 按钮回弹", $options.skipRelease, defaults.skipRelease)
                    springRows("上一首、下一首 · 箭头接力", $options.skipRelay, defaults.skipRelay)
                }
                Divider()

                HStack(spacing: 8) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.accentColor.opacity(0.14))
                        )
                    Text("事件日志")
                        .font(.system(size: 14, weight: .bold))
                }
                ForEach(Array(options.actionLog.prefix(8).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private func springRows(_ title: LocalizedStringKey, _ spring: Binding<ControlSpringParameters>,
                            _ defaults: ControlSpringParameters) -> some View {
        let radius = min(0.20, 0.60 - defaults.bounce)
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        SnapSliderRow(title: "时长", value: spring.duration,
                      range: (defaults.duration - 0.22)...(defaults.duration + 0.22),
                      defaultValue: defaults.duration, step: 0.01, fractionDigits: 2, unit: "s")
        SnapSliderRow(title: "弹性", value: spring.bounce,
                      range: (defaults.bounce - radius)...(defaults.bounce + radius),
                      defaultValue: defaults.bounce, step: 0.01, fractionDigits: 2)
    }

    private func controlBlendModeLabel(_ mode: ControlBlendMode) -> String {
        switch mode {
        case .normal: return String(localized: "正常")
        case .plusLighter: return String(localized: "提亮叠色")
        case .plusDarker: return String(localized: "压暗叠色")
        case .screen: return String(localized: "滤色")
        case .overlay: return String(localized: "叠加")
        case .softLight: return String(localized: "柔光")
        default: return mode.rawValue
        }
    }

    private func controlSwitchRow(_ title: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(.caption)
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }
}
