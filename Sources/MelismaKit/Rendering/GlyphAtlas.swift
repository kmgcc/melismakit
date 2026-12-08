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
/// * `drain`/`flush` let a caller pull queued rasterisation onto its own thread
///   within a time budget, so deterministic rendering stays reproducible;
/// * `takeUploads` hands the render queue a batch of regions to blit before the
///   frame is encoded.
///
/// Masks are packed with a one pixel gutter so linear sampling never bleeds
/// between neighbours. Pages are allocated lazily; when every page is full the
/// atlas resets once and rebuilds from the glyphs that are still on screen.
final class GlyphAtlas: @unchecked Sendable {
    struct Slot {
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

        func reset() {
            cursorX = 0
            cursorY = 0
            shelfHeight = 0
        }
    }

    private let lock = NSLock()
    private let cache: GlyphCache
    private let device: MTLDevice
    private let pageSize: Int
    private let maxPages: Int
    private let gutter = 2

    private var pages: [Page] = []
    private var slots: [String: Slot] = [:]
    private var pending: [Job] = []
    private var pendingKeys: Set<String> = []
    private var failedKeys: Set<String> = []
    private var uploads: [Upload] = []
    private var rasterQueue = DispatchQueue(label: "MelismaKit.GlyphRaster", qos: .userInitiated)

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

    var pageTextures: [MTLTexture] {
        lock.lock(); defer { lock.unlock() }
        return pages.map(\.texture)
    }

    var hasPendingRasterization: Bool {
        lock.lock(); defer { lock.unlock() }
        return !pending.isEmpty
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
        let lookup = Self.key(placement, scale: scale)
        lock.lock()
        if let slot = slots[lookup] {
            lock.unlock()
            return slot
        }
        let shouldSchedule = !pendingKeys.contains(lookup) && !failedKeys.contains(lookup)
        if shouldSchedule {
            pendingKeys.insert(lookup)
            pending.append(Job(key: lookup, placement: placement, scale: scale))
        }
        lock.unlock()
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
            pending.append(Job(key: lookup, placement: placement, scale: scale))
            added = true
        }
        lock.unlock()
        if added { scheduleBackgroundDrain() }
    }

    // MARK: - Rasterisation control

    /// Rasterises queued masks on the calling thread until `budget` seconds elapse.
    func drain(budget: Double) {
        let deadline = CFAbsoluteTimeGetCurrent() + max(0, budget)
        while true {
            lock.lock()
            let empty = pending.isEmpty
            lock.unlock()
            if empty { return }
            _ = processOneJob()
            if CFAbsoluteTimeGetCurrent() >= deadline { return }
        }
    }

    /// Rasterises every queued mask on the calling thread.
    func flush() {
        while processOneJob() {}
    }

    func takeUploads() -> [Upload] {
        lock.lock(); defer { lock.unlock() }
        let batch = uploads
        uploads.removeAll(keepingCapacity: true)
        return batch
    }

    /// CPU mirror for a page, consumed by the renderer's blit encoder.
    func stagingBuffer(at index: Int) -> MTLBuffer? {
        lock.lock(); defer { lock.unlock() }
        return pages.indices.contains(index) ? pages[index].buffer : nil
    }

    /// Drops every page and slot. Used when the render scale changes or the
    /// atlas exhausted its page budget.
    func reset() {
        lock.lock()
        pages.forEach { $0.reset() }
        slots.removeAll(keepingCapacity: true)
        uploads.removeAll(keepingCapacity: true)
        pending.removeAll(keepingCapacity: true)
        pendingKeys.removeAll(keepingCapacity: true)
        failedKeys.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    // MARK: - Rasterisation

    private func scheduleBackgroundDrain() {
        rasterQueue.async { [weak self] in
            guard let self else { return }
            var produced = false
            while self.processOneJob() { produced = true }
            guard produced, let notify = self.onGlyphsReady else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { notify() }
            }
        }
    }

    /// Pops one job, rasterises and packs it. Returns `false` when no work is queued.
    @discardableResult
    private func processOneJob() -> Bool {
        lock.lock()
        guard !pending.isEmpty else {
            lock.unlock()
            return false
        }
        let job = pending.removeFirst()
        lock.unlock()

        guard let entry = cache.glyph(job.placement, scale: job.scale) else {
            lock.lock()
            pendingKeys.remove(job.key)
            failedKeys.insert(job.key)
            lock.unlock()
            return true
        }
        let pixelWidth = entry.image.width
        let pixelHeight = entry.image.height

        lock.lock()
        pendingKeys.remove(job.key)
        var packed: Slot?
        if let rect = allocateLocked(width: pixelWidth, height: pixelHeight, scale: job.scale, key: job.key) {
            packed = rect
        }
        if let slot = packed, let page = pages.indices.contains(slot.page) ? pages[slot.page] : nil {
            writePixels(image: entry.image, into: page, slot: slot)
            uploads.append(Upload(
                page: slot.page,
                x: slot.originX,
                y: slot.originY,
                width: pixelWidth,
                height: pixelHeight
            ))
            slots[job.key] = slot
        } else {
            failedKeys.insert(job.key)
        }
        lock.unlock()
        return true
    }

    /// Shelf allocator. Lyrics glyphs share a font size, so a shelf packs them
    /// with very little waste while staying O(1) per glyph.
    private func allocateLocked(width: Int, height: Int, scale: Double, key: String) -> Slot? {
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
        if pages.count < maxPages, let page = makePage() {
            pages.append(page)
            return attempt(on: page, index: pages.count - 1)
        }
        // Page budget exhausted: rebuild the atlas from scratch. Only very long
        // documents reach this, and the next frames repopulate what is visible.
        guard !pages.isEmpty else { return nil }
        pages.forEach { $0.reset() }
        slots.removeAll(keepingCapacity: true)
        uploads.removeAll(keepingCapacity: true)
        failedKeys.remove(key)
        if let slot = attempt(on: pages[0], index: 0) { return slot }
        return nil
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
        return "\(CTFontCopyPostScriptName(font))|\(CTFontGetSize(font))|\(quantisedScale)|\(placement.text)"
    }
}
