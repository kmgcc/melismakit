// Metal pipeline construction for the lyrics renderer.

import Foundation
import Metal

/// Thread-safe per-`MTLDevice` loader for `Shaders/LyricsMetal.metal`.
///
/// Mirrors `FluidBackdropShaderLibrary`: a precompiled `default.metallib` is
/// preferred when the package was built by Xcode, otherwise the source is
/// compiled at runtime from the SwiftPM resource bundle.
final class LyricsMetalShaderLibrary: @unchecked Sendable {
    static let shared = LyricsMetalShaderLibrary()

    enum ShaderError: Error, LocalizedError {
        case shaderSourceNotFound
        case missingFunction(String)

        var errorDescription: String? {
            switch self {
            case .shaderSourceNotFound:
                return "Could not locate Shaders/LyricsMetal.metal in the MelismaKit bundle."
            case .missingFunction(let name):
                return "Missing Metal shader function '\(name)' in LyricsMetal.metal."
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
        let url = Bundle.module.url(forResource: "LyricsMetal", withExtension: "metal", subdirectory: "Shaders")
            ?? Bundle.module.url(forResource: "LyricsMetal", withExtension: "metal")
        guard let sourceURL = url else { throw ShaderError.shaderSourceNotFound }
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        return try device.makeLibrary(source: source, options: nil)
    }
}

/// Pipeline states used by `LyricsMetalRenderer`.
///
/// Glyph drawing uses one shader pair specialised three ways through function
/// constants: straight alpha (canvas), premultiplied (intermediate textures)
/// and additive (`plusLighter`).
private enum LyricsBlendStyle { case straight, premultiplied, additive, addWeightedDestination, none }

final class LyricsMetalPipelines {
    static func canReadTarget(_ device: MTLDevice) -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return device.supportsFamily(.apple7)
        #endif
    }

    let glyphStraight: MTLRenderPipelineState
    let glyphPremultiplied: MTLRenderPipelineState
    let glyphAdditive: MTLRenderPipelineState
    let downsample: MTLRenderPipelineState
    let rowBlur: MTLRenderPipelineState
    /// Surface blend variants: the fragment reads the framebuffer and returns
    /// the final composited colour, so every `LyricsBlendMode` is exact.
    let glyphBlend: MTLRenderPipelineState
    let glyphBlendAdditive: MTLRenderPipelineState
    let blurCompositeBlend: MTLRenderPipelineState
    let blurComposite: MTLRenderPipelineState
    let blurCompositeAdditive: MTLRenderPipelineState
    let glowAccumulate: MTLRenderPipelineState
    let glowComposite: MTLRenderPipelineState
    let glowCompositeBlend: MTLRenderPipelineState
    let shape: MTLRenderPipelineState
    /// Pill and interlude-dot drawing that follows the surface blend mode.
    let shapeBlend: MTLRenderPipelineState

    /// Writes the finished canvas to a compact drawable; `nil` otherwise.
    let compactEncode: MTLRenderPipelineState?

    /// With a `compactFormat`, canvas pipelines draw into a tile-only
    /// `colorFormat` attachment that `compactEncode` converts at the end of
    /// the pass. Offscreen pipelines are the same in both sets.
    static func make(device: MTLDevice, colorFormat: MTLPixelFormat,
                     compactFormat: MTLPixelFormat? = nil) throws -> LyricsMetalPipelines {
        try LyricsMetalPipelines(device: device, colorFormat: colorFormat, compactFormat: compactFormat)
    }

