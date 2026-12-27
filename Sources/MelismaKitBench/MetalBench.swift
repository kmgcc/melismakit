#if os(macOS)
import AppKit
import Metal
import MelismaKit
import MelismaBackground
import MelismaStage
import MelismaKitBenchCore

/// The command-line CPU benchmark never attaches a window. These two modes
/// measure actual command buffers and drawable presentation separately.
@MainActor
enum MetalBench {
    enum Failure: Error { case invalidArguments, noDevice, allocation, incompleteFrame, noPresentation }

    static func run(present: Bool, folder: String?, seconds: Double, width: Double, height: Double,
                    start: Double, generated: Data, mode: String) throws {
        guard (0.1...3600).contains(seconds), (1...8192).contains(width), (1...8192).contains(height),
              ["plain", "blur", "uncached", "stage", "noGlow"].contains(mode), start.isFinite, start >= 0
        else { throw Failure.invalidArguments }
        _ = NSApplication.shared
        let root = folder.map { URL(fileURLWithPath: $0, isDirectory: true) }
        let data = try root.map { try Data(contentsOf: $0.appendingPathComponent("lyrics.ttml")) } ?? generated
        let art = root.flatMap { NSImage(contentsOf: $0.appendingPathComponent("cover.jpg")) }?
            .cgImage(forProposedRect: nil, context: nil, hints: nil)
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        if present {
            try live(rect: rect, data: data, art: art, start: start, seconds: seconds)
            return
        }
        guard let device = MTLCreateSystemDefaultDevice() else { throw Failure.noDevice }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: Int(width * 2), height: Int(height * 2), mipmapped: false)
        descriptor.storageMode = .private
        descriptor.usage = .renderTarget
        guard let target = device.makeTexture(descriptor: descriptor) else { throw Failure.allocation }
        let view = LyricsView(frame: rect)
        view.automaticDisplayUpdates = false
        view.lowPowerModeOverride = false
        view.configuration.effects.isBlurEnabled = mode != "plain"
        view.configuration.effects.bakesSettledBlur = mode != "uncached"
        view.configuration.effects.isGlowEnabled = mode != "noGlow"
        let pass = mode == "stage" ? try BackdropRenderPass(device: device) : nil
        if pass != nil { view.configuration.appearance.palette = .dark }
        pass?.artwork = art
        pass?.isPlaying = true
        try view.load(ttml: data, time: start, playing: true, hostTime: 0)
        var gpu = [Double](), cpu = [Double](), encode = [Double]()
        var hits = 0, draws = 0, bytes = 0, glow = 0
        let warmup = 60
        for i in 0..<(warmup + Int(seconds * 120)) {
            try autoreleasepool {
                let time = Double(i) / 120
                let frame = view.render(at: time)
                let background: ((MTLCommandBuffer) -> Bool)? = pass.map { pass in
                    { pass.encode(into: target, commandBuffer: $0, hostTime: time) }
                }
                guard let sample = view.measureMetalFrame(target: target, backdrop: background),
                      sample.gpuMS > 0 else { throw Failure.incompleteFrame }
                guard i >= warmup else { return }
                cpu.append(frame.renderMilliseconds)
                encode.append(sample.encodeMS)
                gpu.append(sample.gpuMS)
                hits += sample.hits
                draws += sample.draws
                bytes = max(bytes, sample.bytes)
                glow = max(glow, sample.glow)
            }
        }
        try report(["mode": mode, "width": target.width, "height": target.height,
                    "gpuMS": stats(gpu), "cpuMS": stats(cpu), "encodeMS": stats(encode),
                    "meanCachedRows": Double(hits) / Double(gpu.count),
                    "meanLyricsDraws": Double(draws) / Double(gpu.count),
                    "peakRetainedBlurBytes": bytes, "peakGlowGlyphs": glow])
    }

    private static func stats(_ samples: [Double]) -> [String: Any] {
        let values = samples.sorted()
        guard let maximum = values.last else { return ["count": 0] }
        func percentile(_ p: Double) -> Double { values[Int(ceil(p * Double(values.count))) - 1] }
        return ["count": values.count, "p50": percentile(0.5), "p95": percentile(0.95),
                "p99": percentile(0.99), "max": maximum,
                "over120": values.filter { $0 > 1000.0 / 120 }.count,
                "over60": values.filter { $0 > 1000.0 / 60 }.count]
    }

    private static func report(_ values: [String: Any]) throws {
        let json = try JSONSerialization.data(withJSONObject: values, options: [.sortedKeys])
        FileHandle.standardOutput.write(json + Data([10]))
    }

    private final class Times: @unchecked Sendable {
        private let lock = NSLock()
        private var times: [Double] = []
        private var frames: [(Double, Double, Int)] = []
        func complete(_ time: Double, _ duration: Double, _ calls: Int) {
            lock.withLock { frames.append((time, duration, calls)) }
        }
        func completed() -> [(Double, Double, Int)] { lock.withLock { frames } }
        func append(_ time: Double) { lock.withLock { times.append(time) } }
        func read() -> [Double] { lock.withLock { times } }
    }

    private static func live(rect: CGRect, data: Data, art: CGImage?, start: Double, seconds: Double) throws {
        NSApp.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "MelismaStage · Presentation benchmark"
        let stage = MelismaStageView(frame: rect)
        window.contentView = stage
        window.center()
        stage.artwork = art
        stage.isPlaying = true
        let view = stage.lyricsView
        view.setPointerInteractionSuppressed(true)
        let times = Times()
        view.observePresentation({ times.append($0) }, completed: { times.complete($0, $1, $2) })
        window.orderFrontRegardless()
        try view.load(ttml: data, time: start, playing: true)
        let begin = CACurrentMediaTime() + 1
        let hz = window.screen?.maximumFramesPerSecond ?? 60
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 1.5) {
            NSApp.stop(nil)
            if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                             timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
                NSApp.postEvent(event, atStart: true)
            }
        }
        NSApp.run()
        window.orderOut(nil)
        let samples = times.read().filter { $0 >= begin && $0 < begin + seconds }.sorted()
        let frames = times.completed().filter { $0.0 >= begin && $0.0 < begin + seconds }
        guard samples.count > 1, !frames.isEmpty else { throw Failure.noPresentation }
        let intervals = zip(samples, samples.dropFirst()).map { ($1 - $0) * 1000 }
        var intervalStats = stats(intervals)
        intervalStats.removeValue(forKey: "over60")
        intervalStats.removeValue(forKey: "over120")
        try report(["mode": "present", "maximumHz": hz, "seconds": seconds, "presented": samples.count,
                    "gpuMS": stats(frames.map { $0.1 }), "meanLyricsDraws": Double(frames.reduce(0) { $0 + $1.2 }) / Double(frames.count),
                    "intervalMS": intervalStats, "gaps": intervals.filter { $0 > 1500.0 / Double(hz) }.count])
    }
}
#endif
