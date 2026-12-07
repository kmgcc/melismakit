import Foundation
import Metal

/// Thread-safe per-`MTLDevice` shader library loader & cache.
///
/// Works identically in both `swift build` / `swift test` and Xcode macOS/iOS builds:
/// 1. First attempts precompiled metallib via `device.makeDefaultLibrary(bundle: .module)`.
/// 2. Falls back to compiling `Shaders/FluidBackdrop.metal` directly from `Bundle.module`.
internal final class FluidBackdropShaderLibrary: @unchecked Sendable {
    static let shared = FluidBackdropShaderLibrary()

    enum ShaderError: Error, LocalizedError {
        case shaderSourceNotFound
        case missingFunction(String)

        var errorDescription: String? {
            switch self {
            case .shaderSourceNotFound:
                return "Could not locate Shaders/FluidBackdrop.metal in MelismaBackground bundle."
            case .missingFunction(let name):
                return "Missing Metal shader function '\(name)' in FluidBackdrop.metal."
            }
        }
    }

    private let lock = NSLock()
    private var cache: [ObjectIdentifier: MTLLibrary] = [:]

    private init() {}

    func library(for device: MTLDevice) throws -> MTLLibrary {
        let key = ObjectIdentifier(device)
        lock.lock()
        if let existing = cache[key] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let compiled = try loadLibrary(for: device)

        lock.lock()
        if let existing = cache[key] {
            lock.unlock()
            return existing
        }
        cache[key] = compiled
        lock.unlock()
        return compiled
    }

    private func loadLibrary(for device: MTLDevice) throws -> MTLLibrary {
        if let precompiled = try? device.makeDefaultLibrary(bundle: .module) {
            return precompiled
        }

        let url = Bundle.module.url(
            forResource: "FluidBackdrop",
            withExtension: "metal",
            subdirectory: "Shaders"
        ) ?? Bundle.module.url(
            forResource: "FluidBackdrop",
            withExtension: "metal"
        )

        guard let sourceURL = url else {
            throw ShaderError.shaderSourceNotFound
        }

        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        return try device.makeLibrary(source: source, options: nil)
    }
}
