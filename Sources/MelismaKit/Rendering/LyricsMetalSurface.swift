import Metal
import QuartzCore

/// Main-thread owner of the render queue and its drawable destination.
/// The view supplies scene state; only the queue encodes Metal commands.
@MainActor
final class LyricsMetalSurface {
    let atlas: GlyphAtlas
    let queue: MetalRenderQueue
    private let renderer: LyricsMetalRenderer
    var device: MTLDevice { renderer.device }
    private let ownLayer: CAMetalLayer
    private var externalLayer: CAMetalLayer?
    /// Hosts the drawables while `visibleRect` is set, above the view's own
    /// layer. The view keeps its backing layer, bounds and hit testing.
    private(set) var croppedLayer: CAMetalLayer?
    private var visibleCanvas = VisibleCanvas()
    /// The view's own layer may hold screen-sized drawables.
    private var ownLayerHoldsDrawables = false
    private var presentedSize = CGSize.zero
    private var presentedPixels: PixelRect?
    private var description: LyricsSceneDescription?
    private(set) var lastSnapshot: LyricsRenderSnapshot?
    var isExternal: Bool { externalLayer != nil }
    /// In view points. Ignored while an external layer owns the drawable.
    var visibleRect: CGRect?
    /// 8-bit drawables for the layers of this view. External layers keep the
    /// format their owner chose.
    private(set) var usesCompactDrawables = false
    /// An animated visible rect left spare canvas that a later frame trims.
    var isCanvasSettling: Bool { !isExternal && visibleRect != nil && visibleCanvas.isSettling }

    init?(layer: CAMetalLayer, scale: Double, cache: GlyphCache, compact: Bool = true) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let atlas = GlyphAtlas(device: device, cache: cache),
              let renderer = try? LyricsMetalRenderer(device: device, atlas: atlas) else { return nil }
        let usesCompact = compact && renderer.prepareCompactDrawables()
        Self.configure(layer, device: device, scale: scale, compact: usesCompact)
        ownLayer = layer
        self.atlas = atlas
        self.renderer = renderer
        usesCompactDrawables = usesCompact
        queue = MetalRenderQueue(layer: layer, renderer: renderer)
    }

    func setCompactDrawables(_ compact: Bool) {
        usesCompactDrawables = compact && queue.sync { renderer.prepareCompactDrawables() }
    }

    private static func setFormat(of layer: CAMetalLayer, compact: Bool) {
        layer.pixelFormat = compact ? LyricsMetalRenderer.compactPixelFormat : LyricsMetalRenderer.colorPixelFormat
        layer.colorspace = CGColorSpace(name: compact ? CGColorSpace.displayP3 : CGColorSpace.extendedLinearSRGB)
    }

    private static func configure(_ layer: CAMetalLayer, device: MTLDevice, scale: Double, compact: Bool) {
        layer.isOpaque = false
        layer.framebufferOnly = true
        setFormat(of: layer, compact: compact)
        layer.contentsScale = scale
        layer.device = device
    }

    func remember(_ scene: LyricsSceneDescription, snapshot: LyricsRenderSnapshot) {
        description = scene
        lastSnapshot = snapshot
    }

    func submit(_ snapshot: LyricsRenderSnapshot) {
        var frame = snapshot
        if !isExternal, let visibleRect {
            frame.visiblePixels = visibleCanvas.resolve(
                rect: visibleRect, size: frame.size, pixels: frame.pixelSize,
                scale: frame.drawableScale, now: frame.hostTime)
        } else {
            visibleCanvas.reset()
        }
        let layer = externalLayer ?? destination(cropped: frame.visiblePixels != nil)
        if presentedSize != frame.size || presentedPixels != frame.visiblePixels ||
            layer.drawableSize != frame.drawableSize || layer.contentsScale != frame.drawableScale {
            if queue.submitResized(frame, alongside: { [self] in settleLayers(for: frame) }) {
                presentedSize = frame.size
                presentedPixels = frame.visiblePixels
            }
        } else {
            queue.submit(frame)
        }
    }

    /// Points the queue at the layer this frame needs. The layer shown so far
    /// keeps its contents until the replacement has a drawable to present.
    private func destination(cropped: Bool) -> CAMetalLayer {
        let layer: CAMetalLayer
        if cropped {
            if croppedLayer == nil {
                let created = CAMetalLayer()
                Self.configure(created, device: device, scale: ownLayer.contentsScale, compact: usesCompactDrawables)
                // Not a view's backing layer, so it would animate implicitly.
                let still = NSNull()
                created.actions = ["contents": still, "bounds": still, "position": still,
                                   "contentsScale": still, "onOrderIn": still, "onOrderOut": still]
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                ownLayer.insertSublayer(created, at: 0)
                CATransaction.commit()
                croppedLayer = created
            }
            layer = croppedLayer!
        } else {
            ownLayerHoldsDrawables = true
            layer = ownLayer
        }
        if queue.presentationLayer !== layer {
            queue.sync { queue.presentationLayer = layer }
            presentedSize = .zero
        }
        let format = usesCompactDrawables ? LyricsMetalRenderer.compactPixelFormat : LyricsMetalRenderer.colorPixelFormat
        if layer.pixelFormat != format {
            // The caller presents a synchronous frame in the new format next.
            queue.sync { Self.setFormat(of: layer, compact: usesCompactDrawables) }
            presentedSize = .zero
        }
        return layer
    }

    /// Runs in the transaction that presents `frame` after a geometry change.
    private func settleLayers(for frame: LyricsRenderSnapshot) {
        guard !isExternal else { return }
        if let pixels = frame.visiblePixels {
            croppedLayer?.frame = pixels.points(in: frame.size, pixels: frame.pixelSize)
            releaseOwnDrawables()
        } else {
            removeCroppedLayer()
        }
    }

    private func removeCroppedLayer() {
        guard let layer = croppedLayer else { return }
        croppedLayer = nil
        if queue.presentationLayer === layer {
            queue.sync { queue.presentationLayer = ownLayer }
        }
        // Its drawables go away with the layer.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeFromSuperlayer()
        CATransaction.commit()
    }

    /// Replaces the contents of the view's own layer with one clear pixel.
    /// Must not run while a frame for that layer is being encoded.
    private func releaseOwnDrawables() {
        guard ownLayerHoldsDrawables else { return }
        ownLayerHoldsDrawables = false
        queue.discardDrawables(of: ownLayer)
        // Inside a transaction the host has open, Core Animation still holds
        // the previous surface until that commits. Discard once more then.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, !self.ownLayerHoldsDrawables else { return }
            self.queue.discardDrawables(of: self.ownLayer)
        }
    }

    func attach(layer: CAMetalLayer, encode: @escaping (MTLCommandBuffer, MTLTexture, Double) -> Bool) {
        removeCroppedLayer()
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
        removeCroppedLayer()
        releaseOwnDrawables()
        visibleCanvas.reset()
        atlas.reset()
        description = nil
        lastSnapshot = nil
        presentedSize = .zero
        presentedPixels = nil
    }

    private func captureSnapshot(groups: [GroupNode]) -> LyricsRenderSnapshot? {
        guard let scene = description else { return nil }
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
