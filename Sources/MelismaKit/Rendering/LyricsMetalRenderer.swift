// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import CoreGraphics
import Foundation
import Metal

/// Encodes the lyrics render passes for one snapshot.
///
/// The renderer owns every GPU resource but no scheduling: it is always driven
/// from the serial `MetalRenderQueue`, never from the main thread. A frame is
/// encoded as:
///
/// 1. atlas blits for masks rasterised since the previous frame;
/// 2. the blurred rows drawn once into a half-resolution `L0`;
/// 3. a Dual Kawase downsample chain `L0 → L1 → L2 → L3 → L4`;
/// 4. the canvas pass: clearer → blurred-row composites → sharp glyphs →
///    additive glyphs → emphasis glow → analytic shapes;
/// 5. the footer glyphs.
///
/// `plusLighter` rows use a dedicated additive pipeline, so the hardware blend
/// state matches what the shader computed for the ink.
final class LyricsMetalRenderer {
    static let colorPixelFormat: MTLPixelFormat = .rgba16Float

    let device: MTLDevice
    let glyphCache: GlyphCache
    let atlas: GlyphAtlas?

    private let commandQueue: MTLCommandQueue
    private let pipelines: LyricsMetalPipelines
    /// Apple GPUs can read the framebuffer in the fragment shader, which is what
    /// makes blend modes other than source-over possible on one canvas.
    private let supportsFramebufferFetch: Bool
    private let presentPipelines: [MTLPixelFormat: MTLRenderPipelineState]
    private var intermediates: Intermediates?
    private var arenas: [FrameArena] = [FrameArena(), FrameArena(), FrameArena(), FrameArena()]
    private var ringIndex = 0
    private let lock = NSLock()
    /// Draw calls encoded for the most recent frame (Performance HUD).
    private(set) var lastDrawCalls = 0

    /// Radius in points approximated by each Kawase level (`L0` is half res).
    private static let levelRadii: [Double] = [0.9, 2.4, 5.4, 11.5, 23.0]

    private struct Intermediates {
        var width: Int
        var height: Int
        /// Per-row blur scratch: source / ping-pong pair, full drawable size.
        var blur: [MTLTexture]
        /// Emphasis glow pyramid: 1/2, 1/4, 1/8.
        var glow: [MTLTexture]
    }

    /// Bump allocator for one frame's instance data.
    ///
    /// Each draw call must read its own slice: the GPU consumes the buffer long
    /// after the CPU encoded the frame, so reusing one buffer for every draw
    /// would render the last batch repeatedly.
    private final class FrameArena {
        var buffer: MTLBuffer?
        var capacity = 0
        var offset = 0

        func reset() { offset = 0 }

        func allocate(device: MTLDevice, bytes: Int) -> (MTLBuffer, Int)? {
            let aligned = (offset + 255) & ~255
            let needed = aligned + bytes
            if buffer == nil || capacity < needed {
                let newCapacity = max(needed, 64 * 1024)
                guard let created = device.makeBuffer(length: newCapacity, options: .storageModeShared) else { return nil }
                created.label = "MelismaKit.InstanceArena"
                buffer = created
                capacity = newCapacity
                offset = 0
            }
            guard let buffer else { return nil }
            let start = ((offset + 255) & ~255)
            offset = start + bytes
            return (buffer, start)
        }
    }

    enum RendererError: Error {
        case pipeline
    }

    init(device: MTLDevice, cache: GlyphCache, atlas: GlyphAtlas?) throws {
        guard let queue = device.makeCommandQueue() else { throw RendererError.pipeline }
        self.device = device
        self.commandQueue = queue
        self.glyphCache = cache
        self.atlas = atlas
        self.supportsFramebufferFetch = device.supportsFamily(.apple7)
        pipelines = try LyricsMetalPipelines.make(device: device, colorFormat: Self.colorPixelFormat)
        var present: [MTLPixelFormat: MTLRenderPipelineState] = [:]
        for format in [MTLPixelFormat.bgra8Unorm, .rgba8Unorm] {
            if let state = try? LyricsMetalPipelines.makePresent(device: device, colorFormat: format) {
                present[format] = state
            }
        }
        presentPipelines = present
    }

    var commandQueueHandle: MTLCommandQueue { commandQueue }

    func nextRingIndex() -> Int {
        lock.lock(); defer { lock.unlock() }
        ringIndex = (ringIndex + 1) % arenas.count
        return ringIndex
    }

