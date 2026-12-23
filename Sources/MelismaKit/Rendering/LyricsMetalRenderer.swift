import CoreGraphics
import Foundation
import Metal

/// Encodes the lyrics render passes for one snapshot.
///
/// The renderer owns every GPU resource but no scheduling: it is always driven
/// through the serial `MetalRenderQueue`. A frame is
/// encoded as:
///
/// 1. atlas blits for masks rasterised since the previous frame;
/// 2. every blurred row drawn on its own and filtered at the resolution its
///    radius needs;
/// 3. the emphasis glow filtered with a continuous radial profile;
/// 4. the canvas pass: background → pills → blurred rows → emphasis glow → sharp glyphs → analytic shapes;
/// 5. the footer glyphs.
///
/// `plusLighter` rows use a dedicated additive pipeline, so the hardware blend
/// state matches what the shader computed for the ink.
final class LyricsMetalRenderer {
    /// Working format of the canvas and of every blur and glow texture.
    static let colorPixelFormat: MTLPixelFormat = .rgba16Float
    /// Format of a compact drawable. Only the finished canvas is written to it.
    static let compactPixelFormat: MTLPixelFormat = .bgra8Unorm

    let device: MTLDevice
    let atlas: GlyphAtlas?

    private let commandQueue: MTLCommandQueue
    /// The set that matches the target of the current frame.
    private var pipelines: LyricsMetalPipelines
    private let standardPipelines: LyricsMetalPipelines
    private var compactPipelines: LyricsMetalPipelines?
    /// Tile-only working canvas; it has no backing in system memory.
    private var tileCanvas: MTLTexture?
    /// Apple GPUs can read the framebuffer in the fragment shader, which is what
    /// makes blend modes other than source-over possible on one canvas.
    private let supportsFramebufferFetch: Bool
    private let presentPipeline: MTLRenderPipelineState?
    let rowPool: RowBlurPool
    private var pages: [MTLTexture] = []
    private var cachedGlow: (profile: GlowProfile, weights: [Float])?
    private var glowPyramid: [MTLTexture] = []
    private var frameArena = FrameArena()
    private var captureArena = FrameArena()
    /// Draw calls encoded for the most recent frame (Performance HUD).
    private(set) var lastDrawCalls = 0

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

    init(device: MTLDevice, atlas: GlyphAtlas?) throws {
        guard let queue = device.makeCommandQueue() else { throw RendererError.pipeline }
        self.device = device
        rowPool = RowBlurPool(device: device)
        self.commandQueue = queue
        self.atlas = atlas
        self.supportsFramebufferFetch = LyricsMetalPipelines.canReadTarget(device)
        standardPipelines = try LyricsMetalPipelines.make(device: device, colorFormat: Self.colorPixelFormat)
        pipelines = standardPipelines
        presentPipeline = try? LyricsMetalPipelines.makePresent(device: device, colorFormat: .bgra8Unorm)
    }

    var commandQueueHandle: MTLCommandQueue { commandQueue }

    /// Compact drawables need framebuffer fetch and memoryless attachments.
    /// Returns `false` where the drawable has to stay in `colorPixelFormat`.
    func prepareCompactDrawables() -> Bool {
        guard supportsFramebufferFetch else { return false }
        if compactPipelines == nil {
            compactPipelines = try? LyricsMetalPipelines.make(
                device: device, colorFormat: Self.colorPixelFormat, compactFormat: Self.compactPixelFormat)
        }
        return compactPipelines != nil
    }

    func releaseResources() {
        rowPool.release()
        tileCanvas = nil
        glowPyramid.removeAll()
        pages.removeAll()
        frameArena = FrameArena()
        captureArena = FrameArena()
    }

    @discardableResult
    func encode(_ snapshot: LyricsRenderSnapshot, target: MTLTexture, commandBuffer: MTLCommandBuffer,
                loadExisting: Bool = false, capture: Bool = false) -> Bool {
        lastDrawCalls = 0
        let arena = capture ? captureArena : frameArena
        arena.reset()
        if target.pixelFormat == Self.compactPixelFormat {
            guard !loadExisting, prepareCompactDrawables(), let compactPipelines else { return false }
            pipelines = compactPipelines
        } else {
            pipelines = standardPipelines
        }
        guard uploadAtlas(generation: snapshot.atlasGeneration, commandBuffer: commandBuffer) else { return false }
        defer { pages.removeAll() }
        let grid = PixelGrid(snapshot: snapshot, target: target)
        let rows = prepareRows(snapshot, grid: grid, commandBuffer: commandBuffer, arena: arena)
        let glow = encodeGlow(snapshot, grid: grid, commandBuffer: commandBuffer, arena: arena)
        return encodeCanvas(snapshot, target: target, grid: grid, rows: rows, glow: glow, commandBuffer: commandBuffer,
                            arena: arena, overBackdrop: loadExisting)
    }

