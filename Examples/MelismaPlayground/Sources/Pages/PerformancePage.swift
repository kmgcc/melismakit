import MelismaKit
import SwiftUI

/// Isolated zero-parent-redraw verifier using `LyricsPlayer(controller:)`.
/// During playback, `ParentBodyCounterBox.count` must stay flat while ticks drive `controller.synchronize(...)`.
private final class ParentBodyCounterBox {
    var count: Int = 0
}

@MainActor
private final class ZeroRedrawClockDriver {
    let controller = LyricsController()
    let counter = ParentBodyCounterBox()
    private var timer: Timer?
    private var currentTime: Double = 0
    private var duration: Double = 60

    func install(document: LyricsDocument) {
        duration = max(10, document.mediaDuration ?? ((document.lastKnownLyricTime ?? 25) + 4))
        currentTime = 0
        controller.install(document: document, mediaDuration: duration, time: 0, playing: false)
    }

    func setPlaying(_ playing: Bool) {
        timer?.invalidate()
        timer = nil
        if playing {
            controller.synchronize(time: currentTime, playing: true)
            timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let next = self.currentTime + (1.0 / 30.0)
                    let wrapped = next >= self.duration ? 0 : next
                    self.currentTime = wrapped
                    self.controller.synchronize(time: wrapped, playing: true, seek: wrapped == 0)
                }
            }
        } else {
            controller.synchronize(time: currentTime, playing: false)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

private struct ZeroRedrawHarnessView: View, Equatable {
    let controller: LyricsController
    let configuration: LyricsConfiguration
    let counter: ParentBodyCounterBox

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        ObjectIdentifier(lhs.controller) == ObjectIdentifier(rhs.controller) &&
        lhs.configuration == rhs.configuration
    }

    var body: some View {
        let _ = { counter.count += 1 }()
        LyricsPlayer(controller: controller, configuration: configuration)
    }
}

struct PerformancePage: View {
    @ObservedObject var state: PlaygroundState

    @StateObject private var probeStore = PerformanceProbeStore()
    @State private var zeroRedrawDriver = ZeroRedrawClockDriver()

    @State private var isStressPlaying = false
    @State private var simulatedTime: Double = 0
    @State private var renderedBodyCountDisplay: Int = 0
    @State private var stressTimer: Timer?

    private var probeDocument: LyricsDocument {
        state.currentDocument ?? PlaygroundLyricSample.all[0].makeDocument()
    }

    private var effectiveProbeLyricsConfiguration: LyricsConfiguration {
        var config = state.lyricsConfiguration
        if config.appearance.palette == nil {
            config.appearance.palette = .dark
        }
        return config
    }

    var body: some View {
        VStack(spacing: 0) {
            metricsHeader
            Divider()
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("1. Public LyricsView.onFrame 帧耗时探针")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    Divider()
                    ZStack {
                        Color(red: 0.08, green: 0.09, blue: 0.12)
                        PerformanceProbeView(
                            document: probeDocument,
                            configuration: effectiveProbeLyricsConfiguration,
                            time: simulatedTime,
                            isPlaying: isStressPlaying,
                            mediaDuration: probeDocument.mediaDuration ?? 60,
                            store: probeStore
                        )
                    }
                    .environment(\.colorScheme, .dark)
                }

                Divider()

                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("2. LyricsController 零父视图重绘验证")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Parent body 次数: \(renderedBodyCountDisplay)")
                            .font(.caption.monospaced().weight(.semibold))
                            .foregroundStyle(.green)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    Divider()
                    ZStack {
                        Color(red: 0.08, green: 0.09, blue: 0.12)
                        ZeroRedrawHarnessView(
                            controller: zeroRedrawDriver.controller,
                            configuration: effectiveProbeLyricsConfiguration,
                            counter: zeroRedrawDriver.counter
                        )
                        .equatable()
                    }
                    .environment(\.colorScheme, .dark)
                }
            }
        }
        .onAppear {
            zeroRedrawDriver.install(document: probeDocument)
            renderedBodyCountDisplay = zeroRedrawDriver.counter.count
        }
        .onDisappear {
            stopTimer()
            zeroRedrawDriver.stop()
        }
    }

    private var metricsHeader: some View {
        let s = probeStore.snapshot
        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button(isStressPlaying ? "暂停压测" : "启动实时播放压测") {
                    toggleStressPlayback()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("重置统计") {
                    probeStore.reset()
                    renderedBodyCountDisplay = zeroRedrawDriver.counter.count
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("刷新 body 计数读取") {
                    renderedBodyCountDisplay = zeroRedrawDriver.counter.count
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Text("DisplayLink: \(s.isDisplayUpdateRunning ? "运行中" : "已休眠") · 样本: \(s.sampleCount) 帧 · Phase: \(s.phase.rawValue)")
                    .font(.caption.monospaced())
                    .foregroundStyle(s.isDisplayUpdateRunning ? .green : .secondary)
            }

            HStack(spacing: 12) {
                metricTile("Mean", String(format: "%.3f ms", s.meanMs), .blue)
                metricTile("P95", String(format: "%.3f ms", s.p95Ms), s.p95Ms < 4 ? .green : .orange)
                metricTile("P99", String(format: "%.3f ms", s.p99Ms), s.p99Ms < 8 ? .green : .orange)
                metricTile("Max", String(format: "%.3f ms", s.maxMs), s.maxMs < 8.33 ? .green : .red)
                metricTile("Glyph Cache", formatBytes(s.glyphCacheBytes), .purple)
                metricTile("Miss / Layout", "\(s.glyphCacheMisses) / \(s.layoutCount)", .secondary)
            }
        }
        .padding(14)
    }

    private func metricTile(_ title: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.monospacedDigit().weight(.semibold))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func toggleStressPlayback() {
        isStressPlaying.toggle()
        zeroRedrawDriver.setPlaying(isStressPlaying)
        if isStressPlaying {
            startTimer()
        } else {
            stopTimer()
        }
    }

    private func startTimer() {
        stopTimer()
        let duration = max(10, probeDocument.mediaDuration ?? ((probeDocument.lastKnownLyricTime ?? 25) + 4))
        stressTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { _ in
            Task { @MainActor in
                let next = simulatedTime + (1.0 / 30.0)
                let wrapped = next >= duration ? 0 : next
                simulatedTime = wrapped
            }
        }
    }

    private func stopTimer() {
        stressTimer?.invalidate()
        stressTimer = nil
    }

    private func formatBytes(_ bytes: Int) -> String {
        if bytes >= 1024 * 1024 {
            return String(format: "%.2f MB", Double(bytes) / (1024.0 * 1024.0))
        }
        if bytes >= 1024 {
            return String(format: "%.1f KB", Double(bytes) / 1024.0)
        }
        return "\(bytes) B"
    }
}
