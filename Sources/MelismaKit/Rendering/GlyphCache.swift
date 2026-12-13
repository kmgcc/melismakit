// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// Bounded, shared glyph mask cache.
///
/// Text is shaped only on layout/cache misses. Entries hold a tight,
/// single-channel alpha mask (8 bits per pixel) instead of a premultiplied
/// colour bitmap: the Metal renderer uploads the mask into a `.r8Unorm` glyph
/// atlas and resolves colour, sweep and glow per fragment. Halo expansion that
/// used to require generous transparent padding inside the bitmap is now done
/// on the GPU, so the padding only needs to cover antialiasing overhang.
///
/// The cache is accessed from the layout pass (main thread) and from the glyph
/// rasterisation queue, so every entry point is lock protected.
final class GlyphCache: @unchecked Sendable {
    struct Entry {
        let image: CGImage
        let scale: Double
        /// Logical (point) size of the padded mask box.
        let size: CGSize
        /// Transparent margin between the box edge and the glyph ink origin.
        let padding: Double
        let bytes: Int
        var stamp: UInt64
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var stamp: UInt64 = 0
    private var generation: UInt64 = 0
    private var storedBytes = 0
    private var storedMisses = 0
    private var storedBudget = 6 * 1024 * 1024

    /// Bytes currently resident in the CPU cache.
    var bytes: Int {
        lock.lock(); defer { lock.unlock() }
        return storedBytes
    }

    /// Number of masks rasterised since the last `removeAll()`.
    var misses: Int {
        lock.lock(); defer { lock.unlock() }
        return storedMisses
    }

    var budget: Int {
        get {
            lock.lock(); defer { lock.unlock() }
            return storedBudget
        }
        set {
            lock.lock()
            storedBudget = newValue
            pruneLocked(to: storedBudget)
            lock.unlock()
        }
    }

    /// Keep an entire shaped run together. Long translations may exceed a
    /// page at Retina scale; only the mask resolution changes, never layout
    /// or sweep coordinates. Compute the limit before allocating any bitmap.
    func glyph(_ placement: GlyphPlacement, scale requestedScale: Double,
               maxPixelDimension: Int = 16383) -> Entry? {
        guard requestedScale.isFinite, requestedScale > 0, maxPixelDimension > 0,
              placement.width.isFinite, placement.width >= 0 else { return nil }
        let font = placement.font
        let size = CTFontGetSize(font)
        let padding = max(2, size * 0.12)
        let height = max(size * 1.2, CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font))
        let logical = CGSize(width: ceil(placement.width + padding * 2), height: ceil(height + padding * 2))
        let limit = Double(min(16383, maxPixelDimension))
        let extent = Double(max(logical.width, logical.height))
        guard extent.isFinite, extent > 0 else { return nil }
        let scale = extent * requestedScale <= limit ? requestedScale : (limit - 0.5) / extent
        let lookup = key(placement, scale: scale)
        lock.lock()
        if let entry = hitLocked(lookup) {
            lock.unlock()
            return entry
        }
        let epoch = generation
        lock.unlock()

        // Never hold the lock across CoreText shaping or bitmap allocation.
        // Live frames also read the counters under this lock.
        let width = max(1, Int(ceil(logical.width * scale)))
        let pixels = max(1, Int(ceil(logical.height * scale)))
        guard width <= maxPixelDimension, pixels <= maxPixelDimension,
              let context = CGContext(
                data: nil,
                width: width,
                height: pixels,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
              )
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        // Gamma/luminance are irrelevant here: the mask only carries coverage.
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.textPosition = CGPoint(x: padding, y: logical.height - padding - CTFontGetAscent(font))
        CTLineDraw(TextLayoutEngine.shape(placement.text, font: font), context)
        guard let image = context.makeImage() else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let entry = hitLocked(lookup) { return entry }
        stamp &+= 1
        let entry = Entry(image: image, scale: scale, size: logical, padding: padding,
                          bytes: width * pixels, stamp: stamp)
        guard epoch == generation else { return entry }
        storedMisses += 1
        guard entry.bytes <= storedBudget else { return entry }
        pruneLocked(to: storedBudget - entry.bytes)
        entries[lookup] = entry
        storedBytes += entry.bytes
        return entry
    }

    private func hitLocked(_ lookup: String) -> Entry? {
        guard var entry = entries[lookup] else { return nil }
        stamp &+= 1
        entry.stamp = stamp
        entries[lookup] = entry
        return entry
    }

    func removeAll() {
        lock.lock()
        generation &+= 1
        entries.removeAll(keepingCapacity: false)
        storedBytes = 0
        lock.unlock()
    }

    func prune(targetBytes: Int) {
        lock.lock()
        pruneLocked(to: targetBytes)
        lock.unlock()
    }

    private func pruneLocked(to target: Int) {
        guard storedBytes > target else { return }
        // One scan for a typical replacement; sort only when a larger mask
        // requires multiple victims, avoiding quadratic work on budget cuts.
        if let oldest = entries.min(by: { $0.value.stamp < $1.value.stamp }) {
            entries.removeValue(forKey: oldest.key)
            storedBytes -= oldest.value.bytes
        }
        guard storedBytes > target else { return }
        for victim in entries.sorted(by: { $0.value.stamp < $1.value.stamp }) {
            entries.removeValue(forKey: victim.key)
            storedBytes -= victim.value.bytes
            if storedBytes <= target { break }
        }
    }

    private func key(_ placement: GlyphPlacement, scale: Double) -> String {
        let font = placement.font
        return "\(CTFontCopyPostScriptName(font))|\(CFHash(font))|\(CTFontGetSize(font))|\(scale)|\(placement.text)"
    }
}
