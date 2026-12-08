// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import Foundation
import Metal
import QuartzCore

/// Serial GPU submission for a lyrics surface.
///
/// The main thread never touches the drawable: it only folds the scene into an
/// immutable snapshot and drops it into the latest-frame slot. If the GPU falls
/// behind, the stale snapshot is discarded instead of queueing up work, so a
/// busy compositor can never stall the display link.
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
    var encodeBackdrop: ((MTLCommandBuffer, MTLTexture, Double) -> Void)?
    /// `true` when the extra pass already produced an opaque canvas, so the
    /// lyrics canvas must load it instead of clearing.
    var preservesExistingCanvas = false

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
        pendingSnapshot = snapshot
        lock.unlock()
        schedule()
    }

    /// Renders the pending snapshot without new scene work (used by `MelismaStage`).
    func flush() {
        schedule()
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
        queue.sync {}
    }

    /// Runs `work` on the render queue. Used for offscreen snapshots so they
    /// cannot race the shared intermediate textures.
    func sync<T>(_ work: () -> T) -> T {
        queue.sync(execute: work)
    }

    // MARK: - Scheduling

    private func schedule() {
        lock.lock()
        if paused || renderScheduled {
            lock.unlock()
            return
        }
        renderScheduled = true
        lock.unlock()
        queue.async { [weak self] in
            self?.renderLoop()
        }
    }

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
            encode(snapshot)
        }
    }

    private func encode(_ snapshot: LyricsRenderSnapshot) {
        let layer = presentationLayer
        guard layer.drawableSize.width >= 1, layer.drawableSize.height >= 1 else { return }
        inFlight.wait()
        guard let drawable = layer.nextDrawable(),
              let commandBuffer = renderer.commandQueueHandle.makeCommandBuffer()
        else {
            inFlight.signal()
            return
        }
        commandBuffer.label = "MelismaKit.Frame"

        encodeBackdrop?(commandBuffer, drawable.texture, snapshot.hostTime)
        renderer.encode(
            snapshot,
            target: drawable.texture,
            commandBuffer: commandBuffer,
            loadExisting: preservesExistingCanvas
        )
        commandBuffer.present(drawable)
        let drawCalls = renderer.lastDrawCalls
        commandBuffer.addCompletedHandler { [weak self] buffer in
            guard let self else { return }
            self.inFlight.signal()
            let duration = max(0, (buffer.gpuEndTime - buffer.gpuStartTime) * 1000)
            self.lock.lock()
            self.storedGPUMilliseconds = duration
            self.storedDrawCalls = drawCalls
            self.lock.unlock()
        }
        commandBuffer.commit()
    }
}