    // MARK: - Encoding

    /// Encodes every pass for `snapshot` into `commandBuffer`, targeting `target`.
    func encode(_ snapshot: LyricsRenderSnapshot, target: MTLTexture, commandBuffer: MTLCommandBuffer, loadExisting: Bool = false, arenaSlot: Int? = nil) {
        lastDrawCalls = 0
        let arenaIndex = arenaSlot ?? ringIndex
        let arena = arenas[arenaIndex % arenas.count]
        arena.reset()
        uploadAtlas(commandBuffer: commandBuffer)
        let size = CGSize(width: target.width, height: target.height)
        guard size.width >= 1, size.height >= 1 else { return }
        let intermediates = intermediates(for: size)
        // 1. Clear the canvas and draw the hover pills behind every row.
        encodeCanvasPrologue(snapshot, target: target, commandBuffer: commandBuffer, loadExisting: loadExisting, arena: arena)
        // 2. Each blurred row is blurred on its own and composited straight over
        //    the canvas, so rows can never bleed into one another.
        encodeBlurredRows(snapshot, target: target, intermediates: intermediates, commandBuffer: commandBuffer, arena: arena, overBackdrop: loadExisting)
        // 3. Emphasis glow renders into its own pyramid before the main pass.
        encodeGlow(snapshot, intermediates: intermediates, commandBuffer: commandBuffer, arena: arena)
        // 4. Sharp glyphs, glow composite, overlays and footer.
        encodeCanvas(snapshot, target: target, intermediates: intermediates, commandBuffer: commandBuffer, arena: arena, overBackdrop: loadExisting)
    }

    // MARK: Atlas uploads

