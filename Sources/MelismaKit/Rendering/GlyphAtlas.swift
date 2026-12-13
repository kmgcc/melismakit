// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import CoreGraphics
import CoreText
import Foundation
import Metal

/// Packs rasterised glyph masks into single-channel `.r8Unorm` pages.
///
/// The atlas is the bridge between the CoreText/cache world and the GPU:
/// * `reserve` is called while building per-frame instances and returns the
///   normalised atlas rect for a glyph, or `nil` while the mask is still being
///   rasterised (the glyph appears on a later frame);
/// * `drain` assists the worker within a budget; `flush` waits for completion;
/// * `takeUploads` hands the render queue a batch of regions to blit before the
///   frame is encoded.
///
/// Masks are packed with a one pixel gutter so linear sampling never bleeds
/// between neighbours. Pages are allocated lazily; when every page is full the
/// atlas resets once and rebuilds from the glyphs that are still on screen.
final class GlyphAtlas: @unchecked Sendable {
    struct Slot {
        let generation: UInt64
        /// `(u0, v0, u1, v1)` in page texture coordinates.
        var uv: SIMD4<Float>
        /// Mask size in points (unscaled); the atlas packs device pixels.
        var pointSize: CGSize
        /// Rasterisation scale this slot was packed at.
        var scale: Double
        var page: Int
        var originX: Int
        var originY: Int
    }

    struct Upload {
        var page: Int
        var x: Int
        var y: Int
        var width: Int
        var height: Int
    }

    private struct Job {
        let generation: UInt64
        var key: String
        var placement: GlyphPlacement
        var scale: Double
    }

    private final class Page {
        let texture: MTLTexture
        /// CPU mirror used as the blit source (`storageModeShared`).
        let buffer: MTLBuffer
        var cursorX = 0
        var cursorY = 0
        var shelfHeight = 0

        init(texture: MTLTexture, buffer: MTLBuffer) {
            self.texture = texture
            self.buffer = buffer
        }
    }

    private let lock = NSCondition()
    private var epoch: UInt64 = 0
    private var processing = 0
    private var scheduled = false

    var generation: UInt64 { lock.withLock { epoch } }

    private let cache: GlyphCache
    private let device: MTLDevice
    private let pageSize: Int
    private let maxPages: Int
    private let gutter = 2

    private var pages: [Page] = []
    private var slots: [String: Slot] = [:]
    private var pending: ArraySlice<Job> = []
    private var pendingKeys: Set<String> = []
    private var failedKeys: Set<String> = []
    private var uploads: [Upload] = []
    private let rasterQueue = DispatchQueue(label: "MelismaKit.GlyphRaster", qos: .userInitiated)

    /// Invoked on the main queue whenever new masks became available.
    var onGlyphsReady: (@MainActor () -> Void)?

    /// Texture bytes currently resident (pages × pageSize² × 1 byte).
    var residentBytes: Int {
        lock.lock(); defer { lock.unlock() }
        return pages.count * pageSize * pageSize
    }

    var pageCount: Int {
        lock.lock(); defer { lock.unlock() }
        return pages.count
    }

    var hasPendingRasterization: Bool {
        lock.withLock { !pending.isEmpty || processing > 0 }
    }

    init?(device: MTLDevice, cache: GlyphCache, pageSize: Int = 2048, maxPages: Int = 4) {
        guard pageSize >= 256, maxPages >= 1 else { return nil }
        self.device = device
        self.cache = cache
        self.pageSize = pageSize
        self.maxPages = maxPages
    }

    // MARK: - Lookup

    /// Returns the atlas slot for a glyph, scheduling its rasterisation when missing.
    func reserve(_ placement: GlyphPlacement, scale: Double) -> Slot? {
        var pending = false
        return reserve(placement, scale: scale, hasPendingGlyphs: &pending)
    }

    func reserve(_ placement: GlyphPlacement, scale: Double, hasPendingGlyphs: inout Bool) -> Slot? {
        let lookup = Self.key(placement, scale: scale)
        lock.lock()
        if let slot = slots[lookup] {
            lock.unlock()
            return slot
        }
        let failed = failedKeys.contains(lookup)
        let shouldSchedule = !failed && !pendingKeys.contains(lookup)
        if shouldSchedule {
            pendingKeys.insert(lookup)
            pending.append(Job(generation: epoch, key: lookup, placement: placement, scale: scale))
        }
        lock.unlock()
        if !failed { hasPendingGlyphs = true }
        if shouldSchedule { scheduleBackgroundDrain() }
        return nil
    }

    /// Queues rasterisation ahead of time (row prewarm / upcoming content).
    func prefetch(_ placements: [GlyphPlacement], scale: Double) {
        var added = false
        lock.lock()
        for placement in placements {
            let lookup = Self.key(placement, scale: scale)
            if slots[lookup] != nil || pendingKeys.contains(lookup) || failedKeys.contains(lookup) { continue }
            pendingKeys.insert(lookup)
            pending.append(Job(generation: epoch, key: lookup, placement: placement, scale: scale))
            added = true
        }
        lock.unlock()
        if added { scheduleBackgroundDrain() }
    }

    // MARK: - Rasterisation control

    /// Rasterises queued masks on the calling thread until `budget` seconds elapse.
    func drain(budget: Double) {
        let deadline = ProcessInfo.processInfo.systemUptime + max(0, budget)
        while ProcessInfo.processInfo.systemUptime < deadline {
            guard processOneJob() else { return }
        }
    }

    /// Include jobs already dequeued by the background worker.
    func flush() {
        lock.lock()
        while !pending.isEmpty || processing > 0 { lock.wait() }
        lock.unlock()
    }

