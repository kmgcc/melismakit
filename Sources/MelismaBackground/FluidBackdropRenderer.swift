import CoreGraphics
import Foundation
import Metal
import simd

/// Clean-room 3-pass Metal silk-fold fluid artwork backdrop renderer.
///
/// Pipeline overview:
/// - Pass 0: Downsample `CGImage?` into `256×256` sRGB `.rgba8Unorm` textures (or soft deep-slate fallback)
///           with optional `256×256` lightweight blend pass during active crossfades.
/// - Pass 1: Quarter-resolution `.rgba16Float` multi-scale offset rotating composition (`orbit_vertex` +
///           `orbit_fragment` with 3 instanced quads) followed by a wide separable Gaussian drawn in two
///           passes (`gaussian_blur_fragment`, `sigma = clamp(max(quarterW, quarterH) * 0.145, 24, 88)`
///           with `.zero` border normalization).
/// - Pass 2: Full-resolution `64×64` C∞ analytic monotonic pinch-wave mesh (`silk_mesh_vertex` +
///           `silk_mesh_fragment`) with `.zero` unpremultiplication, gentle atmospheric mist lift, analytic
///           perceptual gamut taming, soft near-white legibility ceiling, and triangular-PDF dithering.
internal final class FluidBackdropRenderer {
    enum RendererError: Error, LocalizedError {
        case commandQueueCreationFailed
        case resourceAllocationFailed(String)

        var errorDescription: String? {
            switch self {
            case .commandQueueCreationFailed:
                return "Failed to create Metal command queue."
            case .resourceAllocationFailed(let detail):
                return "Failed to allocate Metal resource: \(detail)"
            }
        }
    }

    static let artworkResolution: Int = 256
    static let minQuarterDimension: Int = 64
    static let maxQuarterDimension: Int = 256

    let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let library: MTLLibrary
    private let linearSampler: MTLSamplerState

    private let artworkBlendPipeline: MTLRenderPipelineState
    private let orbitPipeline: MTLRenderPipelineState
    private let blurPipeline: MTLRenderPipelineState
    private var silkPipelines: [MTLPixelFormat: MTLRenderPipelineState] = [:]

    private let meshVertexBuffers: [MTLBuffer]
    private let meshIndexBuffer: MTLBuffer
    private let meshIndexCount: Int
    private let blueNoiseTexture: MTLTexture

    // Pass 0 artwork & crossfade blend textures
    private var fallbackTexture: MTLTexture?
    private var previousTexture: MTLTexture?
    private var currentTexture: MTLTexture?
    private var blendedArtworkTex: MTLTexture?

    // Pass 1 reusable quarter-res textures. The blur goes through the scratch
    // texture and back, so `composedTex` holds the blurred result afterwards.
    private var composedTex: MTLTexture?
    private var blurScratchTex: MTLTexture?
    private var quarterSize: (width: Int, height: Int) = (0, 0)
    private var blurTaps: [SIMD2<Float>] = []
    private var blurTapsSigma: Float = -1

    init(device: MTLDevice) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else {
            throw RendererError.commandQueueCreationFailed
        }
        self.commandQueue = queue
        self.library = try FluidBackdropShaderLibrary.shared.library(for: device)

