import MelismaKit
import QuartzCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Rolling telemetry collected from the public `LyricsFrame` stream of the live lyrics surface.
/// Publication is throttled so the HUD never adds measurable cost to the frames it reports.
@MainActor
final class LyricsPerformanceStore: ObservableObject {
    struct Snapshot: Equatable {
        var hasFrames: Bool = false
        var fps: Double = 0
        var lastMs: Double = 0
        var meanMs: Double = 0
        var p95Ms: Double = 0
        var maxMs: Double = 0
        var glyphCacheBytes: Int = 0
        var glyphCacheMisses: Int = 0
        var gpuMilliseconds: Double = 0
        var drawCalls: Int = 0
        var glyphAtlasBytes: Int = 0
        var glyphAtlasPages: Int = 0
        var layoutCount: Int = 0
        var visibleRows: Int = 0
        var activeRows: Int = 0
        var blurredRows: Int = 0
        var maxBlurRadius: Double = 0
        var settledBlurRows: Int = 0
        var scaledRows: Int = 0
        var phase: LyricsPlaybackPhase = .empty
        var following: Bool = true
        var contentOpacity: Double = 1
        var outroVisibility: LyricsOutroVisibility = .visible
    }

    @Published private(set) var snapshot = Snapshot()

    private var renderTimes: [Double] = []
    private var timestamps: [Double] = []
    private let maxSamples = 180
    private let minPublishInterval: CFTimeInterval = 0.25
    private var lastPublishHost: CFTimeInterval = 0

    func record(_ frame: LyricsFrame) {
        let now = CACurrentMediaTime()
        renderTimes.append(frame.renderMilliseconds)
        timestamps.append(now)
        if renderTimes.count > maxSamples {
            renderTimes.removeFirst(renderTimes.count - maxSamples)
            timestamps.removeFirst(timestamps.count - maxSamples)
        }
        guard now - lastPublishHost >= minPublishInterval else { return }
        lastPublishHost = now
        publish(frame, now: now)
    }

    func reset() {
        renderTimes.removeAll(keepingCapacity: true)
        timestamps.removeAll(keepingCapacity: true)
        lastPublishHost = 0
        snapshot = Snapshot()
    }

    private func publish(_ frame: LyricsFrame, now: Double) {
        let sorted = renderTimes.sorted()
        let count = sorted.count
        let groups = frame.groups
        let recent = Array(timestamps.reversed().prefix { now - $0 <= 0.5 })
        let fps: Double
        if let newest = recent.first, let oldest = recent.last, recent.count > 1, newest > oldest {
            fps = Double(recent.count - 1) / (newest - oldest)
        } else {
            fps = 0
        }
        snapshot = Snapshot(
            hasFrames: count > 0,
            fps: fps,
            lastMs: frame.renderMilliseconds,
            meanMs: count > 0 ? sorted.reduce(0, +) / Double(count) : 0,
            p95Ms: count > 0 ? sorted[min(count - 1, Int(Double(count - 1) * 0.95))] : 0,
            maxMs: sorted.last ?? 0,
            glyphCacheBytes: frame.glyphCacheBytes,
            glyphCacheMisses: frame.glyphCacheMisses,
            gpuMilliseconds: frame.gpuMilliseconds,
            drawCalls: frame.drawCalls,
            glyphAtlasBytes: frame.glyphAtlasBytes,
            glyphAtlasPages: frame.glyphAtlasPages,
            layoutCount: frame.layoutCount,
            visibleRows: groups.filter { $0.opacity > 0.01 }.count,
            activeRows: groups.filter(\.active).count,
            blurredRows: groups.filter { $0.blur > 0.01 }.count,
            maxBlurRadius: groups.map(\.blur).max() ?? 0,
            settledBlurRows: groups.filter { !$0.active && $0.blur > 0.01 }.count,
            scaledRows: groups.filter { $0.scale < 0.999 }.count,
            phase: frame.timeline.phase,
            following: frame.following,
            contentOpacity: frame.contentOpacity,
            outroVisibility: frame.outro.visibility
        )
    }
}

/// Floating glass panel in the stage's bottom-right corner.
/// Base rows are always visible; rows that only make sense for an enabled
/// parameter appear while that parameter is on.
struct PerformanceHUDView: View {
    @Bindable var state: PlaygroundState
    @ObservedObject private var store: LyricsPerformanceStore

    init(state: PlaygroundState) {
        self.state = state
        self._store = ObservedObject(wrappedValue: state.performanceStore)
    }

    private var config: LyricsConfiguration { state.lyricsConfiguration }
    private var s: LyricsPerformanceStore.Snapshot { store.snapshot }

    private var overallHealthColor: Color {
        guard s.hasFrames else { return .secondary }
        if s.p95Ms > 10 || s.lastMs > 12 || (s.fps > 0 && s.fps < targetFPS * 0.65) {
            return .red
        }
        if s.p95Ms > 4 || s.lastMs > 4 || (s.fps > 0 && s.fps < targetFPS * 0.88) {
            return .orange
        }
        return .green
    }

    private var targetFPS: Double {
        if config.performance.fpsCap > 0 {
            return Double(config.performance.fpsCap)
        }
        #if os(macOS)
        return Double(NSScreen.main?.maximumFramesPerSecond ?? 60)
        #else
        return 60
        #endif
    }

    private var fpsColor: Color {
        guard s.hasFrames, s.fps > 0 else { return .secondary }
        let ratio = s.fps / max(30, targetFPS)
        if ratio >= 0.88 { return .green }
        if ratio >= 0.65 { return .orange }
        return .red
    }

