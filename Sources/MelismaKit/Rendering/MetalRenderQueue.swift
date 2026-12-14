// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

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
    /// those bounds or presented after this frame.
    @MainActor
    func submitResized(_ snapshot: LyricsRenderSnapshot) -> Bool {
        lock.lock()
        pendingSnapshot = nil
        let pausedNow = paused
        lock.unlock()
        guard !pausedNow else { return false }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let drawable = queue.sync {
            let layer = presentationLayer
            layer.presentsWithTransaction = true
            layer.contentsScale = snapshot.drawableScale
            layer.drawableSize = snapshot.pixelSize
            return encode(snapshot, synchronizingPresentation: true)
        }
        drawable?.present()
        CATransaction.commit()
        presentationLayer.presentsWithTransaction = false
        return drawable != nil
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
        queue.sync {
            inFlight.wait()
            inFlight.signal()
        }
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
            _ = encode(snapshot)
        }
    }

    private func encode(_ snapshot: LyricsRenderSnapshot, synchronizingPresentation: Bool = false) -> CAMetalDrawable? {
        let layer = presentationLayer
        let pixelSize = snapshot.pixelSize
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