    /// The full view's pixel grid and the part of it held by the target.
    /// Every pass derives its sampling phase from the full grid, so a cropped
    /// drawable contains exactly the pixels a full one would have there.
    private struct PixelGrid {
        let width: Int
        let height: Int
        let visible: PixelRect

        init(snapshot: LyricsRenderSnapshot, target: MTLTexture) {
            if let visible = snapshot.visiblePixels {
                width = Int(snapshot.pixelSize.width)
                height = Int(snapshot.pixelSize.height)
                self.visible = visible
            } else {
                width = target.width
                height = target.height
                visible = PixelRect(minX: 0, minY: 0, maxX: target.width, maxY: target.height)
            }
        }

        func shows(_ box: MTLScissorRect) -> Bool {
            box.x < visible.maxX && box.x + box.width > visible.minX
                && box.y < visible.maxY && box.y + box.height > visible.minY
        }
    }

    // MARK: Atlas uploads

    private func uploadAtlas(generation: UInt64?, commandBuffer: MTLCommandBuffer) -> Bool {
        guard let atlas else { return true }
        guard let batch = atlas.takeUploads(for: generation) else { return false }
        pages = batch.textures
        guard !batch.uploads.isEmpty else { return true }
        guard let blit = commandBuffer.makeBlitCommandEncoder() else {
            atlas.restoreUploads(batch)
            return false
        }
        blit.label = "Lyrics.AtlasUpload"
        for upload in batch.uploads {
            let page = pages[upload.page]
            let pageSize = page.width
            let source = batch.buffers[upload.page]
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
        return true
    }

    // MARK: Blurred rows

    private struct RowComposite {
        let row: BlurRow
        let rect: CGRect
        let texture: MTLTexture?
    }

    /// Align to the reduction grid so that subpixel motion keeps the same
    /// sampling phase as a full-canvas blur. Never share ink between rows.
    private func prepareRows(_ snapshot: LyricsRenderSnapshot, grid: PixelGrid,
                             commandBuffer: MTLCommandBuffer, arena: FrameArena) -> [RowComposite] {
        rowPool.beginFrame(rowCount: snapshot.blurRows.count)
        defer { rowPool.endFrame() }
        guard !snapshot.blurRows.isEmpty else { return [] }
        let canvas = canvasUniforms(snapshot, applyEdgeFade: false)
        let sx = Double(grid.width) / snapshot.size.width
        let sy = Double(grid.height) / snapshot.size.height
        var rows: [RowComposite] = []
        rows.reserveCapacity(snapshot.blurRows.count)
        for (index, row) in snapshot.blurRows.enumerated() where !row.glyphRange.isEmpty {
            // Layout boxes often span the full viewport. Only glyph quads plus
            // the kernel support can contribute to the filtered result.
            let glyphs = snapshot.blurGlyphs[row.glyphRange]
            var ink = CGRect.null
            for glyph in glyphs {
                let d = glyph.dest
                ink = ink.union(CGRect(x: CGFloat(d.x), y: CGFloat(d.y),
                                        width: CGFloat(d.z), height: CGFloat(d.w)))
            }
            let padding = max(6, row.blurRadius * 3 + 8)
            let rect = row.rect.intersection(ink.insetBy(dx: -padding, dy: -padding))
                .offsetBy(dx: snapshot.contentOffset.x, dy: snapshot.contentOffset.y)
            let box = Self.scissor(for: rect, canvas: canvas.canvas, grid: grid)
            guard box.width > 0, box.height > 0, grid.shows(box) else { continue }
            let sigma = Float(row.blurRadius * sx) * 0.8 / 1.4142135
            let divisor = Self.blurReduction(sigma: sigma)
            let x = box.x / divisor * divisor
            let y = box.y / divisor * divisor
            let size = RowBlurPool.Size(
                width: (box.x + box.width - x + divisor - 1) / divisor * divisor,
                height: (box.y + box.height - y + divisor - 1) / divisor * divisor
            )
            let localRect = CGRect(x: Double(x) / sx, y: Double(y) / sy,
                                   width: Double(size.width) / sx, height: Double(size.height) / sy)
            var local = canvas
            local.canvas = SIMD2(Float(localRect.width), Float(localRect.height))
            local.contentOffset -= SIMD2(Float(localRect.minX), Float(localRect.minY))
            let key = RowBlurPool.Key(generation: snapshot.atlasGeneration, canvas: local.canvas,
                                      offset: local.contentOffset, opacity: local.contentOpacity,
                                      sigma: sigma, glyphs: glyphs)
            let texture = filterRow(index: index, key: key, cache: snapshot.cacheBlur, size: size,
                                    divisor: divisor, canvas: local, commandBuffer: commandBuffer, arena: arena)
            rows.append(RowComposite(row: row, rect: localRect, texture: texture))
        }
        return rows
    }

    private func filterRow(index: Int, key: RowBlurPool.Key, cache: Bool, size: RowBlurPool.Size,
                           divisor: Int, canvas: CanvasUniforms, commandBuffer: MTLCommandBuffer,
                           arena: FrameArena) -> MTLTexture? {
        let cacheKey = cache ? key : nil
        let reduced = size.reduced(by: divisor)
        guard let output = rowPool.output(index: index, size: reduced, key: cacheKey) else { return nil }
        if output.cached { return output.texture }
        guard let source = divisor == 1 ? output.texture : rowPool.temporary(size),
              let temp = rowPool.temporary(reduced),
              let encoder = renderEncoder(commandBuffer: commandBuffer, target: source, clear: true)
        else { return nil }
        encoder.label = "Lyrics.Blur.Source"
        encoder.setRenderPipelineState(pipelines.glyphPremultiplied)
        drawGlyphs(key.glyphs, encoder: encoder, uniforms: canvas, arena: arena)
        encoder.endEncoding()

        var input = source
        if divisor == 4 {
            guard let half = rowPool.temporary(size.reduced(by: 2)),
                  downsampleRow(source: source, target: half, canvas: canvas, commandBuffer: commandBuffer)
            else { return nil }
            input = half
        }
        if divisor > 1 {
            guard downsampleRow(source: input, target: output.texture, canvas: canvas, commandBuffer: commandBuffer)
            else { return nil }
        }
        let taps = Self.blurKernel(sigma: key.sigma / Float(divisor))
        guard blurAxis(source: output.texture, target: temp, taps: taps, axis: SIMD2(1, 0),
                       canvas: canvas, commandBuffer: commandBuffer, label: "Lyrics.Blur.H"),
              blurAxis(source: temp, target: output.texture, taps: taps, axis: SIMD2(0, 1),
                       canvas: canvas, commandBuffer: commandBuffer, label: "Lyrics.Blur.V")
        else { return nil }
        rowPool.markEncoded(index: index, key: cacheKey)
        return output.texture
    }

    private static func blurReduction(sigma: Float) -> Int {
        if sigma <= 5 { return 1 }
        if sigma <= 20 { return 2 }
        return 4
    }

    private func compositeRows(_ rows: [RowComposite], snapshot: LyricsRenderSnapshot, blends: Bool,
                               encoder: MTLRenderCommandEncoder, arena: FrameArena) {
        var canvas = canvasUniforms(snapshot)
        canvas.contentOffset = .zero
        for item in rows {
            let row = item.row
            guard let texture = item.texture else {
                // Under memory pressure keep the text legible without filtering.
                var fallback = canvasUniforms(snapshot)
                fallback.contentOpacity *= row.opacity
                encoder.setRenderPipelineState(row.additive ? pipelines.glyphAdditive : pipelines.glyphStraight)
                drawGlyphs(snapshot.blurGlyphs[row.glyphRange], encoder: encoder, uniforms: fallback, arena: arena)
                continue
            }
            let rect = item.rect
            var r = SIMD4<Float>(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height))
            encoder.setVertexBytes(&r, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.setVertexBytes(&canvas, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
            encoder.setFragmentTexture(texture, index: 0)
            var opacity = row.opacity
            encoder.setFragmentBytes(&opacity, length: MemoryLayout<Float>.stride, index: 0)
            if blends {
                var blend = BlendUniforms(mode: snapshot.surfaceBlend.gpuIndex, pad0: 0, pad1: 0, pad2: 0)
                encoder.setRenderPipelineState(pipelines.blurCompositeBlend)
                encoder.setFragmentBytes(&blend, length: MemoryLayout<BlendUniforms>.stride, index: 1)
            } else {
                encoder.setRenderPipelineState(row.additive ? pipelines.blurCompositeAdditive : pipelines.blurComposite)
            }
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            lastDrawCalls += 1
        }
    }

    private func downsampleRow(source: MTLTexture, target: MTLTexture, canvas: CanvasUniforms,
                               commandBuffer: MTLCommandBuffer) -> Bool {
        guard let encoder = renderEncoder(commandBuffer: commandBuffer, target: target, clear: true) else { return false }
        encoder.label = "Lyrics.Blur.Down"
        encoder.setRenderPipelineState(pipelines.downsample)
        encoder.setFragmentTexture(source, index: 0)
        drawFullCanvas(encoder: encoder, uniforms: canvas)
        encoder.endEncoding()
        return true
    }

    private func blurAxis(source: MTLTexture, target: MTLTexture, taps: [SIMD2<Float>], axis: SIMD2<Float>,
                          canvas: CanvasUniforms, commandBuffer: MTLCommandBuffer, label: String) -> Bool {
        guard let encoder = renderEncoder(commandBuffer: commandBuffer, target: target, clear: true) else { return false }
        var blur = RowBlurUniforms(direction: axis, tapCount: Int32(taps.count))
        encoder.label = label
        encoder.setRenderPipelineState(pipelines.rowBlur)
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentBytes(&blur, length: MemoryLayout<RowBlurUniforms>.stride, index: 0)
        taps.withUnsafeBufferPointer { samples in
            encoder.setFragmentBytes(samples.baseAddress!, length: MemoryLayout<SIMD2<Float>>.stride * samples.count, index: 1)
        }
        drawFullCanvas(encoder: encoder, uniforms: canvas)
        encoder.endEncoding()
        return true
    }

    /// Cover three sigma on the selected row-filter resolution.
    private static func blurKernel(sigma: Float) -> [SIMD2<Float>] {
        let s = max(0.35, sigma)
        let reach = 3 * s
        let spacing = max(1, (reach / 20).rounded(.up))
        let half = Int((reach / spacing).rounded(.up))
        // For adjacent texels one linear sample at the weighted centroid
        // produces the same convolution. Sparse kernels must stay discrete.
        func weight(_ x: Float) -> Float { exp(-0.5 * x * x / (s * s)) }
        var taps = [SIMD2<Float>(0, 1)]
        taps.reserveCapacity(2 * half + 1)
        var total: Float = 1
        var index = 1
        while index <= half {
            var offset = Float(index) * spacing
            var w = weight(offset)
            if spacing == 1 && index < half {
                let next = weight(offset + 1)
                w += next
                offset += next / w
                index += 1
            }
            taps.append(SIMD2(-offset, w))
            taps.append(SIMD2(offset, w))
            total += 2 * w
            index += 1
        }
        for i in taps.indices { taps[i].y /= total }
        return taps
    }

    /// Round the same normalized coverage that the shader uses in the
    /// destination grid. Reduced textures can round differently in each axis.
    private static func scissor(for rect: CGRect, canvas: SIMD2<Float>, grid: PixelGrid) -> MTLScissorRect {
        guard rect.minX.isFinite, rect.minY.isFinite, rect.width.isFinite, rect.height.isFinite,
              canvas.x > 0, canvas.y > 0 else { return MTLScissorRect(x: 0, y: 0, width: 0, height: 0) }
        let sx = Double(grid.width) / Double(canvas.x)
        let sy = Double(grid.height) / Double(canvas.y)
        let x = Int(min(Double(grid.width), (max(0, rect.minX) * sx).rounded(.down)))
        let y = Int(min(Double(grid.height), (max(0, rect.minY) * sy).rounded(.down)))
        let maxX = min(grid.width, Int((rect.maxX * sx).rounded(.up)))
        let maxY = min(grid.height, Int((rect.maxY * sy).rounded(.up)))
        return MTLScissorRect(x: x, y: y, width: max(0, maxX - x), height: max(0, maxY - y))
    }

    // MARK: Glow

    private struct GlowComposite {
        let texture: MTLTexture
        let bounds: CGRect
        let exposure: Float
    }

    private func encodeGlow(_ snapshot: LyricsRenderSnapshot, grid: PixelGrid, commandBuffer: MTLCommandBuffer, arena: FrameArena) -> GlowComposite? {
        guard !snapshot.glowGlyphs.isEmpty, snapshot.glowReach > 0, snapshot.glowExposure > 0 else { return nil }
        let density = min(1.25, max(0.75, Double(grid.width) / snapshot.size.width * 0.5))
        let profile = GlowProfile(sourceRadius: snapshot.glowSourceRadius, reach: snapshot.glowReach,
                                  pixelsPerPoint: density, transition: snapshot.glowTransition,
                                  falloff: snapshot.glowFalloff)
        if cachedGlow?.profile != profile {
            cachedGlow = (profile, profile.weights)
        }
        guard let weights = cachedGlow?.weights else { return nil }
        guard let last = weights.lastIndex(where: { $0 > 0.0001 }) else { return nil }
        let top = max(2, last)

        let bounds = glowBounds(for: snapshot, density: density, top: top)
        let viewport = grid.visible.points(in: snapshot.size, pixels: CGSize(width: grid.width, height: grid.height))
        guard bounds.intersects(viewport),
              let levels = glowTextures(width: Int((bounds.width * density).rounded()),
                                        height: Int((bounds.height * density).rounded()), count: top + 1),
              let emission = renderEncoder(commandBuffer: commandBuffer, target: levels[0], clear: true) else { return nil }
        var local = canvasUniforms(snapshot, applyEdgeFade: false)
        local.canvas = SIMD2<Float>(Float(bounds.width), Float(bounds.height))
        local.contentOffset -= SIMD2<Float>(Float(bounds.minX), Float(bounds.minY))
        emission.label = "Lyrics.Glow.Emission"
        emission.setRenderPipelineState(pipelines.glyphPremultiplied)
        drawGlyphs(snapshot.glowGlyphs[...], encoder: emission, uniforms: local, arena: arena)
        emission.endEncoding()

        for level in 1...top {
            guard let encoder = renderEncoder(commandBuffer: commandBuffer, target: levels[level], clear: true) else { return nil }
            encoder.label = "Lyrics.Glow.Reduce"
            encoder.setRenderPipelineState(pipelines.downsample)
            encoder.setFragmentTexture(levels[level - 1], index: 0)
            drawFullCanvas(encoder: encoder, uniforms: local)
            encoder.endEncoding()
        }

        // Apply each octave's weight exactly once. Once an octave has absorbed
        // coarser light, its reconstructed result has unit gain on the way up.
        for level in stride(from: top - 1, through: 1, by: -1) {
            guard let encoder = renderEncoder(commandBuffer: commandBuffer, target: levels[level], clear: false) else { return nil }
            encoder.label = "Lyrics.Glow.Reconstruct"
            encoder.setRenderPipelineState(pipelines.glowAccumulate)
            var sourceWeight: Float = level + 1 == top ? weights[top] : 1
            let localWeight = weights[level]
            encoder.setBlendColor(red: localWeight, green: localWeight, blue: localWeight, alpha: localWeight)
            encoder.setFragmentTexture(levels[level + 1], index: 0)
            encoder.setFragmentBytes(&sourceWeight, length: MemoryLayout<Float>.stride, index: 0)
            drawFullCanvas(encoder: encoder, uniforms: local)
            encoder.endEncoding()
        }
        return GlowComposite(texture: levels[1], bounds: bounds, exposure: snapshot.glowExposure)
    }

    private func glowTextures(width: Int, height: Int, count: Int) -> [MTLTexture]? {
        if glowPyramid.first?.width != width || glowPyramid.first?.height != height {
            glowPyramid.removeAll(keepingCapacity: true)
        }
        while glowPyramid.count < count {
            let level = glowPyramid.count
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: Self.colorPixelFormat,
                width: max(1, width >> level),
                height: max(1, height >> level),
                mipmapped: false
            )
            descriptor.storageMode = .private
            descriptor.usage = [.renderTarget, .shaderRead]
            guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
            texture.label = "Lyrics.Glow.Octave.\(level)"
            glowPyramid.append(texture)
        }
        return glowPyramid
    }

    /// Align the local surface to the coarsest octave. Its texture therefore
    /// stays the same size as the word moves by a fraction of a point.
    private func glowBounds(for snapshot: LyricsRenderSnapshot, density: Double, top: Int) -> CGRect {
        let glyphBounds = snapshot.glowGlyphs.reduce(CGRect.null) { rect, glyph in
            rect.union(CGRect(x: CGFloat(glyph.dest.x), y: CGFloat(glyph.dest.y),
                              width: CGFloat(glyph.dest.z), height: CGFloat(glyph.dest.w)))
        }
        let grid = Double(1 << top)
        let padding = 2.25 * grid / density
        let padded = glyphBounds.offsetBy(dx: snapshot.contentOffset.x, dy: snapshot.contentOffset.y)
            .insetBy(dx: -padding, dy: -padding)
        let x = floor(padded.minX * density)
        let y = floor(padded.minY * density)
        let width = ceil((padded.maxX * density - x) / grid) * grid
        let height = ceil((padded.maxY * density - y) / grid) * grid
        return CGRect(x: x / density, y: y / density, width: width / density, height: height / density)
    }

    // MARK: Canvas

    /// Clears the canvas (or loads the host backdrop) and draws the hover pills.
    private func usesBlendPass(_ snapshot: LyricsRenderSnapshot, overBackdrop: Bool) -> Bool {
        overBackdrop && supportsFramebufferFetch && snapshot.surfaceBlend != .normal
    }

    private func encodeCanvas(_ snapshot: LyricsRenderSnapshot, target: MTLTexture, grid: PixelGrid, rows: [RowComposite],
                              glow: GlowComposite?, commandBuffer: MTLCommandBuffer,
                              arena: FrameArena, overBackdrop: Bool) -> Bool {
        let compactEncode = pipelines.compactEncode
        var canvasTarget = target
        if compactEncode != nil {
            guard let tile = tileCanvas(width: target.width, height: target.height) else { return false }
            canvasTarget = tile
        }
        guard let encoder = renderEncoder(commandBuffer: commandBuffer, target: canvasTarget,
                                          clear: !overBackdrop, backdrop: snapshot.backdrop,
                                          compactTarget: compactEncode == nil ? nil : target) else { return false }
        encoder.label = "Lyrics.Canvas"
        let uniforms = canvasUniforms(snapshot)
        if snapshot.visiblePixels != nil {
            // Shift the full-view viewport by whole pixels instead of moving
            // the geometry, which would round differently.
            encoder.setViewport(MTLViewport(originX: -Double(grid.visible.minX), originY: -Double(grid.visible.minY),
                                            width: Double(grid.width), height: Double(grid.height), znear: 0, zfar: 1))
        }
        if let clip = snapshot.lyricsClip {
            let box = Self.scissor(for: clip, canvas: uniforms.canvas, grid: grid)
            guard box.width > 0, box.height > 0 else {
                encoder.endEncoding()
                return true
            }
            encoder.setScissorRect(box)
        }
        let blendsSurface = usesBlendPass(snapshot, overBackdrop: overBackdrop)
        drawShapes(snapshot.pills, encoder: encoder, uniforms: uniforms, snapshot: snapshot,
                   overBackdrop: overBackdrop, grid: grid)
        compositeRows(rows, snapshot: snapshot, blends: blendsSurface, encoder: encoder, arena: arena)
        let adaptsGlowToBackdrop = supportsFramebufferFetch && (overBackdrop || snapshot.backdrop?.w == 1)
        // Measure the backdrop before drawing sharp ink. Otherwise the
        // brightest strokes suppress their own emission during the sweep.
        if let glow {
            drawGlow(glow, uniforms: uniforms, encoder: encoder, adaptsToBackdrop: adaptsGlowToBackdrop)
        }

        var blend = BlendUniforms(mode: snapshot.surfaceBlend.gpuIndex, pad0: 0, pad1: 0, pad2: 0)
        if blendsSurface {
            encoder.setRenderPipelineState(pipelines.glyphBlend)
            encoder.setFragmentBytes(&blend, length: MemoryLayout<BlendUniforms>.stride, index: 1)
            drawGlyphs(snapshot.glyphs[...], encoder: encoder, uniforms: uniforms, arena: arena)
            if !snapshot.additiveGlyphs.isEmpty {
                encoder.setRenderPipelineState(pipelines.glyphBlendAdditive)
                encoder.setFragmentBytes(&blend, length: MemoryLayout<BlendUniforms>.stride, index: 1)
                drawGlyphs(snapshot.additiveGlyphs[...], encoder: encoder, uniforms: uniforms, arena: arena)
            }
        } else {
            encoder.setRenderPipelineState(pipelines.glyphStraight)
            drawGlyphs(snapshot.glyphs[...], encoder: encoder, uniforms: uniforms, arena: arena)
            if !snapshot.additiveGlyphs.isEmpty {
                encoder.setRenderPipelineState(pipelines.glyphAdditive)
                drawGlyphs(snapshot.additiveGlyphs[...], encoder: encoder, uniforms: uniforms, arena: arena)
            }
        }

        // 3. Overlay shapes (interlude dots) and the footer.
        drawShapes(snapshot.overlays, encoder: encoder, uniforms: uniforms, snapshot: snapshot,
                   overBackdrop: overBackdrop, grid: grid)
        if !snapshot.footerGlyphs.isEmpty {
            let footerPipeline = blendsSurface ? pipelines.glyphBlend : pipelines.glyphStraight
            encoder.setRenderPipelineState(footerPipeline)
            if blendsSurface {
                var footerBlend = BlendUniforms(mode: snapshot.surfaceBlend.gpuIndex, pad0: 0, pad1: 0, pad2: 0)
                encoder.setFragmentBytes(&footerBlend, length: MemoryLayout<BlendUniforms>.stride, index: 1)
            }
            drawGlyphs(snapshot.footerGlyphs[...], encoder: encoder, uniforms: uniforms, arena: arena)
        }
        if let compactEncode {
            encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(target.width),
                                            height: Double(target.height), znear: 0, zfar: 1))
            encoder.setRenderPipelineState(compactEncode)
            var origin = SIMD2<Float>(Float(grid.visible.minX), Float(grid.visible.minY))
            encoder.setFragmentBytes(&origin, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
            drawFullCanvas(encoder: encoder, uniforms: uniforms)
        }
        encoder.endEncoding()
        return true
    }