    /// Offscreen-capture pipeline: linear premultiplied target → sRGB 8-bit.
    static func makePresent(device: MTLDevice, colorFormat: MTLPixelFormat) throws -> MTLRenderPipelineState {
        let library = try LyricsMetalShaderLibrary.shared.library(for: device)
        guard let vertex = library.makeFunction(name: "lyrics_rect_vertex"),
              let fragment = library.makeFunction(name: "lyrics_present_fragment") else {
            throw LyricsMetalShaderLibrary.ShaderError.missingFunction("lyrics_present_fragment")
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = colorFormat
        attachment.isBlendingEnabled = false
        descriptor.label = "lyrics_present"
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    private init(device: MTLDevice, colorFormat: MTLPixelFormat, compactFormat: MTLPixelFormat?) throws {
        let library = try LyricsMetalShaderLibrary.shared.library(for: device)

        func function(_ name: String, additive: Bool? = nil, premultiplied: Bool? = nil) throws -> MTLFunction {
            guard let base = library.makeFunction(name: name) else {
                throw LyricsMetalShaderLibrary.ShaderError.missingFunction(name)
            }
            guard additive != nil || premultiplied != nil else { return base }
            let constants = MTLFunctionConstantValues()
            if let additive {
                constants.setConstantValue([additive], type: .bool, withName: "kAdditive")
            }
            if let premultiplied {
                constants.setConstantValue([premultiplied], type: .bool, withName: "kPremultiplied")
            }
            return try library.makeFunction(name: name, constantValues: constants)
        }

        func descriptor(
            vertex: String,
            fragment: String,
            additiveInk: Bool? = nil,
            premultiplied: Bool? = nil,
            blend: LyricsBlendStyle
        ) throws -> MTLRenderPipelineDescriptor {
            let result = MTLRenderPipelineDescriptor()
            result.vertexFunction = try function(vertex)
            result.fragmentFunction = try function(fragment, additive: additiveInk, premultiplied: premultiplied)
            let attachment = result.colorAttachments[0]!
            attachment.pixelFormat = colorFormat
            let offscreen = ["lyrics_downsample", "lyrics_row_blur", "lyrics_glow_accumulate"].contains(fragment)
                || (fragment == "lyrics_glyph_fragment" && blend == .premultiplied)
            if let compactFormat, !offscreen {
                result.colorAttachments[1].pixelFormat = compactFormat
                result.colorAttachments[1].writeMask = []
            }
            attachment.isBlendingEnabled = true
            switch blend {
            case .straight:
                attachment.rgbBlendOperation = .add
                attachment.sourceRGBBlendFactor = .sourceAlpha
                attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
                attachment.alphaBlendOperation = .add
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            case .premultiplied:
                attachment.rgbBlendOperation = .add
                attachment.sourceRGBBlendFactor = .one
                attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
                attachment.alphaBlendOperation = .add
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            case .additive:
                attachment.rgbBlendOperation = .add
                attachment.sourceRGBBlendFactor = .one
                attachment.destinationRGBBlendFactor = .one
                attachment.alphaBlendOperation = .add
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationAlphaBlendFactor = .one
            case .addWeightedDestination:
                attachment.rgbBlendOperation = .add
                attachment.sourceRGBBlendFactor = .one
                attachment.destinationRGBBlendFactor = .blendColor
                attachment.alphaBlendOperation = .add
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationAlphaBlendFactor = .blendAlpha
            case .none:
                attachment.isBlendingEnabled = false
            }
            result.label = "\(vertex)/\(fragment)"
            return result
        }

        glyphStraight = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_glyph_vertex",
                fragment: "lyrics_glyph_fragment",
                additiveInk: false,
                premultiplied: false,
                blend: .straight
            )
        )
        glyphPremultiplied = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_glyph_vertex",
                fragment: "lyrics_glyph_fragment",
                additiveInk: false,
                premultiplied: true,
                blend: .premultiplied
            )
        )
        glyphAdditive = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_glyph_vertex",
                fragment: "lyrics_glyph_fragment",
                additiveInk: true,
                premultiplied: true,
                blend: .additive
            )
        )
        downsample = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_rect_vertex",
                fragment: "lyrics_downsample",
                blend: .none
            )
        )
        rowBlur = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_rect_vertex",
                fragment: "lyrics_row_blur",
                blend: .none
            )
        )
        blurComposite = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_rect_vertex",
                fragment: "lyrics_blur_composite",
                blend: .premultiplied
            )
        )
        blurCompositeAdditive = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_rect_vertex",
                fragment: "lyrics_blur_composite",
                blend: .additive
            )
        )
        glowAccumulate = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_rect_vertex",
                fragment: "lyrics_glow_accumulate",
                blend: .addWeightedDestination
            )
        )
        glowComposite = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_rect_vertex",
                fragment: "lyrics_glow_composite",
                blend: .premultiplied
            )
        )
        shape = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_rect_vertex",
                fragment: "lyrics_sdf_fragment",
                blend: .straight
            )
        )

        if let compactFormat {
            let encode = try descriptor(vertex: "lyrics_rect_vertex", fragment: "lyrics_compact_encode", blend: .none)
            encode.colorAttachments[0].writeMask = []
            encode.colorAttachments[1].pixelFormat = compactFormat
            encode.colorAttachments[1].writeMask = .all
            compactEncode = try device.makeRenderPipelineState(descriptor: encode)
        } else {
            compactEncode = nil
        }

        // Never compile framebuffer-fetch variants on a device that cannot
        // read a render target. Even an unused pipeline can fail initialization.
        guard Self.canReadTarget(device) else {
            glyphBlend = glyphStraight
            glyphBlendAdditive = glyphAdditive
            blurCompositeBlend = blurComposite
            glowCompositeBlend = glowComposite
            shapeBlend = shape
            return
        }
        glyphBlend = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_glyph_vertex",
                fragment: "lyrics_glyph_fragment_blend",
                additiveInk: false,
                blend: .none
            )
        )
        glyphBlendAdditive = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_glyph_vertex",
                fragment: "lyrics_glyph_fragment_blend",
                additiveInk: true,
                blend: .none
            )
        )
        blurCompositeBlend = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_rect_vertex",
                fragment: "lyrics_blur_composite_blend",
                blend: .none
            )
        )
        glowCompositeBlend = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_rect_vertex",
                fragment: "lyrics_glow_composite_blend",
                blend: .none
            )
        )
        shapeBlend = try device.makeRenderPipelineState(
            descriptor: try descriptor(
                vertex: "lyrics_rect_vertex",
                fragment: "lyrics_sdf_fragment_blend",
                blend: .none
            )
        )
    }
}
