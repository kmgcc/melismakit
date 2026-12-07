import MelismaBackground
import MelismaControls
import SwiftUI

enum ControlMetricsChoice: String, CaseIterable, Identifiable {
    case compact = "Compact"
    case regular = "Regular"
    case large = "Large"

    var id: String { rawValue }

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
    var isPlaying = false
    var isEnabled = true
    var canSkipPrevious = true
    var canSkipNext = true
    var metricsChoice: ControlMetricsChoice = .large
    var metricsScale: Double = 1.0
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
                disabledColor: .tertiary,
                colorTransitionDuration: 0.35,
                blendMode: blendMode
            ),
            motion: .standard
        )
        config.motion.reduceMotionBehavior = reduceMotion
        return config
    }

    mutating func resetDefaults() {
        isEnabled = true
        canSkipPrevious = true
        canSkipNext = true
        metricsChoice = .large
        metricsScale = 1.0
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
    @ObservedObject var state: PlaygroundState
    @Binding var options: ControlsPreviewOptions

    @State private var rapidTestRunning = false

    var body: some View {
        VStack(spacing: 0) {
            stage
            Divider()
            stressTestBar
        }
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
                    Text("TransportControls 三件套")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TransportControls(
                        isPlaying: options.isPlaying,
                        isEnabled: options.isEnabled,
                        canSkipPrevious: options.canSkipPrevious,
                        canSkipNext: options.canSkipNext,
                        configuration: options.effectiveConfiguration,
                        onPrevious: { options.log("Previous 触发") },
                        onPlayPause: {
                            options.isPlaying.toggle()
                            options.log(options.isPlaying ? "切换至 Playing" : "切换至 Paused")
                        },
                        onNext: { options.log("Next 触发") }
                    )
                    .padding(.horizontal, 28)
                    .padding(.vertical, 18)
                    .background(.ultraThinMaterial, in: Capsule())
                }

                HStack(spacing: 28) {
                    VStack(spacing: 8) {
                        Text("独立 PlayPauseButton")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        PlayPauseButton(
                            isPlaying: options.isPlaying,
                            isEnabled: options.isEnabled,
                            configuration: options.effectiveConfiguration
                        ) {
                            options.isPlaying.toggle()
                            options.log("独立 PlayPause -> \(options.isPlaying ? "Play" : "Pause")")
                        }
                    }

                    VStack(spacing: 8) {
                        Text("独立 SkipButton")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        SkipButton(
                            direction: .next,
                            isEnabled: options.isEnabled && options.canSkipNext,
                            configuration: options.effectiveConfiguration
                        ) {
                            options.log("独立 Skip(.next) 触发")
                        }
                    }
                }

                if let latest = options.actionLog.first {
                    Text(latest)
                        .font(.caption.monospaced())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.28), in: Capsule())
                        .foregroundStyle(.white)
                }
            }
        }
        .environment(\.colorScheme, options.backdropMode == .light ? .light : .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var stressTestBar: some View {
        FlowLayout(spacing: 10, lineSpacing: 6) {
            Button(rapidTestRunning ? "快速反转测试中…" : "100ms 快速连点反转 (×6)") {
                runRapidReversalTest()
            }
            .buttonStyle(.borderedProminent)
            .disabled(rapidTestRunning)

            Button("触发状态切换 + 80ms 主线程卡顿模拟") {
                options.isPlaying.toggle()
                options.log("切换播放状态并同步阻塞主线程 80ms（验证 Render Server 零掉帧）")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
                    Thread.sleep(forTimeInterval: 0.08)
                }
            }
            .buttonStyle(.bordered)

            Text("Core Animation 原生驱动 · 零 SwiftUI @State 动画")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func runRapidReversalTest() {
        rapidTestRunning = true
        options.log("开始 100ms 间隔快速反转 ×6")
        Task { @MainActor in
            for step in 1...6 {
                options.isPlaying.toggle()
                options.log("快速反转 #\(step) -> \(options.isPlaying ? "Playing" : "Paused")")
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            rapidTestRunning = false
        }
    }
}

struct ControlsInspectorView: View {
    @Binding var options: ControlsPreviewOptions

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Controls 参数调试")
                        .font(.headline)
                    Spacer()
                    Button("恢复默认") {
                        options.resetDefaults()
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.mini)
                }

                CapsulePickerRow(
                    title: "舞台背景",
                    options: Array(StageBackdropMode.allCases),
                    selection: $options.backdropMode
                ) { $0.rawValue }

                CapsulePickerRow(
                    title: "尺寸档位",
                    options: Array(ControlMetricsChoice.allCases),
                    selection: $options.metricsChoice
                ) { $0.rawValue }

                SnapSliderRow(
                    title: "等比缩放",
                    value: $options.metricsScale,
                    range: 0.75...1.6,
                    defaultValue: 1.0,
                    step: 0.05,
                    fractionDigits: 2,
                    unit: "×"
                )

                Divider()

                controlSwitchRow("总体启用 (isEnabled)", isOn: $options.isEnabled)
                controlSwitchRow("允许上一曲 (canSkipPrevious)", isOn: $options.canSkipPrevious)
                controlSwitchRow("允许下一曲 (canSkipNext)", isOn: $options.canSkipNext)

                Divider()

                Picker("着色 (tintColor)", selection: $options.tintChoice) {
                    ForEach(ControlTintChoice.allCases) { tint in
                        Text(tint.rawValue).tag(tint)
                    }
                }

                Picker("混合模式 (blendMode)", selection: $options.blendMode) {
                    ForEach([ControlBlendMode.normal, .plusLighter, .screen, .overlay, .softLight], id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }

                Picker("减少动态效果", selection: $options.reduceMotion) {
                    Text("跟随系统").tag(ControlReduceMotionBehavior.system)
                    Text("强制减弱").tag(ControlReduceMotionBehavior.forceReduced)
                    Text("忽略减弱").tag(ControlReduceMotionBehavior.ignore)
                }

                Divider()

                Text("事件日志")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(Array(options.actionLog.prefix(8).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
        }
    }

    private func controlSwitchRow(_ title: String, isOn: Binding<Bool>) -> some View {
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
