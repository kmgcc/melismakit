import Foundation
import Metal
import QuartzCore

/// Serial GPU submission for a lyrics surface.
///
/// Steady-state frames use a latest-frame slot. A geometry change drains
/// that slot and presents its matching drawable in the view's transaction.
final class MetalRenderQueue: @unchecked Sendable {
    /// Drawable provider. `MelismaStage` swaps this for its own shared canvas.
    var presentationLayer: CAMetalLayer
    private let renderer: LyricsMetalRenderer
    private let queue = DispatchQueue(label: "MelismaKit.MetalRender", qos: .userInteractive)
    // One frame in flight: the renderer's blur pyramid and glow textures are
    // reused between passes, so overlapping frames would read partial results.
    private let inFlight = DispatchSemaphore(value: 1)
    private let lock = NSLock()

    private var pendingSnapshot: LyricsRenderSnapshot?
    private var renderScheduled = false
    private var paused = false

    private var storedGPUMilliseconds: Double = 0
    private var storedDrawCalls: Int = 0

    /// Encodes content that shares the canvas before the lyrics passes.
    /// `MelismaStage` installs the animated backdrop here.
    var encodeBackdrop: ((MTLCommandBuffer, MTLTexture, Double) -> Bool)?
    var onCompleted: (@Sendable (Double, Double, Int) -> Void)?
    var onPresented: (@Sendable (Double) -> Void)?

    init(layer: CAMetalLayer, renderer: LyricsMetalRenderer) {
        self.presentationLayer = layer
        self.renderer = renderer
    }

    var gpuMilliseconds: Double {
        lock.lock(); defer { lock.unlock() }
        return storedGPUMilliseconds
    }

    var drawCalls: Int {
        lock.lock(); defer { lock.unlock() }
        return storedDrawCalls
    }

    // MARK: - Submission

    func submit(_ snapshot: LyricsRenderSnapshot) {
        lock.lock()
        guard !paused else { lock.unlock(); return }
        pendingSnapshot = snapshot
        guard !renderScheduled else { lock.unlock(); return }
        renderScheduled = true
        lock.unlock()
        queue.async { [weak self] in self?.renderLoop() }
    }

    /// Called from layout, while the new view bounds are in the active Core
    /// Animation transaction. The old drawable must not be stretched into
    /// those bounds or presented after this frame. `alongside` runs in the
    /// same transaction once the new drawable exists.
    @MainActor
    func submitResized(_ snapshot: LyricsRenderSnapshot, alongside: () -> Void = {}) -> Bool {
        lock.lock()
        pendingSnapshot = nil
        let pausedNow = paused
        lock.unlock()
        guard !pausedNow else { return false }

        // A drawable keeps its layer alive, so it must not wait for the pool of
        // the caller: AppKit may not drain that one before the next event.
        return autoreleasepool {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let drawable = queue.sync {
                // The previous frame presents from a Metal callback thread. With
                // `presentsWithTransaction` already set it would present into an
                // implicit transaction there, which nothing commits and which
                // retains the layer with its drawables until the thread exits.
                waitForFrameInFlight()
                let layer = presentationLayer
                layer.presentsWithTransaction = true
                layer.contentsScale = snapshot.drawableScale
                layer.drawableSize = snapshot.drawableSize
                return encode(snapshot, synchronizingPresentation: true)
            }
            if let drawable {
                drawable.present()
                alongside()
            }
            CATransaction.commit()
            presentationLayer.presentsWithTransaction = false
            return drawable != nil
        }
    }