    private func uploadAtlas(commandBuffer: MTLCommandBuffer) {
        guard let atlas else { return }
        let pages = atlas.pageTextures
        guard !pages.isEmpty else { return }
        let uploads = atlas.takeUploads()
        guard !uploads.isEmpty, let blit = commandBuffer.makeBlitCommandEncoder() else { return }
        blit.label = "Lyrics.AtlasUpload"
        for upload in uploads {
            guard pages.indices.contains(upload.page) else { continue }
            let page = pages[upload.page]
            let pageSize = page.width
            guard let source = atlas.stagingBuffer(at: upload.page) else { continue }
            blit.copy(
                from: source,
                sourceOffset: upload.y * pageSize + upload.x,
                sourceBytesPerRow: pageSize,
                sourceBytesPerImage: pageSize * pageSize,
                sourceSize: MTLSize(width: upload.width, height: upload.height, depth: 1),
                to: page,
                destinationSlice: 0,
                destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: upload.x, y: upload.y, z: 0)
            )
        }
        blit.endEncoding()
    }

    // MARK: Blurred rows

    /// Blurs one row at a time into a full-resolution scratch pair.
    ///
    /// A row owns its own source content, so a strong radius cannot pull the
    /// neighbouring row into the composite, and the halo is never clipped by the
    /// line box.
    private func encodeBlurredRows(_ snapshot: LyricsRenderSnapshot, target: MTLTexture, intermediates: Intermediates, commandBuffer: MTLCommandBuffer, arena: FrameArena, overBackdrop: Bool) {
        guard !snapshot.blurRows.isEmpty, intermediates.blur.count >= 2 else { return }
        let uniforms = canvasUniforms(snapshot)
        let offset = CGPoint(x: CGFloat(uniforms.contentOffset.x), y: CGFloat(uniforms.contentOffset.y))
        let scale = CGFloat(target.width) / max(1, snapshot.size.width)
        let source = intermediates.blur[0]
        let temp = intermediates.blur[1]

        for row in snapshot.blurRows where !row.glyphRange.isEmpty {
            let glyphs = Array(snapshot.blurGlyphs[row.glyphRange])
            guard !glyphs.isEmpty else { continue }
            let sampleRect = row.rect.offsetBy(dx: offset.x, dy: offset.y)
            let scissor = Self.scissor(for: sampleRect, scale: scale, texture: source)
            guard scissor.width > 0, scissor.height > 0 else { continue }

            if let encoder = renderEncoder(commandBuffer: commandBuffer, target: source, clear: false, discard: true, scissor: scissor) {
                encoder.label = "Lyrics.Blur.Source"
                drawFill(rect: sampleRect, encoder: encoder, uniforms: uniforms)
                encoder.setRenderPipelineState(pipelines.glyphPremultiplied)
                drawGlyphs(glyphs, encoder: encoder, uniforms: uniforms, pipeline: pipelines.glyphPremultiplied, arena: arena)
                encoder.endEncoding()
            }

            let sigma = Float(row.blurRadius * Double(scale)) * 0.8 / 1.4142135
            rowBlurPass(source: source, target: temp, rect: sampleRect, sigma: sigma, axis: SIMD2<Float>(1, 0), canvas: uniforms, commandBuffer: commandBuffer, label: "Lyrics.Blur.H")
            rowBlurPass(source: temp, target: source, rect: sampleRect, sigma: sigma, axis: SIMD2<Float>(0, 1), canvas: uniforms, commandBuffer: commandBuffer, label: "Lyrics.Blur.V")

            if let encoder = renderEncoder(commandBuffer: commandBuffer, target: target, clear: false, scissor: scissor) {
                encoder.label = "Lyrics.Blur.Composite"
                var rect = SIMD4<Float>(Float(sampleRect.minX), Float(sampleRect.minY), Float(sampleRect.width), Float(sampleRect.height))
                var uniforms = uniforms
                uniforms.contentOffset = .zero
                encoder.setVertexBytes(&rect, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
                encoder.setFragmentTexture(source, index: 0)
                if usesBlendPass(snapshot, overBackdrop: overBackdrop) {
                    let mode = snapshot.surfaceBlend
                    var blend = BlendUniforms(mode: mode.gpuIndex, pad0: 0, pad1: 0, pad2: 0)
                    var opacity = row.opacity
                    encoder.setRenderPipelineState(pipelines.blurCompositeBlend)
                    encoder.setFragmentBytes(&opacity, length: MemoryLayout<Float>.stride, index: 0)
                    encoder.setFragmentBytes(&blend, length: MemoryLayout<BlendUniforms>.stride, index: 1)
                } else {
                    var composite = BlurCompositeUniforms(mixLevel: 0, opacity: row.opacity, pad: .zero)
                    encoder.setRenderPipelineState(row.additive ? pipelines.blurCompositeAdditive : pipelines.blurComposite)
                    encoder.setFragmentTexture(source, index: 1)
                    encoder.setFragmentBytes(&composite, length: MemoryLayout<BlurCompositeUniforms>.stride, index: 0)
                }
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                encoder.endEncoding()
                lastDrawCalls += 1
            }
        }
    }

    private func rowBlurPass(
        source: MTLTexture,
        target: MTLTexture,
        rect: CGRect,
        sigma: Float,
        axis: SIMD2<Float>,
        canvas: CanvasUniforms,
        commandBuffer: MTLCommandBuffer,
        label: String
    ) {
        let spacing = max(1, sigma * 0.75)
        var weights = Self.gaussianWeights(sigma: sigma, spacing: spacing)
        let canvasSize = CGSize(width: CGFloat(canvas.canvas.x), height: CGFloat(canvas.canvas.y))
        let uvMin = SIMD2<Float>(
            Float(max(0, rect.minX) / max(1, canvasSize.width)),
            Float(max(0, rect.minY) / max(1, canvasSize.height))
        )
        let uvMax = SIMD2<Float>(
            Float(min(canvasSize.width, rect.maxX) / max(1, canvasSize.width)),
            Float(min(canvasSize.height, rect.maxY) / max(1, canvasSize.height))
        )
        var blur = RowBlurUniforms(
            direction: axis,
            spacing: spacing,
            sigma: sigma,
            uvMin: uvMin,
            uvMax: uvMax
        )
        let scissor = Self.scissor(for: rect, scale: CGFloat(target.width) / max(1, CGFloat(canvas.canvas.x)), texture: target)
        guard scissor.width > 0, scissor.height > 0,
              let encoder = renderEncoder(commandBuffer: commandBuffer, target: target, clear: false, discard: true, scissor: scissor) else { return }
        encoder.label = label
        drawFill(rect: rect, encoder: encoder, uniforms: canvas)
        encoder.setRenderPipelineState(pipelines.rowBlur)
        var r = SIMD4<Float>(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height))
        var value = canvas
        value.contentOffset = .zero
        encoder.setVertexBytes(&r, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.setVertexBytes(&value, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentBytes(&blur, length: MemoryLayout<RowBlurUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&weights, length: MemoryLayout<Float>.stride * weights.count, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        lastDrawCalls += 1
    }

    private static func gaussianWeights(sigma: Float, spacing: Float) -> [Float] {
        let taps = 9
        var weights = [Float](repeating: 0, count: taps)
        let s = max(0.35, sigma)
        for index in 0..<taps {
            let x = Float(index - taps / 2) * spacing
            weights[index] = exp(-0.5 * (x * x) / (s * s))
        }
        let total = weights.reduce(0, +)
        return weights.map { $0 / max(total, 1e-5) }
    }

    private static func scissor(for rect: CGRect, scale: CGFloat, texture: MTLTexture) -> MTLScissorRect {
        guard rect.minX.isFinite, rect.minY.isFinite, rect.width.isFinite, rect.height.isFinite,
              scale.isFinite, scale > 0
        else { return MTLScissorRect(x: 0, y: 0, width: 0, height: 0) }
        let x = Int((max(0, rect.minX) * scale).rounded(.down))
        let y = Int((max(0, rect.minY) * scale).rounded(.down))
        let maxX = min(texture.width, Int((rect.maxX * scale).rounded(.up)))
        let maxY = min(texture.height, Int((rect.maxY * scale).rounded(.up)))
        return MTLScissorRect(x: x, y: y, width: max(0, maxX - x), height: max(0, maxY - y))
    }

    private func downsample(source: MTLTexture, target: MTLTexture, commandBuffer: MTLCommandBuffer, uniforms: CanvasUniforms, label: String) {
        // Always clear: the fullscreen pass overwrites every pixel, and loading
        // a freshly allocated private texture would read undefined memory.
        guard let encoder = renderEncoder(commandBuffer: commandBuffer, target: target, clear: true) else { return }
        encoder.label = label
        encoder.setRenderPipelineState(pipelines.downsample)
        encoder.setFragmentTexture(source, index: 0)
        drawFullCanvas(encoder: encoder, uniforms: uniforms)
        encoder.endEncoding()
    }

    // MARK: Glow

    private func encodeGlow(_ snapshot: LyricsRenderSnapshot, intermediates: Intermediates, commandBuffer: MTLCommandBuffer, arena: FrameArena) {
        guard !snapshot.glowGlyphs.isEmpty else { return }
        let uniforms = canvasUniforms(snapshot)
        if let encoder = renderEncoder(commandBuffer: commandBuffer, target: intermediates.glow[0], clear: true) {
            encoder.label = "Lyrics.Glow.Source"
            encoder.setRenderPipelineState(pipelines.glyphPremultiplied)
            drawGlyphs(snapshot.glowGlyphs, encoder: encoder, uniforms: uniforms, pipeline: pipelines.glyphPremultiplied, arena: arena)
            encoder.endEncoding()
        }
        guard intermediates.glow.count >= 3 else { return }
        downsample(source: intermediates.glow[0], target: intermediates.glow[1], commandBuffer: commandBuffer, uniforms: uniforms, label: "Lyrics.Glow.Down.1")
        downsample(source: intermediates.glow[1], target: intermediates.glow[2], commandBuffer: commandBuffer, uniforms: uniforms, label: "Lyrics.Glow.Down.2")
    }

    // MARK: Canvas

    /// Clears the canvas (or loads the host backdrop) and draws the hover pills.
    private func encodeCanvasPrologue(_ snapshot: LyricsRenderSnapshot, target: MTLTexture, commandBuffer: MTLCommandBuffer, loadExisting: Bool, arena: FrameArena) {
        guard let encoder = renderEncoder(
            commandBuffer: commandBuffer,
            target: target,
            clear: !loadExisting,
            backdrop: snapshot.backdrop
        ) else { return }
        encoder.label = "Lyrics.Canvas.Prologue"
        drawShapes(snapshot.pills, encoder: encoder, uniforms: canvasUniforms(snapshot))
        encoder.endEncoding()
    }

    private func usesBlendPass(_ snapshot: LyricsRenderSnapshot, overBackdrop: Bool) -> Bool {
        overBackdrop && supportsFramebufferFetch && snapshot.surfaceBlend != .normal
    }

    private func encodeCanvas(_ snapshot: LyricsRenderSnapshot, target: MTLTexture, intermediates: Intermediates, commandBuffer: MTLCommandBuffer, arena: FrameArena, overBackdrop: Bool) {
        guard let encoder = renderEncoder(commandBuffer: commandBuffer, target: target, clear: false) else { return }
        encoder.label = "Lyrics.Canvas"
        let uniforms = canvasUniforms(snapshot)

        // 1. Sharp glyphs.
        var blend = BlendUniforms(mode: snapshot.surfaceBlend.gpuIndex, pad0: 0, pad1: 0, pad2: 0)
        if usesBlendPass(snapshot, overBackdrop: overBackdrop) {
            encoder.setRenderPipelineState(pipelines.glyphBlend)
            encoder.setFragmentBytes(&blend, length: MemoryLayout<BlendUniforms>.stride, index: 1)
            drawGlyphs(snapshot.glyphs, encoder: encoder, uniforms: uniforms, pipeline: pipelines.glyphBlend, arena: arena)
            if !snapshot.additiveGlyphs.isEmpty {
                encoder.setRenderPipelineState(pipelines.glyphBlendAdditive)
                encoder.setFragmentBytes(&blend, length: MemoryLayout<BlendUniforms>.stride, index: 1)
                drawGlyphs(snapshot.additiveGlyphs, encoder: encoder, uniforms: uniforms, pipeline: pipelines.glyphBlendAdditive, arena: arena)
            }
        } else {
            encoder.setRenderPipelineState(pipelines.glyphStraight)
            drawGlyphs(snapshot.glyphs, encoder: encoder, uniforms: uniforms, pipeline: pipelines.glyphStraight, arena: arena)
            if !snapshot.additiveGlyphs.isEmpty {
                encoder.setRenderPipelineState(pipelines.glyphAdditive)
                drawGlyphs(snapshot.additiveGlyphs, encoder: encoder, uniforms: uniforms, pipeline: pipelines.glyphAdditive, arena: arena)
            }
        }

        // 2. Emphasis glow, additively blended.
        if !snapshot.glowGlyphs.isEmpty {
            encoder.setRenderPipelineState(pipelines.glowComposite)
            var rect = SIMD4<Float>(0, 0, Float(snapshot.size.width), Float(snapshot.size.height))
            var glowUniforms = GlowCompositeUniforms(intensity: 1, mix: min(1, max(0, Float((snapshot.glowRadius - 6) / 14))))
            var glowCanvas = uniforms
            // The glow texture already stores the offset-applied image.
            glowCanvas.contentOffset = .zero
            encoder.setVertexBytes(&rect, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.setVertexBytes(&glowCanvas, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
            encoder.setFragmentTexture(intermediates.glow[1], index: 0)
            encoder.setFragmentTexture(intermediates.glow[2], index: 1)
            encoder.setFragmentBytes(&glowUniforms, length: MemoryLayout<GlowCompositeUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            lastDrawCalls += 1
        }

        // 3. Overlay shapes (interlude dots) and the footer.
        drawShapes(snapshot.overlays, encoder: encoder, uniforms: uniforms)
        if !snapshot.footerGlyphs.isEmpty {
            encoder.setRenderPipelineState(pipelines.glyphStraight)
            drawGlyphs(snapshot.footerGlyphs, encoder: encoder, uniforms: uniforms, pipeline: pipelines.glyphStraight, arena: arena)
        }
        encoder.endEncoding()
    }

    // MARK: Draw helpers

    private func drawGlyphs(_ instances: [GlyphInstance], encoder: MTLRenderCommandEncoder, uniforms: CanvasUniforms, pipeline: MTLRenderPipelineState, arena: FrameArena) {
        var uniforms = uniforms
        guard let atlas, !instances.isEmpty else { return }
        let pages = atlas.pageTextures
        guard !pages.isEmpty else { return }
        // Instances are bucketed by atlas page: each page is a separate texture.
        var buckets: [[GlyphInstance]] = Array(repeating: [], count: pages.count)
        for instance in instances {
            let page = Int(instance.params.y)
            if buckets.indices.contains(page) {
                buckets[page].append(instance)
            } else {
                buckets[0].append(instance)
            }
        }
        for (page, bucket) in buckets.enumerated() where !bucket.isEmpty {
            guard let (buffer, offset) = appendInstances(bucket, arena: arena) else { continue }
            encoder.setVertexBuffer(buffer, offset: offset, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
            encoder.setFragmentTexture(pages[page], index: 0)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<CanvasUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: bucket.count)
            lastDrawCalls += 1
        }
    }

    private func drawShapes(_ shapes: [ShapeDraw], encoder: MTLRenderCommandEncoder, uniforms: CanvasUniforms) {
        var uniforms = uniforms
        guard !shapes.isEmpty else { return }
        encoder.setRenderPipelineState(pipelines.shape)
        for shape in shapes {
            var rect = SIMD4<Float>(
                Float(shape.rect.minX), Float(shape.rect.minY),
                Float(max(0, shape.rect.width)), Float(max(0, shape.rect.height))
            )
            var shapeUniforms = ShapeUniforms(
                color: shape.color,
                params: SIMD4<Float>(shape.cornerRadius, shape.isCircle ? 1 : 0, shape.opacity, 0)
            )
            encoder.setVertexBytes(&rect, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
            encoder.setFragmentBytes(&shapeUniforms, length: MemoryLayout<ShapeUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            lastDrawCalls += 1
        }
    }

    /// Writes transparent black over `rect` so a discarded scratch texture only
    /// contains the current row.
    private func drawFill(rect: CGRect, encoder: MTLRenderCommandEncoder, uniforms: CanvasUniforms) {
        encoder.setRenderPipelineState(pipelines.fill)
        var value = uniforms
        value.contentOffset = .zero
        var r = SIMD4<Float>(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height))
        var color = SIMD4<Float>(0, 0, 0, 0)
        encoder.setVertexBytes(&r, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.setVertexBytes(&value, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
        encoder.setFragmentBytes(&color, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        lastDrawCalls += 1
    }

    private func drawFullCanvas(encoder: MTLRenderCommandEncoder, uniforms: CanvasUniforms) {
        var uniforms = uniforms
        var rect = SIMD4<Float>(0, 0, Float(uniforms.canvas.x), Float(uniforms.canvas.y))
        var value = uniforms
        value.contentOffset = .zero
        encoder.setVertexBytes(&rect, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.setVertexBytes(&value, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        lastDrawCalls += 1
    }

    private func canvasUniforms(_ snapshot: LyricsRenderSnapshot) -> CanvasUniforms {
        CanvasUniforms(
            canvas: SIMD2<Float>(Float(snapshot.size.width), Float(snapshot.size.height)),
            contentOffset: SIMD2<Float>(Float(snapshot.contentOffset.x), Float(snapshot.contentOffset.y)),
            contentOpacity: snapshot.contentOpacity
        )
    }

    // MARK: Encoders and textures

    private func renderEncoder(commandBuffer: MTLCommandBuffer, target: MTLTexture, clear: Bool, discard: Bool = false, scissor: MTLScissorRect? = nil, backdrop: SIMD4<Float>? = nil) -> MTLRenderCommandEncoder? {
        let descriptor = MTLRenderPassDescriptor()
        let attachment = descriptor.colorAttachments[0]!
        attachment.texture = target
        if discard {
            attachment.loadAction = .dontCare
            attachment.storeAction = .store
        } else if !clear {
            attachment.loadAction = .load
            attachment.storeAction = .store
        } else if clear {
            attachment.loadAction = .clear
            let color = backdrop ?? SIMD4<Float>(0, 0, 0, 0)
            attachment.clearColor = MTLClearColor(
                red: Double(color.x),
                green: Double(color.y),
                blue: Double(color.z),
                alpha: Double(color.w)
            )
            attachment.storeAction = .store
        } else {
            attachment.loadAction = .dontCare
            attachment.storeAction = .store
        }
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return nil }
        if let scissor {
            encoder.setScissorRect(scissor)
        }
        return encoder
    }

    private func intermediates(for size: CGSize) -> Intermediates {
        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())
        if let intermediates, intermediates.width == width, intermediates.height == height {
            return intermediates
        }
        func make(_ width: Int, _ height: Int, _ label: String) -> MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float,
                width: max(1, width),
                height: max(1, height),
                mipmapped: false
            )
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            let texture = device.makeTexture(descriptor: descriptor)!
            texture.label = label
            return texture
        }
        let created = Intermediates(
            width: width,
            height: height,
            blur: [
                make(width, height, "Lyrics.Blur.A"),
                make(width, height, "Lyrics.Blur.B"),
            ],
            glow: [
                make(max(1, width / 2), max(1, height / 2), "Lyrics.Glow.1"),
                make(max(1, width / 4), max(1, height / 4), "Lyrics.Glow.2"),
                make(max(1, width / 8), max(1, height / 8), "Lyrics.Glow.3"),
            ]
        )
        intermediates = created
        return created
    }

    private func appendInstances(_ instances: [GlyphInstance], arena: FrameArena) -> (MTLBuffer, Int)? {
        let bytes = MemoryLayout<GlyphInstance>.stride * max(1, instances.count)
        guard let (buffer, offset) = arena.allocate(device: device, bytes: bytes) else { return nil }
        let destination = buffer.contents().advanced(by: offset)
        instances.withUnsafeBytes { source in
            guard let base = source.baseAddress else { return }
            destination.copyMemory(from: base, byteCount: bytes)
        }
        return (buffer, offset)
    }

    // MARK: Offscreen capture

    /// Renders `snapshot` into an offscreen texture and returns it as a `CGImage`.
    func renderToCGImage(snapshot: LyricsRenderSnapshot, scale: CGFloat) -> CGImage? {
        let width = max(1, Int((snapshot.size.width * scale).rounded()))
        let height = max(1, Int((snapshot.size.height * scale).rounded()))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.colorPixelFormat,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let target = device.makeTexture(descriptor: descriptor) else { return nil }
        target.label = "Lyrics.Snapshot"

        let copyDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        copyDescriptor.usage = [.renderTarget, .shaderRead]
        copyDescriptor.storageMode = .shared
        guard let shared = device.makeTexture(descriptor: copyDescriptor),
              let present = presentPipelines[.bgra8Unorm],
              let commandBuffer = commandQueue.makeCommandBuffer()
        else { return nil }
        shared.label = "Lyrics.Snapshot.Shared"

        encode(snapshot, target: target, commandBuffer: commandBuffer, arenaSlot: arenas.count - 1)

        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: {
            let descriptor = MTLRenderPassDescriptor()
            let attachment = descriptor.colorAttachments[0]!
            attachment.texture = shared
            attachment.loadAction = .clear
            attachment.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            attachment.storeAction = .store
            return descriptor
        }()) {
            encoder.setRenderPipelineState(present)
            var rect = SIMD4<Float>(0, 0, Float(snapshot.size.width), Float(snapshot.size.height))
            var uniforms = canvasUniforms(snapshot)
            uniforms.contentOffset = .zero
            encoder.setVertexBytes(&rect, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
            encoder.setFragmentTexture(target, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            encoder.endEncoding()
        }
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        let first = [UInt8](repeating: 0, count: 4)
        var sharedPixel = first
        sharedPixel.withUnsafeMutableBytes { raw in
            shared.getBytes(raw.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0)
        }

        return Self.makeCGImage(from: shared, width: width, height: height)
    }

    private static func makeCGImage(from texture: MTLTexture, width: Int, height: Int) -> CGImage? {
        let bytesPerRow = width * 4
        let byteCount = bytesPerRow * height
        guard let buffer = malloc(byteCount) else { return nil }
        defer { free(buffer) }
        texture.getBytes(
            buffer,
            bytesPerRow: bytesPerRow,
            from: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0
        )
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        guard let destination = context.data else { return nil }
        destination.copyMemory(from: buffer, byteCount: byteCount)
        return context.makeImage()
    }
}

// MARK: - GPU uniform mirrors

struct CanvasUniforms {
    var canvas: SIMD2<Float>
    var contentOffset: SIMD2<Float>
    var contentOpacity: Float
    var pad0: Float = 0
    var pad1: Float = 0
    var pad2: Float = 0
}

struct BlurCompositeUniforms {
    var mixLevel: Float
    var opacity: Float
    var pad: SIMD2<Float>
}

struct GlowCompositeUniforms {
    var intensity: Float
    var mix: Float
    var pad0: Float = 0
    var pad1: Float = 0
}

struct BlendUniforms {
    var mode: Int32
    var pad0: Float
    var pad1: Float
    var pad2: Float
}

struct RowBlurUniforms {
    var direction: SIMD2<Float>
    var spacing: Float
    var sigma: Float
    var uvMin: SIMD2<Float>
    var uvMax: SIMD2<Float>
}

struct ShapeUniforms {
    var color: SIMD4<Float>
    var params: SIMD4<Float>
}
