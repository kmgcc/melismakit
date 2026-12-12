import Foundation
import Metal

/// Owned by the serial renderer. Scratch textures are reused within a command
/// buffer. Each row needs a distinct result until the final canvas pass.
final class RowBlurPool {
    struct Size: Hashable {
        let width: Int
        let height: Int

        func reduced(by divisor: Int) -> Size {
            Size(width: width / divisor, height: height / divisor)
        }
    }

    struct Key: Equatable {
        let generation: UInt64?
        let canvas: SIMD2<Float>
        let offset: SIMD2<Float>
        let opacity: Float
        let sigma: Float
        let glyphs: ArraySlice<GlyphInstance>
    }

    private struct Result {
        let texture: MTLTexture
        var key: Key?
    }

    private let device: MTLDevice
    private var results: [Int: Result] = [:]
    private var scratch: [Size: MTLTexture] = [:]
    private var used: Set<Size> = []
    private(set) var hits = 0
    private(set) var bytes = 0
    private let retentionLimit = 48 * 1024 * 1024

    init(device: MTLDevice) { self.device = device }

    func beginFrame(rowCount: Int) {
        hits = 0
        used.removeAll(keepingCapacity: true)
        results = results.filter { $0.key < rowCount }
    }

    func endFrame() {
        scratch = scratch.filter { used.contains($0.key) }
        bytes = 0
        // Only retain a bounded working set between frames. Metal retains
        // encoded resources until the commands have completed.
        func fits(_ texture: MTLTexture) -> Bool {
            // Simulator textures can report zero allocated bytes.
            let cost = max(texture.allocatedSize, texture.width * texture.height * 8)
            guard bytes + cost <= retentionLimit else { return false }
            bytes += cost
            return true
        }
        results = results.filter { fits($0.value.texture) }
        scratch = scratch.filter { fits($0.value) }
    }

    func release() {
        results.removeAll()
        scratch.removeAll()
        bytes = 0
        hits = 0
    }

    func output(index: Int, size: Size, key: Key?) -> (texture: MTLTexture, cached: Bool)? {
        if let result = results[index], result.texture.width == size.width, result.texture.height == size.height {
            if let key, key == result.key {
                hits += 1
                return (result.texture, true)
            }
            results[index]?.key = nil
            return (result.texture, false)
        }
        guard let texture = make(size, label: "Lyrics.Blur.Row") else { return nil }
        results[index] = Result(texture: texture)
        return (texture, false)
    }

    func markEncoded(index: Int, key: Key?) { results[index]?.key = key }

    func temporary(_ size: Size) -> MTLTexture? {
        used.insert(size)
        if let existing = scratch[size] { return existing }
        let texture = make(size, label: "Lyrics.Blur.Scratch")
        scratch[size] = texture
        return texture
    }

    private func make(_ size: Size, label: String) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: size.width, height: size.height, mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        let texture = device.makeTexture(descriptor: descriptor)
        texture?.label = label
        return texture
    }
}
