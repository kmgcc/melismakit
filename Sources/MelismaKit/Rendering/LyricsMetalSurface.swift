import Metal
import QuartzCore

/// Main-thread owner of the render queue and its drawable destination.
/// The view supplies scene state; only the queue encodes Metal commands.
@MainActor
final class LyricsMetalSurface {
    let atlas: GlyphAtlas
    let queue: MetalRenderQueue
    private let renderer: LyricsMetalRenderer
    private let ownLayer: CAMetalLayer
    private var externalLayer: CAMetalLayer?
    private var presentedSize = CGSize.zero
    private var description: LyricsSceneDescription?
    private(set) var lastSnapshot: LyricsRenderSnapshot?
    var isExternal: Bool { externalLayer != nil }

    init?(layer: CAMetalLayer, scale: Double, cache: GlyphCache) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let atlas = GlyphAtlas(device: device, cache: cache),
              let renderer = try? LyricsMetalRenderer(device: device, atlas: atlas) else { return nil }
        layer.isOpaque = false
        layer.framebufferOnly = true
        layer.pixelFormat = LyricsMetalRenderer.colorPixelFormat
        layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        layer.contentsScale = scale
        layer.device = device
        ownLayer = layer
        self.atlas = atlas
        self.renderer = renderer
        queue = MetalRenderQueue(layer: layer, renderer: renderer)
    }

    func remember(_ scene: LyricsSceneDescription, snapshot: LyricsRenderSnapshot) {
        description = scene
        lastSnapshot = snapshot
    }

    func submit(_ snapshot: LyricsRenderSnapshot) {
        let layer = externalLayer ?? ownLayer
        if presentedSize != snapshot.size || layer.drawableSize != snapshot.pixelSize ||
            layer.contentsScale != snapshot.drawableScale {
            if queue.submitResized(snapshot) { presentedSize = snapshot.size }
        } else {
            queue.submit(snapshot)
        }
    }

    func attach(layer: CAMetalLayer, encode: @escaping (MTLCommandBuffer, MTLTexture, Double) -> Bool) {
        externalLayer = layer
        presentedSize = .zero
        queue.sync {
            queue.presentationLayer = layer
            queue.encodeBackdrop = encode
        }
    }

    func detach() {
        externalLayer = nil
        presentedSize = .zero
        queue.sync {
            queue.presentationLayer = ownLayer
            queue.encodeBackdrop = nil
        }
    }

    func releaseResources() {
        queue.pause()
        queue.waitUntilIdle()
        queue.sync { renderer.releaseResources() }
        atlas.reset()
        description = nil
        lastSnapshot = nil
        presentedSize = .zero
    }

    private func captureSnapshot(groups: [GroupNode]) -> LyricsRenderSnapshot? {
        guard var scene = description else { return nil }
        if scene.backdrop == nil { scene.backdrop = LyricsColor(0.055, 0.075, 0.12) }
        // Reserve missing masks, including the footer, before freezing the frame.
        _ = LyricsSceneComposer.snapshot(groups: groups, description: scene, atlas: atlas)
        atlas.flush()
        return LyricsSceneComposer.snapshot(groups: groups, description: scene, atlas: atlas)
    }

    func capture(groups: [GroupNode], scale: Double) -> CGImage? {
        guard let snapshot = captureSnapshot(groups: groups) else { return nil }
        return queue.sync { renderer.renderToCGImage(snapshot: snapshot, scale: scale) }
    }

    #if os(macOS)
    /// Keep the reference pool independent while sharing the exact same
    /// glyph placements and atlas UVs. The cached draw completes its blits first.
    func makeComparison() throws -> ([GroupNode]) -> (CGImage, CGImage, Int)? {
        let reference = try LyricsMetalRenderer(device: renderer.device, atlas: atlas)
        return { [weak self] groups in
            guard let self, var snapshot = self.captureSnapshot(groups: groups) else { return nil }
            return self.queue.sync {
                guard let cached = self.renderer.renderToCGImage(snapshot: snapshot, scale: 2) else { return nil }
                snapshot.cacheBlur = false
                guard let fresh = reference.renderToCGImage(snapshot: snapshot, scale: 2) else { return nil }
                return (fresh, cached, self.renderer.rowPool.hits)
            }
        }
    }

    func measure(target: MTLTexture, backdrop: ((MTLCommandBuffer) -> Bool)?)
        -> (gpuMS: Double, encodeMS: Double, draws: Int, hits: Int, bytes: Int, glow: Int)? {
        guard let snapshot = lastSnapshot else { return nil }
        queue.waitUntilIdle()
        return queue.sync {
            let start = CACurrentMediaTime()
            guard let buffer = renderer.commandQueueHandle.makeCommandBuffer(),
                  backdrop?(buffer) != false,
                  renderer.encode(snapshot, target: target, commandBuffer: buffer, loadExisting: backdrop != nil)
            else { return nil }
            buffer.commit()
            let elapsed = (CACurrentMediaTime() - start) * 1000
            buffer.waitUntilCompleted()
            guard buffer.status == .completed else { return nil }
            return ((buffer.gpuEndTime - buffer.gpuStartTime) * 1000, elapsed, renderer.lastDrawCalls,
                    renderer.rowPool.hits, renderer.rowPool.bytes, snapshot.glowGlyphs.count)
        }
    }
    #endif
}