    private func tileCanvas(width: Int, height: Int) -> MTLTexture? {
        if let tileCanvas, tileCanvas.width == width, tileCanvas.height == height { return tileCanvas }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.colorPixelFormat, width: width, height: height, mipmapped: false)
        descriptor.storageMode = .memoryless
        descriptor.usage = .renderTarget
        tileCanvas = device.makeTexture(descriptor: descriptor)
        tileCanvas?.label = "Lyrics.Canvas.Tile"
        return tileCanvas
    }

    // MARK: Draw helpers

    private func drawGlow(_ glow: GlowComposite, uniforms: CanvasUniforms, encoder: MTLRenderCommandEncoder, adaptsToBackdrop: Bool) {
        var exposure = glow.exposure
        var canvas = uniforms
        canvas.contentOffset = .zero
        var rect = SIMD4<Float>(Float(glow.bounds.minX), Float(glow.bounds.minY),
                                Float(glow.bounds.width), Float(glow.bounds.height))
        encoder.setRenderPipelineState(adaptsToBackdrop ? pipelines.glowCompositeBlend : pipelines.glowComposite)
        encoder.setVertexBytes(&rect, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.setVertexBytes(&canvas, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
        encoder.setFragmentTexture(glow.texture, index: 0)
        encoder.setFragmentBytes(&exposure, length: MemoryLayout<Float>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        lastDrawCalls += 1
    }

    private func drawGlyphs(_ instances: ArraySlice<GlyphInstance>, encoder: MTLRenderCommandEncoder,
                            uniforms: CanvasUniforms, arena: FrameArena) {
        var uniforms = uniforms
        guard !instances.isEmpty, !pages.isEmpty else { return }
        // Consecutive runs preserve source order, including overlapping glyphs.
        // The common single-page case uploads the original slice directly.
        var start = instances.startIndex
        while start < instances.endIndex {
            let page = Int(instances[start].params.y)
            var end = instances.endIndex
            if pages.count > 1 {
                end = start + 1
                while end < instances.endIndex && Int(instances[end].params.y) == page { end += 1 }
            }
            let bucket = instances[start..<end]
            start = end
            guard pages.indices.contains(page), let (buffer, offset) = appendInstances(bucket, arena: arena) else { continue }
            encoder.setVertexBuffer(buffer, offset: offset, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
            encoder.setFragmentTexture(pages[page], index: 0)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<CanvasUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: bucket.count)
            lastDrawCalls += 1
        }
    }

    private func drawShapes(_ shapes: [ShapeDraw], encoder: MTLRenderCommandEncoder, uniforms: CanvasUniforms,
                            snapshot: LyricsRenderSnapshot, overBackdrop: Bool, grid: PixelGrid) {
        var uniforms = uniforms
        guard !shapes.isEmpty else { return }
        let pixel = max(snapshot.size.width / CGFloat(grid.width), snapshot.size.height / CGFloat(grid.height))
        let blends = usesBlendPass(snapshot, overBackdrop: overBackdrop)
        encoder.setRenderPipelineState(blends ? pipelines.shapeBlend : pipelines.shape)
        for shape in shapes {
            // Rasterize the outer half of the coverage ramp as well. The
            // circle radius stays in shape space, independent of this quad.
            let bounds = shape.isCircle ? shape.rect.insetBy(dx: -pixel, dy: -pixel) : shape.rect
            var rect = SIMD4<Float>(Float(bounds.minX), Float(bounds.minY),
                                    Float(bounds.width), Float(bounds.height))
            var shapeUniforms = ShapeUniforms(
                color: shape.color,
                params: SIMD4<Float>(shape.cornerRadius, shape.isCircle ? 1 : 0, shape.opacity, Float(pixel))
            )
            encoder.setVertexBytes(&rect, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
            encoder.setFragmentBytes(&shapeUniforms, length: MemoryLayout<ShapeUniforms>.stride, index: 0)
            if blends {
                var blend = BlendUniforms(mode: snapshot.surfaceBlend.gpuIndex, pad0: 0, pad1: 0, pad2: 0)
                encoder.setFragmentBytes(&blend, length: MemoryLayout<BlendUniforms>.stride, index: 1)
            }
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            lastDrawCalls += 1
        }
    }

    private func drawFullCanvas(encoder: MTLRenderCommandEncoder, uniforms: CanvasUniforms) {
        var rect = SIMD4<Float>(0, 0, uniforms.canvas.x, uniforms.canvas.y)
        var value = uniforms
        value.contentOffset = .zero
        encoder.setVertexBytes(&rect, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.setVertexBytes(&value, length: MemoryLayout<CanvasUniforms>.stride, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        lastDrawCalls += 1
    }

    // Keep intermediate blur and glow textures independent of scroll position.
    // Only the final ink is faded, in the fixed lyric viewport of the stage.
    private func canvasUniforms(_ snapshot: LyricsRenderSnapshot, applyEdgeFade: Bool = true) -> CanvasUniforms {
        let clip = snapshot.lyricsClip ?? CGRect(origin: .zero, size: snapshot.size)
        let depths = applyEdgeFade ? snapshot.edgeFade * Float(clip.height) : .zero
        return CanvasUniforms(
            canvas: SIMD2<Float>(Float(snapshot.size.width), Float(snapshot.size.height)),
            contentOffset: SIMD2<Float>(Float(snapshot.contentOffset.x), Float(snapshot.contentOffset.y)),
            contentOpacity: snapshot.contentOpacity,
            edgeFade: SIMD4(Float(clip.minY), Float(clip.maxY), depths.x, depths.y)
        )
    }

    // MARK: Encoders and textures

    private func renderEncoder(commandBuffer: MTLCommandBuffer, target: MTLTexture, clear: Bool, backdrop: SIMD4<Float>? = nil,
                               compactTarget: MTLTexture? = nil) -> MTLRenderCommandEncoder? {
        let descriptor = MTLRenderPassDescriptor()
        let attachment = descriptor.colorAttachments[0]!
        attachment.texture = target
        attachment.loadAction = clear ? .clear : .load
        attachment.storeAction = compactTarget == nil ? .store : .dontCare
        if let compactTarget {
            descriptor.colorAttachments[1].texture = compactTarget
            descriptor.colorAttachments[1].loadAction = .dontCare
            descriptor.colorAttachments[1].storeAction = .store
        }
        if clear {
            let color = backdrop ?? SIMD4<Float>(0, 0, 0, 0)
            attachment.clearColor = MTLClearColor(
                red: Double(color.x),
                green: Double(color.y),
                blue: Double(color.z),
                alpha: Double(color.w)
            )
        }
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return nil }
        return encoder
    }

    private func appendInstances(_ instances: ArraySlice<GlyphInstance>, arena: FrameArena) -> (MTLBuffer, Int)? {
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
        guard scale.isFinite, scale > 0, snapshot.size.width * scale <= 16384,
              snapshot.size.height * scale <= 16384 else { return nil }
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
              let present = presentPipeline,
              let commandBuffer = commandQueue.makeCommandBuffer()
        else { return nil }
        shared.label = "Lyrics.Snapshot.Shared"

        guard encode(snapshot, target: target, commandBuffer: commandBuffer, capture: true) else { return nil }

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
        guard commandBuffer.status == .completed else { return nil }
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
    var edgeFade: SIMD4<Float>
}

struct BlendUniforms {
    var mode: Int32
    var pad0: Float
    var pad1: Float
    var pad2: Float
}

struct RowBlurUniforms {
    var direction: SIMD2<Float>
    var tapCount: Int32
}

struct ShapeUniforms {
    var color: SIMD4<Float>
    var params: SIMD4<Float>
}