    /// Frees the swapchain of `layer`, leaving one clear pixel on screen.
    ///
    /// Shrinking `drawableSize` alone keeps the surfaces that were already
    /// presented, and clearing `contents` leaks them. Changing the pixel
    /// format retires the whole swapchain, also for hidden or detached layers.
    @MainActor
    func discardDrawables(of layer: CAMetalLayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        queue.sync {
            let format = layer.pixelFormat
            layer.pixelFormat = format == .bgra8Unorm ? .rgba16Float : .bgra8Unorm
            layer.drawableSize = CGSize(width: 1, height: 1)
            layer.presentsWithTransaction = true
            autoreleasepool {
                let pass = MTLRenderPassDescriptor()
                guard let drawable = layer.nextDrawable(),
                      let buffer = renderer.commandQueueHandle.makeCommandBuffer() else { return }
                pass.colorAttachments[0].texture = drawable.texture
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                pass.colorAttachments[0].storeAction = .store
                buffer.label = "MelismaKit.DiscardDrawables"
                buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
                buffer.commit()
                buffer.waitUntilScheduled()
                drawable.present()
            }
            layer.presentsWithTransaction = false
            layer.pixelFormat = format
        }
        CATransaction.commit()
    }

    func pause() {
        lock.lock()
        paused = true
        pendingSnapshot = nil
        lock.unlock()
    }

    func resume() {
        lock.lock()
        paused = false
        lock.unlock()
    }

    /// Blocks until every submitted frame has been consumed. Called when the
    /// surface is hidden or the app leaves the foreground.
    func waitUntilIdle() {
        queue.sync { waitForFrameInFlight() }
    }

    /// Render queue only. The frame has presented once its buffer completed.
    private func waitForFrameInFlight() {
        inFlight.wait()
        inFlight.signal()
    }

    /// Runs `work` on the render queue. Used for offscreen snapshots so they
    /// cannot race the shared intermediate textures.
    func sync<T>(_ work: () -> T) -> T {
        queue.sync(execute: work)
    }

    // MARK: - Scheduling

    private func renderLoop() {
        while true {
            lock.lock()
            let snapshot = pendingSnapshot
            pendingSnapshot = nil
            let pausedNow = paused
            if snapshot == nil {
                renderScheduled = false
                lock.unlock()
                return
            }
            lock.unlock()
            guard !pausedNow, let snapshot else { continue }
            autoreleasepool { _ = encode(snapshot) }
        }
    }

    private func encode(_ snapshot: LyricsRenderSnapshot, synchronizingPresentation: Bool = false) -> CAMetalDrawable? {
        let layer = presentationLayer
        let pixelSize = snapshot.drawableSize
        guard layer.drawableSize == pixelSize else { return nil }
        inFlight.wait()
        guard let drawable = layer.nextDrawable(),
              drawable.texture.width == Int(pixelSize.width),
              drawable.texture.height == Int(pixelSize.height),
              let commandBuffer = renderer.commandQueueHandle.makeCommandBuffer()
        else {
            inFlight.signal()
            return nil
        }
        commandBuffer.label = "MelismaKit.Frame"

        let hasBackdrop = encodeBackdrop?(commandBuffer, drawable.texture, snapshot.hostTime) ?? false
        let encoded = renderer.encode(
            snapshot,
            target: drawable.texture,
            commandBuffer: commandBuffer,
            loadExisting: hasBackdrop
        )
        guard encoded else {
            // A stale generation may still have encoded the host backdrop.
            commandBuffer.addCompletedHandler { [inFlight] _ in inFlight.signal() }
            commandBuffer.commit()
            return nil
        }
        #if os(macOS)
        if let onPresented {
            drawable.addPresentedHandler { onPresented($0.presentedTime) }
        }
        #endif
        if !synchronizingPresentation { commandBuffer.present(drawable) }
        let drawCalls = renderer.lastDrawCalls
        commandBuffer.addCompletedHandler { [weak self, inFlight, onCompleted] buffer in
            defer { inFlight.signal() }
            guard let self else { return }
            let duration = max(0, (buffer.gpuEndTime - buffer.gpuStartTime) * 1000)
            self.lock.lock()
            self.storedGPUMilliseconds = duration
            self.storedDrawCalls = drawCalls
            self.lock.unlock()
            onCompleted?(buffer.gpuEndTime, duration, drawCalls)
        }
        commandBuffer.commit()
        if synchronizingPresentation {
            commandBuffer.waitUntilScheduled()
            return drawable
        }
        return nil
    }
}
