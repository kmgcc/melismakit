// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import CoreGraphics
import Foundation
import Metal

/// Encodes the animated silk-fold backdrop into a caller-supplied command
/// buffer and target texture.
///
/// The pass keeps the artwork simulation running on every call but re-renders
/// the expensive silk-fold pipeline only every `stride`-th frame: intermediate
/// frames replays the cached backdrop with a single fullscreen convert. That is
/// what lets `MelismaStage` run lyrics at the display rate while the backdrop
/// follows at half rate (60 → 30 fps, 120 → 60 fps).
public final class BackdropRenderPass {
    public struct Configuration {
        /// Re-render the backdrop every `n`-th encoded frame. `1` disables the cache.
        public var frameStride: Int
        public var backdrop: BackdropConfiguration

        public init(frameStride: Int = 2, backdrop: BackdropConfiguration = .standard) {
            self.frameStride = max(1, frameStride)
            self.backdrop = backdrop
        }
    }

    private let device: MTLDevice
    private let renderer: FluidBackdropRenderer
    private var state = FluidBackdropState(isPlaying: false)
    private var cacheTexture: MTLTexture?
    private var cacheSize = CGSize.zero
    private var presentPipeline: MTLRenderPipelineState?
    private var frameCounter = 0
    private var lastHostTime: Double?
    private var forceRedraw = true
    private var artworkInstalled = false

    /// Live configuration; changing it invalidates the cached backdrop.
    public var configuration: Configuration = .init() {
        didSet { forceRedraw = true }
    }

    /// Artwork shown by the backdrop. Passing `nil` restores the built-in fallback.
    public var artwork: CGImage? {
        didSet {
            guard artwork !== oldValue else { return }
            renderer.updateArtwork(artwork, animated: artworkInstalled)
            artworkInstalled = artworkInstalled || artwork != nil
            forceRedraw = true
        }
    }

    /// Whether the simulation should keep breathing. `false` relaxes to a still frame.
    public var isPlaying = false {
        didSet { state.setPlaying(isPlaying) }
    }

    /// Audio-reactive energy, typically the low band of the spectrum analyser.
    public var audioEnergy: BackdropAudioEnergy = .zero {
        didSet { state.setTargetAudio(audioEnergy) }
    }

    public var frameStride: Int {
        get { configuration.frameStride }
        set { configuration.frameStride = max(1, newValue) }
    }

    public init(device: MTLDevice) throws {
        self.device = device
        renderer = try FluidBackdropRenderer(device: device)
        state = FluidBackdropState(isPlaying: false)
        state.randomizeMeshVariant()
    }

    /// Advances the simulation and encodes the backdrop into `target`.
    ///
    /// The target is expected to be a linear extended-sRGB texture: the cached
    /// backdrop is produced in its authored sRGB space and converted by the
    /// final fullscreen pass.
    @discardableResult
    public func encode(into target: MTLTexture, commandBuffer: MTLCommandBuffer, hostTime: Double) -> Bool {
        guard target.width > 0, target.height > 0 else { return false }
        let dt: Double
        if let lastHostTime {
            dt = max(0, min(hostTime - lastHostTime, 0.1))
        } else {
            dt = 0
        }
        lastHostTime = hostTime

        let keepRunning = state.step(deltaTime: dt, configuration: configuration.backdrop)
        let size = CGSize(width: target.width, height: target.height)

        frameCounter += 1
        let stride = max(1, configuration.frameStride)
        let needsRedraw = forceRedraw
            || cacheTexture == nil
            || cacheSize != size
            || (keepRunning && (stride == 1 || frameCounter % stride == 0))
        let meshChanged = state.activeMeshVariant != lastRenderedMeshVariant
        let shouldRender = needsRedraw || meshChanged

        if shouldRender, let cache = ensureCache(size: size, commandBuffer: commandBuffer) {
            let encoded = renderer.encodeAllPasses(
                into: commandBuffer,
                targetTexture: cache,
                time: state.simulationTime,
                morphProgress: state.morphProgress,
                foldIntensityOverride: configuration.backdrop.foldIntensity,
                pauseRelax: state.pauseRelax,
                crossfadeProgress: state.easedCrossfade,
                audioEnergy: state.shapedAudio,
                configuration: configuration.backdrop,
                meshVariant: state.activeMeshVariant
            )
            guard encoded else { return false }
            lastRenderedMeshVariant = state.activeMeshVariant
            forceRedraw = false
        }

        return present(into: target, commandBuffer: commandBuffer)
    }

    public func releaseResources() {
        cacheTexture = nil
        cacheSize = .zero
        forceRedraw = true
        renderer.releaseIntermediateTextures()
    }

    // MARK: - Private

    private var lastRenderedMeshVariant = -1

    private func ensureCache(size: CGSize, commandBuffer: MTLCommandBuffer) -> MTLTexture? {
        if let cacheTexture, cacheSize == size { return cacheTexture }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: Int(size.width),
            height: Int(size.height),
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.label = "MelismaStage.BackdropCache"
        cacheTexture = texture
        cacheSize = size
        return texture
    }

    private func present(into target: MTLTexture, commandBuffer: MTLCommandBuffer) -> Bool {
        guard let cacheTexture else { return false }
        if presentPipeline == nil {
            presentPipeline = makePresentPipeline(format: target.pixelFormat)
        }
        guard let pipeline = presentPipeline else { return false }
        let descriptor = MTLRenderPassDescriptor()
        let attachment = descriptor.colorAttachments[0]!
        attachment.texture = target
        attachment.loadAction = .dontCare
        attachment.storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return false }
        encoder.label = "MelismaStage.BackdropPresent"
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(cacheTexture, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        return true
    }

    private func makePresentPipeline(format: MTLPixelFormat) -> MTLRenderPipelineState? {
        guard let library = try? FluidBackdropShaderLibrary.shared.library(for: device),
              let vertex = library.makeFunction(name: "fullscreen_vertex"),
              let fragment = library.makeFunction(name: "backdrop_present_fragment") else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = format
        descriptor.colorAttachments[0].isBlendingEnabled = false
        descriptor.label = "MelismaStage.BackdropPresent"
        return try? device.makeRenderPipelineState(descriptor: descriptor)
    }
}
