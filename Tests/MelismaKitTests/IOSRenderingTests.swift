#if os(macOS)
import AppKit
#else
import UIKit
#endif
import QuartzCore
import CoreGraphics
import CoreText
import Metal
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import MelismaKit

/// The Metal renderer resolves blur, glow and the karaoke sweep per fragment,
/// so there is no layer tree or bake queue to inspect any more. These tests
/// drive the surface frame by frame and, when `MELISMA_PREVIEW_DIR` is set
/// (`TEST_RUNNER_MELISMA_PREVIEW_DIR` through xcodebuild), write what the
/// renderer exports to PNG files for review.
@MainActor
final class IOSRenderingTests: XCTestCase {
    private func makeView(_ resource: String, time: Double, playing: Bool) throws -> LyricsView {
        let data = try Data(contentsOf: repositoryFile("Fixtures/Showcase/\(resource)"))
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 393, height: 760))
        view.automaticDisplayUpdates = false
        var configuration = view.configuration
        configuration.appearance.backdropColor = LyricsColor(0.07, 0.08, 0.12)
        view.configuration = configuration
        try view.load(ttml: data, time: time, playing: playing, hostTime: 0)
        return view
    }

    /// Render at 60 Hz from host time 0 for `seconds` of host time or until
    /// `done` holds.
    @discardableResult
    private func play(_ view: LyricsView, seconds: Double, until done: () -> Bool = { false }) -> Double {
        for frame in 0...Int(seconds * 60) {
            let host = Double(frame) / 60
            view.render(at: host)
            if done() { return host }
        }
        return seconds
    }

    private func writePreview(_ view: LyricsView, name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["MELISMA_PREVIEW_DIR"] else { return }
        let image = try XCTUnwrap(view.snapshotImage(scale: 3))
        let url = URL(fileURLWithPath: directory).appendingPathComponent("\(name).png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    private func pixels(of image: CGImage) throws -> [UInt8] {
        let width = image.width, height = image.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &buffer, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    func testAtlasRolloverInvalidatesCachedNodeAndKeepsSubmittedStorage() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Metal required") }
        let atlas = try XCTUnwrap(GlyphAtlas(device: device, cache: GlyphCache(), pageSize: 256, maxPages: 1))
        let font = CTFontCreateWithName("Helvetica" as CFString, 100, nil)
        func node(_ text: String) throws -> GlyphNode {
            let placement = GlyphPlacement(text: text, origin: .zero, width: 120, font: font, characterIndex: nil)
            return try XCTUnwrap(GlyphNode(placement, previous: nil, now: 0))
        }
        let a = try node("A"), b = try node("B")
        atlas.prefetch([a.placement], scale: 1)
        atlas.flush()
        let old = try XCTUnwrap(LyricsSceneComposer.resolveSlot(a, atlas: atlas, scale: 1))
        let first = try XCTUnwrap(atlas.takeUploads(for: old.generation))
        atlas.prefetch([b.placement], scale: 1)
        atlas.flush()
        let new = try XCTUnwrap(LyricsSceneComposer.resolveSlot(b, atlas: atlas, scale: 1))
        XCTAssertEqual(old.uv, new.uv)
        XCTAssertNotEqual(old.generation, new.generation)
        XCTAssertNil(atlas.takeUploads(for: old.generation))
        let second = try XCTUnwrap(atlas.takeUploads(for: new.generation))
        XCTAssertEqual(second.uploads.count, 1)
        XCTAssertFalse(first.buffers[0] === second.buffers[0])
        XCTAssertFalse(first.textures[0] === second.textures[0])
        XCTAssertNil(LyricsSceneComposer.resolveSlot(a, atlas: atlas, scale: 1))
        atlas.flush()
        XCTAssertNotNil(LyricsSceneComposer.resolveSlot(a, atlas: atlas, scale: 1))
        atlas.reset()
        XCTAssertEqual(atlas.residentBytes, 0)
    }

    func testConcurrentResetDoesNotResurrectOldUploads() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Metal required") }
        let atlas = try XCTUnwrap(GlyphAtlas(device: device, cache: GlyphCache()))
        let font = CTFontCreateWithName("Helvetica" as CFString, 32, nil)
        let placements = (0..<120).map {
            GlyphPlacement(text: String($0), origin: .zero, width: 100, font: font, characterIndex: nil)
        }
        for _ in 0..<10 {
            atlas.prefetch(placements, scale: 2)
            atlas.reset()
        }
        atlas.prefetch([placements[0]], scale: 1)
        atlas.flush()
        XCTAssertFalse(atlas.hasPendingRasterization)
        let batch = try XCTUnwrap(atlas.takeUploads(for: atlas.generation))
        XCTAssertEqual(batch.uploads.count, 1)
        atlas.restoreUploads(batch)
        XCTAssertEqual(atlas.takeUploads(for: atlas.generation)?.uploads.count, 1)
    }

    func testLocalBlurReuseInvalidationAndRelease() throws {
        let (renderer, glyph) = try metalFixture()
        var snapshot = emptySnapshot(size: CGSize(width: 760, height: 720))
        _ = try capture(snapshot, renderer: renderer)
        XCTAssertEqual(renderer.rowPool.bytes, 0)
        snapshot.blurGlyphs = [glyph]
        snapshot.blurRows = [BlurRow(rect: CGRect(x: 60, y: 50, width: 260, height: 160),
                                     blurRadius: 4, opacity: 1, additive: false, glyphRange: 0..<1)]
        let first = try capture(snapshot, renderer: renderer)
        XCTAssertGreaterThan(renderer.rowPool.bytes, 0)
        XCTAssertLessThan(renderer.rowPool.bytes, 760 * 720 * 8)
        XCTAssertEqual(try capture(snapshot, renderer: renderer), first)
        XCTAssertEqual(renderer.rowPool.hits, 1)
        snapshot.blurGlyphs[0].dest.x += 12
        let moved = try capture(snapshot, renderer: renderer)
        XCTAssertEqual(renderer.rowPool.hits, 0)
        XCTAssertFalse(moved == first)
        snapshot.cacheBlur = false
        XCTAssertEqual(try capture(snapshot, renderer: renderer), moved)
        XCTAssertEqual(renderer.rowPool.hits, 0)
        snapshot.cacheBlur = true
        snapshot.contentOpacity = 0.5
        XCTAssertFalse(try capture(snapshot, renderer: renderer) == moved)
        renderer.releaseResources()
        XCTAssertEqual(renderer.rowPool.bytes, 0)
    }

    func testAutomaticAdditiveStagePaletteRespectsExplicitInk() throws {
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        #if os(macOS)
        view.appearance = NSAppearance(named: .aqua)
        #else
        view.overrideUserInterfaceStyle = .light
        #endif
        XCTAssertEqual(view.resolvedPalette, .light)
        view.attachCompositeTarget(layer: CAMetalLayer()) { _, _, _ in }
        XCTAssertEqual(view.resolvedPalette, .dark)
        view.configuration.appearance.palette = .light
        XCTAssertEqual(view.resolvedPalette, .light)
        view.configuration.appearance.palette = nil
        view.configuration.appearance.compositing.surfaceBlendMode = .normal
        XCTAssertEqual(view.resolvedPalette, .light)
        view.detachCompositeTarget()
        XCTAssertEqual(view.resolvedPalette, .light)
    }

    func testWideBlurUsesCurrentRowAfterDrawableSizeChanges() throws {
        let (renderer, glyph) = try metalFixture()
        for size in [CGSize(width: 293, height: 237), CGSize(width: 305, height: 249)] {
            var snapshot = emptySnapshot(size: size)
            let background = try capture(snapshot, renderer: renderer)
            snapshot.blurGlyphs = [glyph]
            snapshot.blurRows = [
                BlurRow(rect: CGRect(origin: .zero, size: size), blurRadius: 55, opacity: 1,
                        additive: false, glyphRange: 0..<1)
            ]
            let blurred = try capture(snapshot, renderer: renderer)
            XCTAssertGreaterThan(brightnessGain(blurred, over: background, width: Int(size.width), columns: 96..<125), 3)
            XCTAssertEqual(try capture(snapshot, renderer: renderer), blurred)
        }
    }

    func testGlowRadiusMovesLightOutwardAndPreservesInk() throws {
        let (renderer, glyph) = try metalFixture()
        let size = CGSize(width: 293, height: 237)
        var snapshot = emptySnapshot(size: size)
        snapshot.glyphs = [glyph]
        let ink = try capture(snapshot, renderer: renderer)
        snapshot.glowGlyphs = [glyph]
        snapshot.glowExposure = 2.4
        snapshot.glowReach = 16
        let tight = try capture(snapshot, renderer: renderer)
        snapshot.glowReach = 78
        let broad = try capture(snapshot, renderer: renderer)
        let width = Int(size.width)
        let tightOuter = brightnessGain(tight, over: ink, width: width, columns: 68..<98)
        let broadOuter = brightnessGain(broad, over: ink, width: width, columns: 68..<98)
        XCTAssertGreaterThan(broadOuter, tightOuter + 3)
        let strokes = stride(from: 0, to: ink.count, by: 4).filter { ink[$0] == 255 }
        XCTAssertFalse(strokes.isEmpty)
        XCTAssertTrue(strokes.allSatisfy { broad[$0] == ink[$0] })
    }

    func testGlowSourceRadiusChangesFalloffWithFixedReach() throws {
        let (renderer, glyph) = try metalFixture()
        let size = CGSize(width: 293, height: 237)
        var snapshot = emptySnapshot(size: size)
        snapshot.glyphs = [glyph]
        snapshot.glowGlyphs = [glyph]
        snapshot.glowReach = 60
        snapshot.glowExposure = 3
        snapshot.glowSourceRadius = 1.5
        let tight = try capture(snapshot, renderer: renderer)
        snapshot.glowSourceRadius = 18
        let expanded = try capture(snapshot, renderer: renderer)
        snapshot.glowExposure = 0
        let ink = try capture(snapshot, renderer: renderer)

        let width = Int(size.width)
        let near = 115..<142
        let far = 85..<110
        XCTAssertGreaterThan(brightnessGain(tight, over: ink, width: width, columns: near), 8)
        XCTAssertGreaterThan(brightnessGain(expanded, over: ink, width: width, columns: far),
                             brightnessGain(tight, over: ink, width: width, columns: far))
    }

    func testStageGlowMaintainsContrastWithoutClippingOverBrightBackdrops() throws {
        let (renderer, glyph) = try metalFixture()
        guard renderer.device.supportsFamily(.apple7) else { throw XCTSkip("Framebuffer fetch required") }
        let size = CGSize(width: 293, height: 237)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: LyricsMetalRenderer.colorPixelFormat, width: Int(size.width), height: Int(size.height), mipmapped: false
        )
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let target = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))

        func render(over background: Double) throws -> (center: Double, outerGain: Double) {
            var snapshot = emptySnapshot(size: size)
            snapshot.backdrop = nil
            snapshot.surfaceBlend = .plusLighter
            snapshot.glowGlyphs = [glyph]
            let queueBuffer = try XCTUnwrap(renderer.commandQueueHandle.makeCommandBuffer())
            let clearPass = MTLRenderPassDescriptor()
            let attachment = clearPass.colorAttachments[0]!
            attachment.texture = target
            attachment.loadAction = .clear
            attachment.storeAction = .store
            attachment.clearColor = MTLClearColor(red: background, green: background, blue: background, alpha: 1)
            try XCTUnwrap(queueBuffer.makeRenderCommandEncoder(descriptor: clearPass)).endEncoding()
            renderer.encode(snapshot, target: target, commandBuffer: queueBuffer, loadExisting: true)
            queueBuffer.commit()
            queueBuffer.waitUntilCompleted()
            XCTAssertEqual(queueBuffer.status, .completed)

            func red(at x: Int) -> Double {
                var bits = SIMD4<UInt16>(repeating: 0)
                target.getBytes(&bits, bytesPerRow: 8, from: MTLRegionMake2D(x, 118, 1, 1), mipmapLevel: 0)
                return Double(Float16(bitPattern: bits.x))
            }
            let perceptualBaseline = sqrt(background + 0.055)
            return (red(at: 146), sqrt(red(at: 130) + 0.055) - perceptualBaseline)
        }

        let dark = try render(over: 0.03)
        let bright = try render(over: 0.55)
        XCTAssertGreaterThan(dark.outerGain, 0.01)
        XCTAssertEqual(bright.outerGain, dark.outerGain, accuracy: dark.outerGain * 0.30)
        XCTAssertLessThan(bright.center, 0.91)
    }

    func testGlowPointResponseUsesInverseSquareAwayFromTheSource() {
        let profile = GlowProfile(sourceRadius: 3, reach: 120, pixelsPerPoint: 1)
        let ratio = profile.response(at: 15) / profile.response(at: 30)
        XCTAssertEqual(ratio, 4, accuracy: 0.2)
        XCTAssertEqual(profile.weights.reduce(0, +), 1, accuracy: 0.0001)
        XCTAssertGreaterThan(profile.weights.filter { $0 > 0.001 }.count, 4)
    }

    func testRenderedGlowApproximatesAnIsotropicInverseSquareTail() throws {
        let (renderer, fixture) = try metalFixture()
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: LyricsMetalRenderer.colorPixelFormat, width: 384, height: 256, mipmapped: false
        )
        descriptor.usage = [.renderTarget]
        descriptor.storageMode = .shared
        let target = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
        var emitter = fixture
        emitter.dest = SIMD4<Float>(94, 62, 4, 4)
        var snapshot = emptySnapshot(size: CGSize(width: 192, height: 128))
        snapshot.drawableScale = 2
        snapshot.backdrop = SIMD4<Float>(0, 0, 0, 1)
        snapshot.glowGlyphs = [emitter]
        snapshot.glowSourceRadius = 3
        snapshot.glowReach = 120
        snapshot.glowExposure = 4
        let commands = try XCTUnwrap(renderer.commandQueueHandle.makeCommandBuffer())
        renderer.encode(snapshot, target: target, commandBuffer: commands)
        commands.commit()
        commands.waitUntilCompleted()
        XCTAssertEqual(commands.status, .completed)

        func red(_ x: Int, _ y: Int) -> Double {
            var bits = SIMD4<UInt16>(repeating: 0)
            target.getBytes(&bits, bytesPerRow: 8, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
            return Double(Float16(bitPattern: bits.x))
        }

        let near = (red(192 + 36, 128) + red(192 - 36, 128)) / 2
        let far = (red(192 + 72, 128) + red(192 - 72, 128)) / 2
        let diagonal = (red(192 + 51, 128 + 51) + red(192 - 51, 128 - 51)) / 2
        XCTAssertGreaterThan(far, 0.0001)
        XCTAssertEqual(near / far, 4, accuracy: 1.2)
        XCTAssertEqual(diagonal / far, 1, accuracy: 0.20)
    }

    private func metalFixture() throws -> (LyricsMetalRenderer, GlyphInstance) {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Metal device required") }
        let cache = GlyphCache()
        let atlas = try XCTUnwrap(GlyphAtlas(device: device, cache: cache))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 46, nil)
        let placement = GlyphPlacement(text: "I", origin: .zero, width: 24, font: font, characterIndex: nil)
        atlas.prefetch([placement], scale: 2)
        atlas.flush()
        let slot = try XCTUnwrap(atlas.reserve(placement, scale: 2))
        let glyph = GlyphInstance(
            dest: CGRect(x: 130, y: 91, width: 32, height: 54), uv: slot.uv,
            base: SIMD4<Float>(1, 1, 1, 1), active: SIMD4<Float>(1, 1, 1, 1),
            sweep: SIMD4<Float>(0, 1, 0, 1), mode: .active, page: slot.page
        )
        return (try LyricsMetalRenderer(device: device, atlas: atlas), glyph)
    }

    private func emptySnapshot(size: CGSize) -> LyricsRenderSnapshot {
        LyricsRenderSnapshot(
            size: size, drawableScale: 1, contentOffset: .zero, contentOpacity: 1,
            backdrop: SIMD4<Float>(0.025, 0.025, 0.025, 1),
            glyphs: [], additiveGlyphs: [], glowGlyphs: [], blurGlyphs: [], footerGlyphs: [],
            blurRows: [], pills: [], overlays: [], glowColor: .zero
        )
    }

    private func capture(_ snapshot: LyricsRenderSnapshot, renderer: LyricsMetalRenderer) throws -> [UInt8] {
        try pixels(of: XCTUnwrap(renderer.renderToCGImage(snapshot: snapshot, scale: 1)))
    }

    private func brightnessGain(_ image: [UInt8], over baseline: [UInt8], width: Int, columns: Range<Int>) -> Int {
        var gain = 0
        for y in 95..<140 {
            for x in columns {
                let offset = (y * width + x) * 4
                gain = max(gain, Int(image[offset]) - Int(baseline[offset]))
            }
        }
        return gain
    }

    func testBlurredRowsAreTrackedDuringPlayback() throws {
        let view = try makeView("complex.ttml", time: 12, playing: true)
        let firstBlur = play(view, seconds: 3) { !view.blurredGroupIndices.isEmpty }
        // Visible rows settle about a second into the entry animation.
        XCTAssertLessThan(firstBlur, 2, "Blurred rows should be reported soon after load")
        play(view, seconds: 0.5)
        let frame = try XCTUnwrap(view.lastFrame)
        let blurred = frame.groups.filter { $0.blur > 0.01 && !$0.active }.map(\.index)
        XCTAssertFalse(blurred.isEmpty, "Expected inactive rows to carry blur")
        XCTAssertFalse(view.blurredGroupIndices.isEmpty, "Blurred rows must be reported while playing")
        XCTAssertTrue(Set(blurred).isSubset(of: Set(view.blurredGroupIndices)))
        try writePreview(view, name: "complex-playing")
    }

    func testEmphasisGlowIsReportedByTheScene() throws {
        let view = try makeView("glow-showcase.ttml", time: 0, playing: true)
        play(view, seconds: 2.2)
        XCTAssertGreaterThan(view.shadowGlowGlyphCount, 0, "A long emphasized word should carry a glow")
        try writePreview(view, name: "glow-emphasis")
        if ProcessInfo.processInfo.environment["MELISMA_PREVIEW_DIR"] != nil {
            view.configuration.effects.glowReach = 22
            view.render(at: 2.2)
            try writePreview(view, name: "glow-compact")
            view.configuration.effects.glowReach = 104
            view.render(at: 2.2)
            try writePreview(view, name: "glow-extended")
        }
    }

    func testPausedSurfaceSettlesIntoBlurredRows() throws {
        let view = try makeView("complex.ttml", time: 20, playing: false)
        play(view, seconds: 3) { view.blurredGroupIndices.count >= 3 }
        XCTAssertFalse(view.blurredGroupIndices.isEmpty)
        try writePreview(view, name: "complex-paused")
    }

    /// Exporting the same frame twice must produce the same pixels: the
    /// snapshot path reads the resolved scene instead of a cached layer bitmap.
    func testSnapshotIsDeterministic() throws {
        let view = try makeView("complex.ttml", time: 20, playing: false)
        play(view, seconds: 2)
        let scale = 2.0
        let first = try XCTUnwrap(view.snapshotImage(scale: scale))
        let second = try XCTUnwrap(view.snapshotImage(scale: scale))
        XCTAssertEqual(first.width, second.width)
        XCTAssertEqual(first.height, second.height)
        let firstPixels = try pixels(of: first), secondPixels = try pixels(of: second)
        XCTAssertEqual(firstPixels.count, secondPixels.count)
        XCTAssertTrue(firstPixels == secondPixels, "Two exports of one frame must agree pixel for pixel")
        try writePreview(view, name: "complex-snapshot")
    }
}
