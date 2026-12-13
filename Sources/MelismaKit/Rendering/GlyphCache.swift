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
            pruneToBudgetLocked()
            lock.unlock()
        }
    }

    func hasGlyph(_ placement: GlyphPlacement, scale: Double) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return entries[key(placement, scale: scale)] != nil
    }

    /// Returns the cached mask, rasterising it on the calling thread when needed.
    func glyph(_ placement: GlyphPlacement, scale: Double) -> Entry? {
        lock.lock(); defer { lock.unlock() }
        let lookup = key(placement, scale: scale)
        stamp &+= 1
        if var entry = entries[lookup] {
            entry.stamp = stamp
            entries[lookup] = entry
            return entry
        }
        let font = placement.font
        let size = CTFontGetSize(font)
        let padding = max(2, size * 0.12)
        let height = max(size * 1.2, CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font))
        let logical = CGSize(width: ceil(placement.width + padding * 2), height: ceil(height + padding * 2))
        let width = max(1, Int(ceil(logical.width * scale)))
        let pixels = max(1, Int(ceil(logical.height * scale)))
        guard width < 16384, pixels < 16384,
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
        let entry = Entry(image: image, size: logical, padding: padding, bytes: width * pixels, stamp: stamp)
        while storedBytes + entry.bytes > storedBudget, let oldest = entries.min(by: { $0.value.stamp < $1.value.stamp }) {
            storedBytes -= oldest.value.bytes
            entries.removeValue(forKey: oldest.key)
        }
        if entry.bytes <= storedBudget {
            entries[lookup] = entry
            storedBytes += entry.bytes
        }
        storedMisses += 1
        return entry
    }

    func removeAll() {
        lock.lock()
        entries.removeAll(keepingCapacity: false)
        storedBytes = 0
        lock.unlock()
    }

    func prune(targetBytes: Int) {
        lock.lock()
        while storedBytes > targetBytes, let oldest = entries.min(by: { $0.value.stamp < $1.value.stamp }) {
            storedBytes -= oldest.value.bytes
            entries.removeValue(forKey: oldest.key)
        }
        lock.unlock()
    }

    private func pruneToBudgetLocked() {
        while storedBytes > storedBudget, let oldest = entries.min(by: { $0.value.stamp < $1.value.stamp }) {
            storedBytes -= oldest.value.bytes
            entries.removeValue(forKey: oldest.key)
        }
    }

    private func key(_ placement: GlyphPlacement, scale: Double) -> String {
        let font = placement.font
        return "\(CTFontCopyPostScriptName(font))|\(CFHash(font))|\(CTFontGetSize(font))|\(scale)|\(placement.text)"
    }
}