        // Clamp-to-edge linear sampler
        let samplerDesc = MTLSamplerDescriptor()
        samplerDesc.minFilter = .linear
        samplerDesc.magFilter = .linear
        samplerDesc.mipFilter = .notMipmapped
        samplerDesc.sAddressMode = .clampToEdge
        samplerDesc.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDesc) else {
            throw RendererError.resourceAllocationFailed("MTLSamplerState")
        }
        self.linearSampler = sampler

        // Load shader functions
        guard let fullscreenVert = library.makeFunction(name: "fullscreen_vertex") else {
            throw FluidBackdropShaderLibrary.ShaderError.missingFunction("fullscreen_vertex")
        }
        guard let blendFrag = library.makeFunction(name: "artwork_blend_fragment") else {
            throw FluidBackdropShaderLibrary.ShaderError.missingFunction("artwork_blend_fragment")
        }
        guard let orbitVert = library.makeFunction(name: "orbit_vertex") else {
            throw FluidBackdropShaderLibrary.ShaderError.missingFunction("orbit_vertex")
        }
        guard let orbitFrag = library.makeFunction(name: "orbit_fragment") else {
            throw FluidBackdropShaderLibrary.ShaderError.missingFunction("orbit_fragment")
        }
        guard let blurFrag = library.makeFunction(name: "gaussian_blur_fragment") else {
            throw FluidBackdropShaderLibrary.ShaderError.missingFunction("gaussian_blur_fragment")
        }

        // Pass 0b pipeline: lightweight crossfade blend
        let blendDesc = MTLRenderPipelineDescriptor()
        blendDesc.label = "MelismaBackground.ArtworkBlend"
        blendDesc.vertexFunction = fullscreenVert
        blendDesc.fragmentFunction = blendFrag
        blendDesc.colorAttachments[0]?.pixelFormat = .rgba16Float
        self.artworkBlendPipeline = try device.makeRenderPipelineState(descriptor: blendDesc)

        // Pass 1a pipeline: 3-instance offset rotating composition (no blending needed)
        let orbitDesc = MTLRenderPipelineDescriptor()
        orbitDesc.label = "MelismaBackground.OrbitCompose"
        orbitDesc.vertexFunction = orbitVert
        orbitDesc.fragmentFunction = orbitFrag
        orbitDesc.colorAttachments[0]?.pixelFormat = .rgba16Float
        self.orbitPipeline = try device.makeRenderPipelineState(descriptor: orbitDesc)

        // Pass 1b pipeline: one axis of the wide Gaussian
        let blurDesc = MTLRenderPipelineDescriptor()
        blurDesc.label = "MelismaBackground.GaussianBlur"
        blurDesc.vertexFunction = fullscreenVert
        blurDesc.fragmentFunction = blurFrag
        blurDesc.colorAttachments[0]?.pixelFormat = .rgba16Float
        self.blurPipeline = try device.makeRenderPipelineState(descriptor: blurDesc)

        // Build all 4 clean-room 64x64 analytic monotonic pinch-wave mesh variants once
        var vertexBuffers: [MTLBuffer] = []
        vertexBuffers.reserveCapacity(SilkFoldMeshGenerator.variantCount)
        var sharedIndices: [UInt16] = []

        for variant in 0..<SilkFoldMeshGenerator.variantCount {
            let mesh = SilkFoldMeshGenerator.buildMesh(variant: variant)
            if variant == 0 {
                sharedIndices = mesh.indices
            }
            let vertexBytes = mesh.vertices.count * MemoryLayout<SilkMeshVertex>.stride
            guard let vb = device.makeBuffer(bytes: mesh.vertices, length: vertexBytes, options: .storageModeShared) else {
                throw RendererError.resourceAllocationFailed("SilkMeshVertices[\(variant)]")
            }
            vb.label = "MelismaBackground.SilkMeshVertices.\(variant)"
            vertexBuffers.append(vb)
        }

        let indexBytes = sharedIndices.count * MemoryLayout<UInt16>.stride
        guard let ib = device.makeBuffer(bytes: sharedIndices, length: indexBytes, options: .storageModeShared) else {
            throw RendererError.resourceAllocationFailed("SilkMeshIndices")
        }
        ib.label = "MelismaBackground.SilkMeshIndices"

        self.meshVertexBuffers = vertexBuffers
        self.meshIndexBuffer = ib
        self.meshIndexCount = sharedIndices.count
        self.blueNoiseTexture = try Self.makeBlueNoiseTexture(device: device)

        // Warm up common presentation and cache formats
        _ = try silkPipeline(for: .bgra8Unorm)
        _ = try silkPipeline(for: .rgba8Unorm)
        _ = try silkPipeline(for: .bgr10a2Unorm)
        _ = try silkPipeline(for: .rgba16Float)

        let fallback = try makeFallbackTexture()
        self.fallbackTexture = fallback
        self.previousTexture = fallback
        self.currentTexture = fallback
    }

    // MARK: - Pass 0: Artwork Upload

    func updateArtwork(_ image: CGImage?, animated: Bool) {
        let nextTexture: MTLTexture
        if let image, let uploaded = makeArtworkTexture(from: image) {
            nextTexture = uploaded
        } else if let existingFallback = fallbackTexture ?? (try? makeFallbackTexture()) {
            fallbackTexture = existingFallback
            nextTexture = existingFallback
        } else {
            return
        }

        if animated, let active = currentTexture {
            previousTexture = active
            currentTexture = nextTexture
        } else {
            previousTexture = nextTexture
            currentTexture = nextTexture
        }
    }

    // MARK: - Resource Lifecycle

    func releaseIntermediateTextures() {
        blendedArtworkTex = nil
        composedTex = nil
        blurScratchTex = nil
        quarterSize = (0, 0)
    }

    func releaseAllTextures() {
        releaseIntermediateTextures()
        previousTexture = nil
        currentTexture = nil
        fallbackTexture = nil
    }

    // MARK: - Live Drawable Render

    func render(
        to targetTexture: MTLTexture,
        drawable: MTLDrawable?,
        time: Double,
        morphProgress: Float,
        foldIntensity: Float? = nil,
        pauseRelax: Float = 0.0,
        crossfadeProgress: Float,
        audioEnergy: BackdropAudioEnergy,
        configuration: BackdropConfiguration,
        meshVariant: Int = 0
    ) {
        guard targetTexture.width > 0, targetTexture.height > 0 else { return }
        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        commandBuffer.label = "MelismaBackground.Frame"

        let encoded = encodeAllPasses(
            into: commandBuffer,
            targetTexture: targetTexture,
            time: time,
            morphProgress: morphProgress,
            foldIntensityOverride: foldIntensity,
            pauseRelax: pauseRelax,
            crossfadeProgress: crossfadeProgress,
            audioEnergy: audioEnergy,
            configuration: configuration,
            meshVariant: meshVariant
        )
        guard encoded else { return }

        if let drawable {
            commandBuffer.present(drawable)
        }
        commandBuffer.commit()
    }

    // MARK: - Deterministic Offscreen Render & Snapshot Helper

    func renderOffscreen(
        size: CGSize,
        time: Double,
        morphProgress: Float? = nil,
        foldIntensity: Float? = nil,
        pauseRelax: Float = 0.0,
        crossfadeProgress: Float = 1.0,
        audioEnergy: BackdropAudioEnergy = .zero,
        configuration: BackdropConfiguration = .standard,
        pixelFormat: MTLPixelFormat = .rgba8Unorm,
        meshVariant: Int = 0
    ) -> MTLTexture? {
        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let outputTexture = device.makeTexture(descriptor: desc) else { return nil }
        outputTexture.label = "MelismaBackground.OffscreenOutput"

        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return nil }
        commandBuffer.label = "MelismaBackground.OffscreenFrame"

        let resolvedMorph = morphProgress ?? Float(0.5 * (sin(time * 0.285 + 0.8) + 1.0))
        let encoded = encodeAllPasses(
            into: commandBuffer,
            targetTexture: outputTexture,
            time: time,
            morphProgress: resolvedMorph,
            foldIntensityOverride: foldIntensity,
            pauseRelax: pauseRelax,
            crossfadeProgress: crossfadeProgress,
            audioEnergy: audioEnergy.sanitized,
            configuration: configuration,
            meshVariant: meshVariant
        )
        guard encoded else { return nil }

        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        guard commandBuffer.status == .completed else { return nil }
        return outputTexture
    }

    func makeCGImage(from texture: MTLTexture) -> CGImage? {
        guard texture.pixelFormat == .rgba8Unorm else { return nil }
        let width = texture.width
        let height = texture.height
        guard width > 0, height > 0 else { return nil }

        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
        texture.getBytes(
            &bytes,
            bytesPerRow: bytesPerRow,
            from: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0
        )

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(bytes) as CFData) else {
            return nil
        }

        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    // MARK: - 3-Pass GPU Pipeline Encoding

    func encodeAllPasses(
        into commandBuffer: MTLCommandBuffer,
        targetTexture: MTLTexture,
        time: Double,
        morphProgress: Float,
        foldIntensityOverride: Float?,
        pauseRelax: Float,
        crossfadeProgress: Float,
        audioEnergy: BackdropAudioEnergy,
        configuration: BackdropConfiguration,
        meshVariant: Int
    ) -> Bool {
        do {
            if fallbackTexture == nil {
                fallbackTexture = try makeFallbackTexture()
            }
            if currentTexture == nil {
                currentTexture = fallbackTexture
            }
            if previousTexture == nil {
                previousTexture = currentTexture ?? fallbackTexture
            }
            try ensureQuarterTextures(forTargetWidth: targetTexture.width, targetHeight: targetTexture.height)
        } catch {
            return false
        }

        guard
            let prevArt = previousTexture,
            let currArt = currentTexture,
            let composedTex,
            let blurScratchTex,
            let silkPipeline = try? silkPipeline(for: targetTexture.pixelFormat)
        else {
            return false
        }

        let t = Float(time)
        let energy = audioEnergy.sanitized
        let reactivity = configuration.audioReactivity.isFinite ? max(configuration.audioReactivity, 0) : 0
        let safeCrossfade = min(max(crossfadeProgress, 0), 1)

        // ------------------------------------------------------------------
        // Pass 0b: Optional Lightweight Crossfade Blend (256x256)
        // ------------------------------------------------------------------
        let activeArtworkTex: MTLTexture
        if safeCrossfade <= 0.0001 {
            activeArtworkTex = prevArt
        } else if safeCrossfade >= 0.9999 || prevArt === currArt {
            activeArtworkTex = currArt
        } else {
            guard let blendTex = try? ensureBlendedArtworkTexture() else { return false }
            let blendPassDesc = MTLRenderPassDescriptor()
            blendPassDesc.colorAttachments[0].texture = blendTex
            blendPassDesc.colorAttachments[0].loadAction = .dontCare
            blendPassDesc.colorAttachments[0].storeAction = .store

            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: blendPassDesc) else { return false }
            encoder.label = "Pass0.ArtworkBlend"
            encoder.setRenderPipelineState(artworkBlendPipeline)
            encoder.setFragmentTexture(prevArt, index: 0)
            encoder.setFragmentTexture(currArt, index: 1)
            encoder.setFragmentSamplerState(linearSampler, index: 0)
            var blendUniforms = ArtworkBlendUniforms(params: SIMD4<Float>(safeCrossfade, 0, 0, 0))
            encoder.setFragmentBytes(&blendUniforms, length: MemoryLayout<ArtworkBlendUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            activeArtworkTex = blendTex
        }

        // ------------------------------------------------------------------
        // Pass 1a: Multi-Scale Instanced Offset Rotating Composition
        // ------------------------------------------------------------------
        do {
            let passDesc = MTLRenderPassDescriptor()
            passDesc.colorAttachments[0].texture = composedTex
            passDesc.colorAttachments[0].loadAction = .clear
            passDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1.0)
            passDesc.colorAttachments[0].storeAction = .store

            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDesc) else { return false }
            encoder.label = "Pass1a.OrbitCompose"
            encoder.setRenderPipelineState(orbitPipeline)

            let targetAspect = Float(targetTexture.width) / Float(max(targetTexture.height, 1))
            let response = configuration.audioResponse
            let pulseScale = 1.0 + reactivity * response.zoomFraction(for: energy)
            let dimAmount = configuration.dimAmount.isFinite ? min(max(configuration.dimAmount, 0), 0.95) : 0.30
            let saturation = configuration.saturation.isFinite ? max(configuration.saturation, 0) : 1.80
            let bassContrast = 1.0 + 0.07 * energy.bass * reactivity

            var orbitUniforms = OrbitPassUniforms(
                timingAndAspect: SIMD4<Float>(t, targetAspect, pulseScale, dimAmount),
                grading: SIMD4<Float>(saturation, bassContrast, reactivity, 0),
                audioEnergy: SIMD4<Float>(energy.bass, energy.lowMid, energy.midHigh * response.colorGain, energy.presence)
            )
            encoder.setVertexBytes(&orbitUniforms, length: MemoryLayout<OrbitPassUniforms>.stride, index: 0)
            encoder.setFragmentTexture(activeArtworkTex, index: 0)
            encoder.setFragmentSamplerState(linearSampler, index: 0)
            encoder.setFragmentBytes(&orbitUniforms, length: MemoryLayout<OrbitPassUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 3)
            encoder.endEncoding()
        }

        // ------------------------------------------------------------------
        // Pass 1b: Wide, Atmospheric Separable Gaussian (transparent border)
        // ------------------------------------------------------------------
        let resolvedPauseRelax = pauseRelax.isFinite ? min(max(pauseRelax, 0), 1) : 0
        let maxQuarterDim = Float(max(composedTex.width, composedTex.height))
        let baseSigma = min(max(24.0, maxQuarterDim * 0.145), 88.0)
        let blurScale = configuration.blurScale.isFinite ? min(max(configuration.blurScale, 0.25), 2.0) : 0.75
        let sigma = min(max(baseSigma * blurScale * (1.0 + resolvedPauseRelax * 0.55), 4.0), 130.0)
        guard encodeGaussianBlur(of: composedTex, scratch: blurScratchTex, sigma: sigma, into: commandBuffer) else { return false }

        // ------------------------------------------------------------------
        // Pass 2: Full-Screen Smooth 64x64 Monotonic Pinch-Wave Mesh
        // ------------------------------------------------------------------
        do {
            let passDesc = MTLRenderPassDescriptor()
            passDesc.colorAttachments[0].texture = targetTexture
            passDesc.colorAttachments[0].loadAction = .dontCare
            passDesc.colorAttachments[0].storeAction = .store

            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDesc) else { return false }
            encoder.label = "Pass2.SilkPinchWaveMesh"
            encoder.setCullMode(.none)
            encoder.setRenderPipelineState(silkPipeline)

            let clampedMorph = min(max(morphProgress, 0), 1)
            let rawFold = foldIntensityOverride ?? configuration.foldIntensity
            let foldIntensity = rawFold.isFinite ? min(max(rawFold, 0), 1) : 1.0
            let shadowLift = configuration.shadowLift.isFinite ? min(max(configuration.shadowLift, 0), 0.5) : 0.08
            let ditherStrength = configuration.ditherStrength.isFinite ? min(max(configuration.ditherStrength, 0), 2.0) : 1.0
            let brightness = configuration.brightness.isFinite ? min(max(configuration.brightness, 0.1), 2.0) : 1.0
            let ditherQuantStep = Self.ditherQuantizationStep(for: targetTexture.pixelFormat)

            var silkUniforms = SilkMeshUniforms(
                params: SIMD4<Float>(clampedMorph, foldIntensity, shadowLift, ditherStrength),
                tone: SIMD4<Float>(brightness, resolvedPauseRelax, ditherQuantStep, 0)
            )

            let count = SilkFoldMeshGenerator.variantCount
            let safeVariant = ((meshVariant % count) + count) % count
            encoder.setVertexBuffer(meshVertexBuffers[safeVariant], offset: 0, index: 0)
            encoder.setVertexBytes(&silkUniforms, length: MemoryLayout<SilkMeshUniforms>.stride, index: 1)
            encoder.setFragmentTexture(composedTex, index: 0)
            encoder.setFragmentTexture(blueNoiseTexture, index: 1)
            encoder.setFragmentSamplerState(linearSampler, index: 0)
            encoder.setFragmentBytes(&silkUniforms, length: MemoryLayout<SilkMeshUniforms>.stride, index: 0)
            encoder.drawIndexedPrimitives(
                type: .triangle,
                indexCount: meshIndexCount,
                indexType: .uint16,
                indexBuffer: meshIndexBuffer,
                indexBufferOffset: 0
            )
            encoder.endEncoding()
        }

        return true
    }

    // MARK: - Pipeline & Texture Management

    internal static func ditherQuantizationStep(for pixelFormat: MTLPixelFormat) -> Float {
        switch pixelFormat {
        case .rgb10a2Unorm, .bgr10a2Unorm, .bgr10_xr, .bgr10_xr_srgb, .bgra10_xr, .bgra10_xr_srgb:
            return 1.0 / 1023.0
        case .rgba16Unorm:
            return 1.0 / 65535.0
        case .rgba16Float, .rgba32Float, .rg11b10Float:
            return 0.0
        default:
            return 1.0 / 255.0
        }
    }

    private func silkPipeline(for pixelFormat: MTLPixelFormat) throws -> MTLRenderPipelineState {
        if let cached = silkPipelines[pixelFormat] {
            return cached
        }
        guard
            let silkVert = library.makeFunction(name: "silk_mesh_vertex"),
            let silkFrag = library.makeFunction(name: "silk_mesh_fragment")
        else {
            throw FluidBackdropShaderLibrary.ShaderError.missingFunction("silk_mesh_fragment")
        }
        let desc = MTLRenderPipelineDescriptor()
        desc.label = "MelismaBackground.SilkMesh(\(pixelFormat.rawValue))"
        desc.vertexFunction = silkVert
        desc.fragmentFunction = silkFrag
        desc.colorAttachments[0]?.pixelFormat = pixelFormat
        let pipeline = try device.makeRenderPipelineState(descriptor: desc)
        silkPipelines[pixelFormat] = pipeline
        return pipeline
    }

    /// Blurs `texture` in place, one axis per render pass.
    ///
    /// Drawn on purpose: a single compute pass per frame, such as
    /// `MPSImageGaussianBlur`, makes the driver keep about 40 MB of compute
    /// buffers resident for as long as the backdrop runs.
    func encodeGaussianBlur(
        of texture: MTLTexture,
        scratch: MTLTexture,
        sigma: Float,
        into commandBuffer: MTLCommandBuffer
    ) -> Bool {
        if sigma != blurTapsSigma {
            blurTaps = Self.gaussianTaps(sigma: sigma)
            blurTapsSigma = sigma
        }
        let passes = [
            (source: texture, target: scratch, step: SIMD2<Float>(1 / Float(texture.width), 0), extent: texture.width),
            (source: scratch, target: texture, step: SIMD2<Float>(0, 1 / Float(texture.height)), extent: texture.height)
        ]
        for pass in passes {
            let passDesc = MTLRenderPassDescriptor()
            passDesc.colorAttachments[0].texture = pass.target
            passDesc.colorAttachments[0].loadAction = .dontCare
            passDesc.colorAttachments[0].storeAction = .store
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDesc) else { return false }
            encoder.label = "Pass1b.GaussianBlur"
            encoder.setRenderPipelineState(blurPipeline)
            encoder.setFragmentTexture(pass.source, index: 0)
            // Tap `i` starts `2i - 1` texels out. Past the extent it only reads the border.
            let count = min(blurTaps.count, pass.extent / 2 + 1)
            var uniforms = GaussianBlurUniforms(params: SIMD4<Float>(pass.step.x, pass.step.y, Float(count), 0))
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<GaussianBlurUniforms>.stride, index: 0)
            encoder.setFragmentBytes(blurTaps, length: count * MemoryLayout<SIMD2<Float>>.stride, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }
        return true
    }

    /// One side of a normalized Gaussian out to three sigma, as (distance in
    /// texels, weight). The first tap is the center, each later one merges two
    /// neighboring texels into one linear sample.
    static func gaussianTaps(sigma: Float) -> [SIMD2<Float>] {
        func weight(_ distance: Int) -> Float { exp(-Float(distance * distance) / (2 * sigma * sigma)) }
        var taps: [SIMD2<Float>] = [SIMD2(0, 1)]
        var total: Float = 1
        for near in stride(from: 1, through: Int((sigma * 3).rounded(.up)), by: 2) {
            let inner = weight(near), outer = weight(near + 1)
            taps.append(SIMD2(Float(near) + outer / (inner + outer), inner + outer))
            total += 2 * (inner + outer)
        }
        return taps.map { SIMD2($0.x, $0.y / total) }
    }

    private func ensureBlendedArtworkTexture() throws -> MTLTexture {
        if let existing = blendedArtworkTex {
            return existing
        }
        let tex = try makeIntermediateTexture(
            width: Self.artworkResolution,
            height: Self.artworkResolution,
            usage: [.renderTarget, .shaderRead],
            label: "BlendedArtwork"
        )
        blendedArtworkTex = tex
        return tex
    }

    private func ensureQuarterTextures(forTargetWidth targetWidth: Int, targetHeight: Int) throws {
        let rawW = max(Self.minQuarterDimension, max(targetWidth, 1) / 4)
        let rawH = max(Self.minQuarterDimension, max(targetHeight, 1) / 4)
        let maxRaw = max(rawW, rawH)
        let desiredW: Int
        let desiredH: Int
        if maxRaw > Self.maxQuarterDimension {
            let downscale = Double(Self.maxQuarterDimension) / Double(maxRaw)
            desiredW = max(Self.minQuarterDimension, Int((Double(rawW) * downscale).rounded()))
            desiredH = max(Self.minQuarterDimension, Int((Double(rawH) * downscale).rounded()))
        } else {
            desiredW = rawW
            desiredH = rawH
        }

        if composedTex != nil && blurScratchTex != nil && quarterSize.width == desiredW && quarterSize.height == desiredH {
            return
        }

        composedTex = try makeIntermediateTexture(
            width: desiredW,
            height: desiredH,
            usage: [.renderTarget, .shaderRead],
            label: "QuarterComposed"
        )
        blurScratchTex = try makeIntermediateTexture(
            width: desiredW,
            height: desiredH,
            usage: [.renderTarget, .shaderRead],
            label: "QuarterBlurScratch"
        )
        quarterSize = (desiredW, desiredH)
    }

    private func makeIntermediateTexture(
        width: Int,
        height: Int,
        usage: MTLTextureUsage,
        label: String
    ) throws -> MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = usage
        desc.storageMode = .private
        guard let tex = device.makeTexture(descriptor: desc) else {
            throw RendererError.resourceAllocationFailed("Intermediate texture \(label)")
        }
        tex.label = "MelismaBackground.\(label)"
        return tex
    }

    private func makeArtworkTexture(from cgImage: CGImage) -> MTLTexture? {
        let size = Self.artworkResolution
        let bytesPerRow = size * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * size)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        // Fill opaque dark base first so transparent artwork regions never expose uninitialized bytes
        context.setFillColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        return uploadRGBA8Texture(pixels: pixels, width: size, height: size, label: "Artwork")
    }

    private func makeFallbackTexture() throws -> MTLTexture {
        let size = 64
        let bytesPerRow = size * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * size)

        for y in 0..<size {
            let fy = Float(y) / Float(size - 1)
            for x in 0..<size {
                let fx = Float(x) / Float(size - 1)
                // Soft deep-slate ambient gradient so nil artwork renders a calm slate glow
                let glowA = exp(-((fx - 0.28) * (fx - 0.28) + (fy - 0.34) * (fy - 0.34)) / 0.24)
                let glowB = exp(-((fx - 0.74) * (fx - 0.74) + (fy - 0.68) * (fy - 0.68)) / 0.28)

                let r = min(max(0.08 + 0.07 * glowA + 0.05 * glowB, 0), 1)
                let g = min(max(0.10 + 0.08 * glowA + 0.09 * glowB, 0), 1)
                let b = min(max(0.14 + 0.13 * glowA + 0.12 * glowB, 0), 1)

                let offset = y * bytesPerRow + x * 4
                pixels[offset + 0] = UInt8((r * 255).rounded())
                pixels[offset + 1] = UInt8((g * 255).rounded())
                pixels[offset + 2] = UInt8((b * 255).rounded())
                pixels[offset + 3] = 255
            }
        }

        guard let tex = uploadRGBA8Texture(pixels: pixels, width: size, height: size, label: "Fallback") else {
            throw RendererError.resourceAllocationFailed("Fallback texture")
        }
        return tex
    }

    private static func makeBlueNoiseTexture(device: MTLDevice) throws -> MTLTexture {
        let dim = FluidBackdropBlueNoise.dimension
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm,
            width: dim,
            height: dim,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: desc) else {
            throw RendererError.resourceAllocationFailed("BlueNoiseTexture")
        }
        texture.label = "MelismaBackground.BlueNoise64"
        FluidBackdropBlueNoise.bytes.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, dim, dim),
                mipmapLevel: 0,
                withBytes: baseAddress,
                bytesPerRow: dim
            )
        }
        return texture
    }

    private func uploadRGBA8Texture(pixels: [UInt8], width: Int, height: Int, label: String) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: desc) else { return nil }
        texture.label = "MelismaBackground.\(label)"

        pixels.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, width, height),
                mipmapLevel: 0,
                withBytes: baseAddress,
                bytesPerRow: width * 4
            )
        }
        return texture
    }
}
