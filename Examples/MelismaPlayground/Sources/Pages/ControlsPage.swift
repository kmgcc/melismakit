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

struct ControlsPage: View {
    @ObservedObject var state: PlaygroundState

    @State private var isPlaying = false
    @State private var isEnabled = true
    @State private var canSkipPrevious = true
    @State private var canSkipNext = true
    @State private var metricsChoice: ControlMetricsChoice = .large
    @State private var metricsScale: Double = 1.0
    @State private var blendMode: ControlBlendMode = .normal
    @State private var tintChoice: ControlTintChoice = .pureWhite
    @State private var reduceMotion: ControlReduceMotionBehavior = .system
    @State private var backdropMode: StageBackdropMode = .fluid
    @State private var actionLog: [String] = []
    @State private var rapidTestRunning = false
    @State private var showInspector = true

    private var effectiveConfiguration: ControlConfiguration {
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

    var body: some View {
        VStack(spacing: 0) {
            stage
            Divider()
            stressTestBar
        }
        .inspector(isPresented: $showInspector) {
            controlsInspector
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
    }

    private var stage: some View {
        ZStack {
            switch backdropMode {
            case .fluid:
                MelismaBackdropView(
                    artwork: state.artworkImage,
                    configuration: state.backdropConfiguration,
                    audioEnergy: state.audioEngine.audioEnergy,
                    isPlaying: isPlaying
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
                        isPlaying: isPlaying,
                        isEnabled: isEnabled,
                        canSkipPrevious: canSkipPrevious,
                        canSkipNext: canSkipNext,
                        configuration: effectiveConfiguration,
                        onPrevious: { log("Previous 触发") },
                        onPlayPause: {
                            isPlaying.toggle()
                            log(isPlaying ? "切换至 Playing" : "切换至 Paused")
                        },
                        onNext: { log("Next 触发") }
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
                            isPlaying: isPlaying,
                            isEnabled: isEnabled,
                            configuration: effectiveConfiguration
                        ) {
                            isPlaying.toggle()
                            log("独立 PlayPause -> \(isPlaying ? "Play" : "Pause")")
                        }
                    }

                    VStack(spacing: 8) {
                        Text("独立 SkipButton")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        SkipButton(
                            direction: .next,
                            isEnabled: isEnabled && canSkipNext,
                            configuration: effectiveConfiguration
                        ) {
                            log("独立 Skip(.next) 触发")
                        }
                    }
                }

                if let latest = actionLog.first {
                    Text(latest)
                        .font(.caption.monospaced())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.28), in: Capsule())
                        .foregroundStyle(.white)
                }
            }
        }
        .environment(\.colorScheme, backdropMode == .light ? .light : .dark)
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
                isPlaying.toggle()
                log("切换播放状态并同步阻塞主线程 80ms（验证 Render Server 零掉帧）")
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

    private var controlsInspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Controls 参数调试")
                        .font(.headline)
                    Spacer()
                    Button("恢复默认") {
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
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.mini)
                }

                CapsulePickerRow(
                    title: "舞台背景",
                    options: Array(StageBackdropMode.allCases),
                    selection: $backdropMode
                ) { $0.rawValue }

                CapsulePickerRow(
                    title: "尺寸档位",
                    options: Array(ControlMetricsChoice.allCases),
                    selection: $metricsChoice
                ) { $0.rawValue }

                SnapSliderRow(
                    title: "等比缩放",
                    value: $metricsScale,
                    range: 0.75...1.6,
                    defaultValue: 1.0,
                    step: 0.05,
                    fractionDigits: 2,
                    unit: "×"
                )

                Divider()

                controlSwitchRow("总体启用 (isEnabled)", isOn: $isEnabled)
                controlSwitchRow("允许上一曲 (canSkipPrevious)", isOn: $canSkipPrevious)
                controlSwitchRow("允许下一曲 (canSkipNext)", isOn: $canSkipNext)

                Divider()

                Picker("着色 (tintColor)", selection: $tintChoice) {
                    ForEach(ControlTintChoice.allCases) { tint in
                        Text(tint.rawValue).tag(tint)
                    }
                }

                Picker("混合模式 (blendMode)", selection: $blendMode) {
                    ForEach([ControlBlendMode.normal, .plusLighter, .screen, .overlay, .softLight], id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }

                Picker("减少动态效果", selection: $reduceMotion) {
                    Text("跟随系统").tag(ControlReduceMotionBehavior.system)
                    Text("强制减弱").tag(ControlReduceMotionBehavior.forceReduced)
                    Text("忽略减弱").tag(ControlReduceMotionBehavior.ignore)
                }

                Divider()

                Text("事件日志")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(Array(actionLog.prefix(8).enumerated()), id: \.offset) { _, line in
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

    private func runRapidReversalTest() {
        rapidTestRunning = true
        log("开始 100ms 间隔快速反转 ×6")
        Task { @MainActor in
            for step in 1...6 {
                isPlaying.toggle()
                log("快速反转 #\(step) -> \(isPlaying ? "Playing" : "Paused")")
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            rapidTestRunning = false
        }
    }

    private func log(_ entry: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        actionLog.insert("[\(formatter.string(from: Date()))] \(entry)", at: 0)
        if actionLog.count > 20 {
            actionLog.removeLast(actionLog.count - 20)
        }
    }
}