    private func frameTimeColor(_ ms: Double, warn: Double, hot: Double) -> Color {
        guard s.hasFrames else { return .secondary }
        if ms <= warn { return .green }
        if ms <= hot { return .orange }
        return .red
    }

    private var cacheColor: Color {
        let mb = Double(s.glyphCacheBytes) / (1024.0 * 1024.0)
        if mb < 16 { return .green }
        if mb < 32 { return .orange }
        return .red
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(overallHealthColor)
                    .frame(width: 7, height: 7)
                Text("Performance HUD")
                    .font(.caption.weight(.semibold))
                Spacer(minLength: 8)
                Button("重置") { store.reset() }
                    .buttonStyle(.plain)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Divider()
            row("帧率", s.hasFrames ? String(format: "%.0f fps", s.fps) : "—", tint: fpsColor)
            row(
                "CPU 末帧",
                s.hasFrames ? String(format: "%.2f ms", s.lastMs) : "—",
                tint: frameTimeColor(s.lastMs, warn: 2.5, hot: 8.0)
            )
            HStack(spacing: 8) {
                Text("均值 / P95 / 峰值")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if s.hasFrames {
                    HStack(spacing: 3) {
                        Text(String(format: "%.2f", s.meanMs))
                            .foregroundStyle(frameTimeColor(s.meanMs, warn: 2.0, hot: 6.0))
                        Text("/")
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.2f", s.p95Ms))
                            .foregroundStyle(frameTimeColor(s.p95Ms, warn: 4.0, hot: 10.0))
                        Text("/")
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.2f ms", s.maxMs))
                            .foregroundStyle(frameTimeColor(s.maxMs, warn: 8.0, hot: 16.6))
                    }
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .lineLimit(1)
                } else {
                    Text("—")
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            row(
                "GPU 整帧",
                String(format: "%.2f ms", s.gpuMilliseconds),
                tint: frameTimeColor(s.gpuMilliseconds, warn: 2.0, hot: 4.16)
            )
            row("歌词绘制调用", "\(s.drawCalls)")
            row("字形图集", String(localized: "\(formatBytes(s.glyphAtlasBytes)) / \(s.glyphAtlasPages) 页"))
            row("字形缓存", formatBytes(s.glyphCacheBytes), tint: cacheColor)
            row("缓存未命中", "\(s.glyphCacheMisses)", tint: s.glyphCacheMisses > 200 ? .orange : .primary)
            row("排版次数", "\(s.layoutCount)")
            row("可见行 / 激活行", "\(s.visibleRows) / \(s.activeRows)")
            row("阶段", s.phase.rawValue, tint: s.phase == .outro ? .purple : .primary)
            row("跟随", s.following ? String(localized: "是") : String(localized: "否"), tint: s.following ? .green : .orange)
            row("整体不透明度", String(format: "%.2f", s.contentOpacity))

            if config.effects.isBlurEnabled {
                row(
                    "模糊行 / 最大半径",
                    "\(s.blurredRows) / " + String(format: "%.2f pt", s.maxBlurRadius),
                    tint: s.maxBlurRadius > 10 ? .orange : .primary
                )
            }
            if config.effects.isInactiveRowScaleEnabled {
                row("缩小行", "\(s.scaledRows)")
            }
            if config.appearance.compositing.isOpaqueSurface || config.appearance.compositing.surfaceBlendMode != .normal {
                row(
                    "合成",
                    "\(config.appearance.compositing.renderPass.rawValue) / \(config.appearance.compositing.surfaceBlendMode.rawValue)",
                    tint: .cyan
                )
            }
            if config.performance.renderScale != 1 {
                row("渲染缩放", String(format: "%.2f×", config.performance.renderScale))
            }
            if config.performance.fpsCap != 0 {
                row("帧率上限", "\(config.performance.fpsCap) Hz")
            }
            if config.performance.overscan != LyricsConfiguration().performance.overscan {
                row("视口外预渲染", String(format: "%.0f pt", config.performance.overscan))
            }
            if config.behavior.outro.autoHide {
                row(
                    "尾奏可见性",
                    s.outroVisibility.rawValue,
                    tint: s.outroVisibility == .visible ? .green : .orange
                )
            }
        }
        .padding(12)
        .frame(width: 256, alignment: .leading)
        .environment(\.colorScheme, .dark)
        .modifier(PerformanceHUDGlass(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)))
    }

    private func row(_ label: LocalizedStringKey, _ value: String, tint: Color = .primary) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(value)
                .font(.caption2.monospacedDigit().weight(.medium))
                .foregroundStyle(tint)
                .lineLimit(1)
        }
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

/// Clear Liquid Glass with a dark translucent scrim so metrics stay crisp over vivid or bright backdrops.
private struct PerformanceHUDGlass: ViewModifier {
    let shape: RoundedRectangle

    func body(content: Content) -> some View {
        // Xcode 16's SDK has no glassEffect symbol, even behind a runtime #available.
        #if compiler(>=6.2)
        if #available(macOS 26.0, iOS 26.0, *) {
            content
                .background(Color.black.opacity(0.42), in: shape)
                .glassEffect(.clear, in: shape)
        } else {
            materialFallback(content)
        }
        #else
        materialFallback(content)
        #endif
    }

    private func materialFallback(_ content: Content) -> some View {
        content
            .background(Color.black.opacity(0.52), in: shape)
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
    }
}
