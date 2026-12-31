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
public final class BackdropRenderPass: @unchecked Sendable {
    /// Rendering stride and visual grading options for `BackdropRenderPass`.
    public struct Configuration: Equatable, Sendable {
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
    private var presentFormat: MTLPixelFormat?
    private var frameCounter = 0
    private var lastHostTime: Double?
    private var forceRedraw = true
    private var artworkInstalled = false

    // Producers only publish values. Texture uploads and simulation changes
    // happen together on the encoding side, never while holding inputLock.
    private struct Inputs {
        var configuration = Configuration()
        var artwork: CGImage?
        var playing = false
        var audio = BackdropAudioEnergy.zero
        var reduceMotion = false
    }

    private let inputLock = NSLock()
    private let renderLock = NSLock()
    private var inputs = Inputs()
    private var applied = Inputs()

    // The display link reads demand without waiting for a GPU encode. An
    // input published during encode must survive that frame's completion.
    private var inputsDirty = true
    private var animating = false
    package var needsFrame: Bool {
        inputLock.withLock { inputsDirty || animating }
    }

    public var configuration: Configuration {
        get { inputLock.withLock { inputs.configuration } }
        set {
            inputLock.withLock {
                if inputs.configuration == newValue { return }
                inputs.configuration = newValue
                inputsDirty = true
            }
        }
    }

    public var artwork: CGImage? {
        get { inputLock.withLock { inputs.artwork } }
        set {
            inputLock.withLock {
                if inputs.artwork === newValue { return }
                inputs.artwork = newValue
                inputsDirty = true
            }
        }
    }

    public var isPlaying: Bool {
        get { inputLock.withLock { inputs.playing } }
        set {
            inputLock.withLock {
                if inputs.playing == newValue { return }
                inputs.playing = newValue
                inputsDirty = true
            }
        }
    }

    public var audioEnergy: BackdropAudioEnergy {
        get { inputLock.withLock { inputs.audio } }
        set { inputLock.withLock { inputs.audio = newValue } }
    }

    /// Indicates whether system Reduce Motion is currently active for `.system` behavior.
    public var isReduceMotionEnabled: Bool {
        get { inputLock.withLock { inputs.reduceMotion } }
        set {
            inputLock.withLock {
                if inputs.reduceMotion == newValue { return }
                inputs.reduceMotion = newValue
                inputsDirty = true
            }
        }
    }

    public var frameStride: Int {
        get { configuration.frameStride }
        set {
            inputLock.withLock {
                let stride = max(1, newValue)
                guard inputs.configuration.frameStride != stride else { return }
                inputs.configuration.frameStride = stride
                inputsDirty = true
            }
        }
    }

    private func applyInputs() {
        let next = inputLock.withLock {
            // Keep the clock alive while the render queue consumes a change.
            if inputsDirty { animating = true }
            inputsDirty = false
            return inputs
        }
        if next.configuration != applied.configuration || next.reduceMotion != applied.reduceMotion { forceRedraw = true }
        if next.artwork !== applied.artwork {
            renderer.updateArtwork(next.artwork, animated: artworkInstalled)
            state.beginArtworkTransition(animated: artworkInstalled, duration: next.configuration.backdrop.crossfadeDuration)
            artworkInstalled = artworkInstalled || next.artwork != nil
            forceRedraw = true
        }
        let reduced = next.configuration.backdrop.reduceMotionBehavior.isReduced(system: next.reduceMotion)
        state.setPlaying(next.playing, reduceMotion: reduced)
        state.setTargetAudio(next.audio, reduceMotion: reduced)
        applied = next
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
        guard target.width > 0, target.height > 0,
              target.device.registryID == device.registryID,
              commandBuffer.device.registryID == device.registryID,
              target.sampleCount == 1 else { return false }
        renderLock.lock()
        defer { renderLock.unlock() }
        applyInputs()
        let configuration = applied.configuration
        let dt: Double
        if let lastHostTime {
            dt = max(0, min(hostTime - lastHostTime, 0.1))
        } else {
            dt = 0
        }
        lastHostTime = hostTime

        let wasSettled = state.hasRenderedSettledFrame
        let effectiveReduceMotion = configuration.backdrop.reduceMotionBehavior.isReduced(system: applied.reduceMotion)
        let keepRunning = state.step(deltaTime: dt, configuration: configuration.backdrop, reduceMotion: effectiveReduceMotion)
        defer { inputLock.withLock { animating = keepRunning } }
        let size = CGSize(width: target.width, height: target.height)

        frameCounter += 1
        let stride = max(1, configuration.frameStride)
        let needsRedraw = forceRedraw
            || cacheTexture == nil
            || cacheSize != size
            // Do not leave a half-faded cover in the cache at a large stride.
            || (!keepRunning && !wasSettled)
            || (keepRunning && (stride == 1 || frameCounter % stride == 0))
        let meshChanged = state.activeMeshVariant != lastRenderedMeshVariant
        let shouldRender = needsRedraw || meshChanged

        if shouldRender {
            guard let cache = ensureCache(size: size, commandBuffer: commandBuffer) else { return false }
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
            guard encoded else { forceRedraw = true; return false }
            lastRenderedMeshVariant = state.activeMeshVariant
            forceRedraw = false
        }

        return present(into: target, commandBuffer: commandBuffer)
    }

    public func releaseResources() {
        renderLock.lock()
        defer { renderLock.unlock() }
        lastHostTime = nil
        cacheTexture = nil
        cacheSize = .zero
        forceRedraw = true
        renderer.releaseIntermediateTextures()
        inputLock.withLock { inputsDirty = true }
    }

    // MARK: - Private

    private var lastRenderedMeshVariant = -1

    private func ensureCache(size: CGSize, commandBuffer: MTLCommandBuffer) -> MTLTexture? {
        if let cacheTexture, cacheSize == size { return cacheTexture }
        // Match the FP16 precision of the shared MelismaStage surface so the cached backdrop
        // preserves full floating-point gradients with zero quantization banding and zero dither noise.
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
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
        if presentPipeline == nil || presentFormat != target.pixelFormat {
            presentPipeline = makePresentPipeline(format: target.pixelFormat)
            presentFormat = target.pixelFormat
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
