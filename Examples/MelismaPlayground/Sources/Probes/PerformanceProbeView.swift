import MelismaKit
import SwiftUI

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Snapshot of rolling performance telemetry collected exclusively from the public `LyricsView.onFrame` API.
struct PerformanceMetricsSnapshot: Equatable {
    var sampleCount: Int = 0
    var meanMs: Double = 0
    var p95Ms: Double = 0
    var p99Ms: Double = 0
    var maxMs: Double = 0
    var glyphCacheBytes: Int = 0
    var glyphCacheMisses: Int = 0
    var layoutCount: Int = 0
    var isDisplayUpdateRunning: Bool = false
    var phase: LyricsPlaybackPhase = .empty
    var lastFrameMs: Double = 0
}

@MainActor
final class PerformanceProbeStore: ObservableObject {
    @Published var snapshot = PerformanceMetricsSnapshot()
    private var ringBuffer: [Double] = []
    private let maxSamples = 180
    private var framesSincePublish = 0

    func record(frame: LyricsFrame, isDisplayRunning: Bool) {
        ringBuffer.append(frame.renderMilliseconds)
        if ringBuffer.count > maxSamples {
            ringBuffer.removeFirst(ringBuffer.count - maxSamples)
        }
        framesSincePublish += 1
        // Throttle UI publication to ~6 Hz so probe HUD updates never pollute frame timing.
        guard framesSincePublish >= 10 else { return }
        framesSincePublish = 0
        publish(frame: frame, isDisplayRunning: isDisplayRunning)
    }

    func reset() {
        ringBuffer.removeAll(keepingCapacity: true)
        framesSincePublish = 0
        snapshot = PerformanceMetricsSnapshot()
    }

    private func publish(frame: LyricsFrame, isDisplayRunning: Bool) {
        let sorted = ringBuffer.sorted()
        let count = sorted.count
        guard count > 0 else { return }
        let mean = sorted.reduce(0, +) / Double(count)
        let p95 = sorted[min(count - 1, Int(Double(count - 1) * 0.95))]
        let p99 = sorted[min(count - 1, Int(Double(count - 1) * 0.99))]
        let maxVal = sorted.last ?? 0
        snapshot = PerformanceMetricsSnapshot(
            sampleCount: count,
            meanMs: mean,
            p95Ms: p95,
            p99Ms: p99,
            maxMs: maxVal,
            glyphCacheBytes: frame.glyphCacheBytes,
            glyphCacheMisses: frame.glyphCacheMisses,
            layoutCount: frame.layoutCount,
            isDisplayUpdateRunning: isDisplayRunning,
            phase: frame.timeline.phase,
            lastFrameMs: frame.renderMilliseconds
        )
    }
}

/// Isolated probe representable wrapping public `LyricsView` and attaching public `onFrame`.
@MainActor
struct PerformanceProbeView {
    let document: LyricsDocument?
    let configuration: LyricsConfiguration
    let time: Double
    let isPlaying: Bool
    let mediaDuration: Double?
    let store: PerformanceProbeStore

    @MainActor
    final class Coordinator {
        var lastDocument: LyricsDocument?
        var lastConfiguration: LyricsConfiguration?
        var lastPlaying: Bool?
        var lastTime: Double?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    private func apply(to view: LyricsView, coordinator: Coordinator) {
        view.onFrame = { [weak store, weak view] frame in
            store?.record(frame: frame, isDisplayRunning: view?.isDisplayUpdateRunning ?? false)
        }
        if coordinator.lastConfiguration != configuration {
            view.configuration = configuration
            coordinator.lastConfiguration = configuration
        }
        if coordinator.lastDocument != document {
            coordinator.lastDocument = document
            if let document {
                view.install(document: document, mediaDuration: mediaDuration, time: time, playing: isPlaying)
            } else {
                view.clear(time: time, playing: isPlaying)
            }
            coordinator.lastTime = time
            coordinator.lastPlaying = isPlaying
            return
        }
        if coordinator.lastTime != time || coordinator.lastPlaying != isPlaying {
            let jumped = coordinator.lastTime.map { abs($0 - time) > 0.6 } ?? false
            view.synchronize(time: time, playing: isPlaying, seek: jumped)
            coordinator.lastTime = time
            coordinator.lastPlaying = isPlaying
        }
    }
}

#if os(macOS)
extension PerformanceProbeView: NSViewRepresentable {
    func makeNSView(context: Context) -> LyricsView {
        let view = LyricsView(frame: .zero)
        apply(to: view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ nsView: LyricsView, context: Context) {
        apply(to: nsView, coordinator: context.coordinator)
    }
}
#elseif os(iOS)
extension PerformanceProbeView: UIViewRepresentable {
    func makeUIView(context: Context) -> LyricsView {
        let view = LyricsView(frame: .zero)
        apply(to: view, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ uiView: LyricsView, context: Context) {
        apply(to: uiView, coordinator: context.coordinator)
    }
}
#endif