    /// Keep a frame's page bindings and staging storage together. A reset
    /// starts fresh pages; already encoded commands retain the old resources.
    struct Batch {
        let textures: [MTLTexture]
        let buffers: [MTLBuffer]
        let uploads: [Upload]
    }

    func takeUploads(for generation: UInt64?) -> Batch? {
        lock.withLock {
            guard generation == nil || generation == epoch else { return nil }
            let batch = Batch(textures: pages.map(\.texture), buffers: pages.map(\.buffer), uploads: uploads)
            uploads.removeAll()
            return batch
        }
    }

    func restoreUploads(_ batch: Batch) {
        lock.withLock {
            guard let first = batch.textures.first, first === pages.first?.texture else { return }
            uploads.insert(contentsOf: batch.uploads, at: 0)
        }
    }

    func reset() {
        lock.withLock { resetLocked() }
    }

    private func resetLocked() {
        epoch &+= 1
        pages.removeAll()
        slots.removeAll(keepingCapacity: true)
        uploads.removeAll()
        pending.removeAll()
        pendingKeys.removeAll(keepingCapacity: true)
        failedKeys.removeAll(keepingCapacity: true)
        lock.broadcast()
    }

    private func scheduleBackgroundDrain() {
        lock.lock()
        guard !scheduled else { lock.unlock(); return }
        scheduled = true
        lock.unlock()
        rasterQueue.async { [weak self] in
            guard let self else { return }
            while self.processOneJob(background: true) {}
            if let notify = self.onGlyphsReady {
                DispatchQueue.main.async { notify() }
            }
        }
    }

    @discardableResult
    private func processOneJob(background: Bool = false) -> Bool {
        lock.lock()
        guard let job = pending.popFirst() else {
            if background { scheduled = false }
            lock.unlock()
            return false
        }
        processing += 1
        lock.unlock()
        let entry = cache.glyph(job.placement, scale: job.scale, maxPixelDimension: pageSize - gutter)
        lock.lock()
        defer {
            processing -= 1
            lock.broadcast()
            lock.unlock()
        }
        guard job.generation == epoch else { return true }
        pendingKeys.remove(job.key)
        guard let entry,
              let slot = allocateLocked(width: entry.image.width, height: entry.image.height, scale: entry.scale)
        else {
            failedKeys.insert(job.key)
            return true
        }
        let image = entry.image
        writePixels(image: image, into: pages[slot.page], slot: slot)
        uploads.append(Upload(page: slot.page, x: slot.originX, y: slot.originY,
                              width: image.width, height: image.height))
        slots[job.key] = slot
        return true
    }

    /// Shelf allocator. Lyrics glyphs share a font size, so a shelf packs them
    /// with very little waste while staying O(1) per glyph.
    private func allocateLocked(width: Int, height: Int, scale: Double) -> Slot? {
        let cellWidth = width + gutter
        let cellHeight = height + gutter
        guard cellWidth <= pageSize, cellHeight <= pageSize else { return nil }

        func attempt(on page: Page, index: Int) -> Slot? {
            if page.cursorX + cellWidth > pageSize {
                page.cursorX = 0
                page.cursorY += page.shelfHeight
                page.shelfHeight = 0
            }
            if page.cursorY + cellHeight > pageSize { return nil }
            let x = page.cursorX
            let y = page.cursorY
            page.cursorX += cellWidth
            page.shelfHeight = max(page.shelfHeight, cellHeight)
            let pageSizeF = Float(pageSize)
            return Slot(
                generation: epoch,
                uv: SIMD4<Float>(
                    (Float(x) + 0.5) / pageSizeF,
                    (Float(y) + 0.5) / pageSizeF,
                    (Float(x + width) - 0.5) / pageSizeF,
                    (Float(y + height) - 0.5) / pageSizeF
                ),
                pointSize: CGSize(width: Double(width) / scale, height: Double(height) / scale),
                scale: scale,
                page: index,
                originX: x,
                originY: y
            )
        }

        for (index, page) in pages.enumerated() {
            if let slot = attempt(on: page, index: index) { return slot }
        }
        if pages.count == maxPages { resetLocked() }
        guard let page = makePage() else { return nil }
        pages.append(page)
        return attempt(on: page, index: pages.count - 1)
    }

    private func makePage() -> Page? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm,
            width: pageSize,
            height: pageSize,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .private
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.label = "MelismaKit.GlyphAtlas"
        guard let buffer = device.makeBuffer(length: pageSize * pageSize, options: .storageModeShared) else { return nil }
        buffer.label = "MelismaKit.GlyphAtlasStaging"
        return Page(texture: texture, buffer: buffer)
    }

    private func writePixels(image: CGImage, into page: Page, slot: Slot) {
        let data = page.buffer.contents().assumingMemoryBound(to: UInt8.self)
        let originX = slot.originX
        let originY = slot.originY
        guard let provider = image.dataProvider,
              let encoded = provider.data,
              let source = CFDataGetBytePtr(encoded) else { return }
        let sourceStride = image.bytesPerRow
        let width = image.width
        let height = image.height
        guard image.bitsPerComponent == 8, image.bitsPerPixel == 8 else { return }
        for row in 0..<height {
            let destination = data + (originY + row) * pageSize + originX
            let sourceRow = source + row * sourceStride
            destination.update(from: sourceRow, count: width)
        }
    }

    static func key(_ placement: GlyphPlacement, scale: Double) -> String {
        let font = placement.font
        // Quantise the scale so a 0.001 jitter cannot re-rasterise a whole song.
        let quantisedScale = (scale * 100).rounded() / 100
        return "\(CTFontCopyPostScriptName(font))|\(CFHash(font))|\(CTFontGetSize(font))|\(quantisedScale)|\(placement.text)"
    }
}
