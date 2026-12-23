import CoreGraphics
import Metal
import QuartzCore
import XCTest
@testable import MelismaKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// `visibleCanvasRect` may only change how much is drawn, never what is drawn.
@MainActor
final class VisibleCanvasTests: XCTestCase {
    private let size = CGSize(width: 420, height: 700)
    /// Top strip of a host mask, off-grid insets, a lower band and a sliver.
    private let crops = [
        CGRect(x: 0, y: 0, width: 420, height: 490),
        CGRect(x: 13.3, y: 101.7, width: 301.9, height: 333.3),
        CGRect(x: 0, y: 380, width: 420, height: 320),
        CGRect(x: 60.5, y: 250.5, width: 151, height: 9),
    ]

    override func setUpWithError() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal required") }
    }

    private func makeView(_ fixture: String, time: Double, playing: Bool = true) throws -> LyricsView {
        let view = makeMotionTestView(frame: CGRect(origin: .zero, size: size))
        view.configuration.appearance.palette = .dark
        view.configuration.behavior.timing.isLeadInEnabled = false
        try view.load(ttml: Data(contentsOf: repositoryFile("Fixtures/\(fixture)")), time: time, playing: playing, hostTime: 0)
        return view
    }

    // MARK: Raw pixels

    /// Separate renderers, so neither can reuse the other's blurred rows.
    private final class Comparison {
        let full: LyricsMetalRenderer
        let cropped: LyricsMetalRenderer
        var compared = 0
        var inked = 0

        @MainActor init(_ view: LyricsView) throws {
            let surface = try XCTUnwrap(view.surface)
            full = try LyricsMetalRenderer(device: surface.device, atlas: surface.atlas)
            cropped = try LyricsMetalRenderer(device: surface.device, atlas: surface.atlas)
        }
    }

    private func pixels(_ snapshot: LyricsRenderSnapshot, _ renderer: LyricsMetalRenderer,
                        over backdrop: MTLClearColor?) throws -> [UInt64] {
        let width = Int(snapshot.drawableSize.width), height = Int(snapshot.drawableSize.height)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: LyricsMetalRenderer.colorPixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let target = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
        let buffer = try XCTUnwrap(renderer.commandQueueHandle.makeCommandBuffer())
        if let backdrop {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = backdrop
            pass.colorAttachments[0].storeAction = .store
            try XCTUnwrap(buffer.makeRenderCommandEncoder(descriptor: pass)).endEncoding()
        }
        XCTAssertTrue(renderer.encode(snapshot, target: target, commandBuffer: buffer, loadExisting: backdrop != nil))
        buffer.commit()
        buffer.waitUntilCompleted()
        XCTAssertEqual(buffer.status, .completed)
        var result = [UInt64](repeating: 0, count: width * height)
        target.getBytes(&result, bytesPerRow: width * 8, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return result
    }

    /// Largest channel difference as shown over black, in 8-bit sRGB steps.
    private func displayDifference(_ a: UInt64, _ b: UInt64) -> Double {
        func channel(_ value: UInt64, _ index: Int) -> Double {
            Double(Float16(bitPattern: UInt16(truncatingIfNeeded: value >> (16 * UInt64(index)))))
        }
        func shown(_ value: UInt64, _ index: Int) -> Double {
            let alpha = channel(value, 3)
            let linear = min(1, max(0, channel(value, index) / max(alpha, 1e-5)))
            return 255 * alpha * (linear <= 0.0031308 ? linear * 12.92 : 1.055 * pow(linear, 1 / 2.4) - 0.055)
        }
        return (0..<3).map { abs(shown(a, $0) - shown(b, $0)) }.max() ?? 0
    }

    private func compare(_ view: LyricsView, at time: Double, crops: [CGRect]? = nil, scale: CGFloat = 2,
                         over backdrop: MTLClearColor? = nil, with renderers: Comparison,
                         file: StaticString = #filePath, line: UInt = #line) throws {
        view.render(at: time)
        // Freeze the frame only after every mask in it has been rasterized.
        view.surface?.atlas.flush()
        view.render(at: time)
        var snapshot = try XCTUnwrap(view.lastRenderSnapshot)
        snapshot.drawableScale = scale
        let reference = try pixels(snapshot, renderers.full, over: backdrop)
        let width = Int(snapshot.pixelSize.width)
        for crop in crops ?? self.crops {
            let region = VisibleCanvas.pixelRect(covering: crop, size: snapshot.size, pixels: snapshot.pixelSize)
            snapshot.visiblePixels = region
            let actual = try pixels(snapshot, renderers.cropped, over: backdrop)
            var different = 0, worst = 0.0
            for y in 0..<region.height {
                let start = (region.minY + y) * width + region.minX
                let expected = reference[start..<(start + region.width)]
                let row = actual[(y * region.width)..<((y + 1) * region.width)]
                guard !expected.elementsEqual(row) else { continue }
                for (a, b) in zip(expected, row) where a != b {
                    different += 1
                    worst = max(worst, displayDifference(a, b))
                }
            }
            if region.minX == 0 && region.minY == 0 {
                XCTAssertEqual(different, 0, "\(different) pixels differ in \(region) at \(time)", file: file, line: line)
            } else if different > 0 {
                // Rasterization snaps vertices to 1/256 px. A shifted viewport
                // can round a vertex that sits on such a tie the other way. At a
                // one-pixel edge that is one 8-bit step per axis at most.
                print("VisibleCanvas: \(different) of \(actual.count) px in \(region) at \(time), worst \(worst) of 255")
                XCTAssertLessThan(worst, 2, "\(region) at \(time)", file: file, line: line)
                XCTAssertLessThan(different, actual.count / 200, "\(region) at \(time)", file: file, line: line)
            }
            renderers.compared += 1
            if let first = actual.first, actual.contains(where: { $0 != first }) { renderers.inked += 1 }
        }
    }

    func testPlaybackEntryAndRowChangesMatchTheFullCanvas() throws {
        for fixture in ["Showcase/glow-showcase.ttml", "Showcase/duet-ruby.ttml"] {
            let view = try makeView(fixture, time: 0)
            let renderers = try Comparison(view)
            var glows = 0, blurs = 0
            for frame in stride(from: 0, through: 720, by: 1) {
                let time = Double(frame) / 60
                guard frame % 45 == 0 || [2, 5, 9, 14].contains(frame) else { view.render(at: time); continue }
                try compare(view, at: time, with: renderers)
                glows += view.shadowGlowGlyphCount
                blurs += view.blurredGroupIndices.count
            }
            XCTAssertGreaterThan(renderers.inked, renderers.compared / 2)
            XCTAssertGreaterThan(blurs, 0)
            if fixture.contains("glow") { XCTAssertGreaterThan(glows, 0) }
        }
    }

    func testScrollingMatchesTheFullCanvas() throws {
        let view = try makeView("Showcase/complex.ttml", time: 12, playing: false)
        let renderers = try Comparison(view)
        for frame in 0..<60 { view.render(at: Double(frame) / 60) }
        for step in 0..<12 {
            let time = 1 + Double(step) / 60
            view.scroll(by: step < 8 ? 37.3 : -61.1, hostTime: time)
            try compare(view, at: time, with: renderers)
        }
        XCTAssertGreaterThan(renderers.inked, 0)
    }

    func testInterludeDotsMatchTheFullCanvas() throws {
        let view = try makeView("interlude.ttml", time: 0)
        let renderers = try Comparison(view)
        var dots = 0
        for frame in 0..<1500 {
            let time = Double(frame) / 60
            view.render(at: time)
            guard view.areInterludeDotLayersVisible, frame % 23 == 0 else { continue }
            dots += 1
            try compare(view, at: time, with: renderers)
        }
        XCTAssertGreaterThan(dots, 3)
    }

    func testOutroExitMatchesTheFullCanvas() throws {
        let view = makeMotionTestView(frame: CGRect(origin: .zero, size: size))
        view.configuration.appearance.palette = .dark
        let source = "<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='2s'>First line</p><p begin='2s' end='4s'>Last line</p></div></body></tt>"
        try view.load(ttml: Data(source.utf8), mediaDuration: 40, time: 3, playing: true, hostTime: 0)
        let renderers = try Comparison(view)
        var moving = 0
        for frame in 0..<420 {
            let time = Double(frame) / 60
            view.render(at: time)
            let offset = view.lastRenderSnapshot?.contentOffset.y ?? 0
            guard offset != 0, frame % 11 == 0 else { continue }
            moving += 1
            try compare(view, at: time, with: renderers)
        }
        XCTAssertGreaterThan(moving, 3)
    }

    func testResizingAndFractionalGridsMatchTheFullCanvas() throws {
        let view = try makeView("Showcase/complex.ttml", time: 12)
        let renderers = try Comparison(view)
        for (step, height) in [700, 641.5, 733.25, 903.3].enumerated() {
            view.setFrameSize(CGSize(width: 420 - 17.7 * Double(step), height: height))
            for scale in [1.0, 2, 3] {
                try compare(view, at: Double(step) / 10, scale: scale, with: renderers)
            }
        }
        XCTAssertGreaterThan(renderers.inked, 0)
    }

    func testAnAnimatedRectMatchesTheFullCanvas() throws {
        let view = try makeView("Showcase/glow-showcase.ttml", time: 2)
        let renderers = try Comparison(view)
        for step in 0...20 {
            let rect = CGRect(x: 0, y: 0, width: 420, height: 490 + 10.3 * Double(step))
            try compare(view, at: Double(step) / 60, crops: [rect], with: renderers)
        }
        XCTAssertGreaterThan(renderers.inked, 0)
    }

    func testBackdropsAndBlendModesMatchTheFullCanvas() throws {
        let view = try makeView("Showcase/glow-showcase.ttml", time: 2)
        let renderers = try Comparison(view)
        let device = try XCTUnwrap(view.compositeDevice)
        for mode in [LyricsBlendMode.normal, .plusLighter, .overlay] {
            view.configuration.appearance.compositing.surfaceBlendMode = mode
            view.configuration.appearance.backdropColor = nil
            try compare(view, at: 0.2, with: renderers)
            view.configuration.appearance.backdropColor = LyricsColor(0.2, 0.05, 0.3)
            try compare(view, at: 0.4, with: renderers)
            view.configuration.appearance.backdropColor = nil
            if device.supportsFamily(.apple7) {
                try compare(view, at: 0.6, over: MTLClearColor(red: 0.1, green: 0.02, blue: 0.2, alpha: 1), with: renderers)
            }
        }
        XCTAssertGreaterThan(renderers.inked, 0)
    }

    // MARK: Region policy

    private func resolve(_ canvas: inout VisibleCanvas, _ rect: CGRect, now: Double) -> PixelRect {
        canvas.resolve(rect: rect, size: CGSize(width: 893, height: 1463.5), pixels: CGSize(width: 1786, height: 2927),
                       scale: 2, now: now)
    }

    func testAnimatedRectsReallocateInStepsAndSettle() {
        for (from, to) in [(1043.5, 1463.5), (1463.5, 1043.5)] {
            var canvas = VisibleCanvas()
            func rect(_ height: Double) -> CGRect { CGRect(x: 0, y: 0, width: 893, height: height) }
            var last = resolve(&canvas, rect(from), now: 10)
            XCTAssertEqual(last, PixelRect(minX: 0, minY: 0, maxX: 1786, maxY: Int(from * 2)))
            var changes = 0
            for frame in 1...90 {
                let progress = min(1, Double(frame) / 24)
                let wanted = rect(from + (to - from) * progress)
                let next = resolve(&canvas, wanted, now: 20 + Double(frame) / 60)
                XCTAssertTrue(next.contains(VisibleCanvas.pixelRect(
                    covering: wanted, size: CGSize(width: 893, height: 1463.5), pixels: CGSize(width: 1786, height: 2927))))
                if next != last { changes += 1 }
                last = next
            }
            XCTAssertEqual(last.maxY, Int(to * 2))
            XCTAssertFalse(canvas.isSettling)
            XCTAssertLessThanOrEqual(changes, to > from ? 6 : 1)
        }
    }

    func testRegionIsClippedTileAlignedAndNeverEmpty() {
        let size = CGSize(width: 100, height: 101), pixels = CGSize(width: 200, height: 202)
        func region(_ rect: CGRect) -> PixelRect { VisibleCanvas.pixelRect(covering: rect, size: size, pixels: pixels) }
        let full = PixelRect(minX: 0, minY: 0, maxX: 200, maxY: 202)
        XCTAssertEqual(region(.infinite), full)
        XCTAssertEqual(region(CGRect(x: -50, y: -50, width: 500, height: 500)), full)
        XCTAssertEqual(region(CGRect(x: 20, y: 31.5, width: 10, height: 10.2)), PixelRect(minX: 32, minY: 32, maxX: 60, maxY: 84))
        for rect in [CGRect.null, .zero, CGRect(x: 900, y: 900, width: 5, height: 5), CGRect(x: 30, y: 30, width: 0, height: 0)] {
            let result = region(rect)
            XCTAssertTrue(full.contains(result) && result.width > 0 && result.height > 0, "\(rect) -> \(result)")
            XCTAssertLessThanOrEqual(max(result.width, result.height), VisibleCanvas.originAlignment)
        }
    }

    // MARK: Layers

    #if os(macOS)
    private func host(_ view: LyricsView) -> NSWindow {
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = NSView(frame: view.frame)
        window.contentView = root
        root.addSubview(view)
        return window
    }
    #else
    private func host(_ view: LyricsView) -> UIWindow {
        let window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        return window
    }
    #endif

    private func ownLayer(_ view: LyricsView) throws -> CAMetalLayer { try XCTUnwrap(view.layer as? CAMetalLayer) }

    func testOnlyTheDrawableShrinksAndNilRestoresIt() throws {
        let view = try makeView("Showcase/complex.ttml", time: 12, playing: false)
        let window = host(view)
        let own = try ownLayer(view)
        view.render(at: 1)
        let scale = own.contentsScale
        XCTAssertNil(view.surface?.croppedLayer)
        XCTAssertEqual(own.drawableSize, CGSize(width: 420 * scale, height: 700 * scale))
        view.finishLayout(at: 1.1)
        let before = view.render(at: 1.1)

        view.visibleCanvasRect = CGRect(x: 0, y: 40, width: 420, height: 450)
        let after = view.render(at: 1.1)
        // The origin moves up to the tile that contains it.
        let top = CGFloat(Int(40 * scale) / 32 * 32) / scale
        let cropped = try XCTUnwrap(view.surface?.croppedLayer)
        XCTAssertEqual(cropped.drawableSize, CGSize(width: 420 * scale, height: (490 - top) * scale))
        XCTAssertEqual(cropped.frame, CGRect(x: 0, y: top, width: 420, height: 490 - top))
        XCTAssertTrue(cropped.superlayer === own)
        XCTAssertEqual(own.drawableSize, CGSize(width: 1, height: 1))
        let expectedFormat = view.surface?.usesCompactDrawables == true
            ? LyricsMetalRenderer.compactPixelFormat : melismaLyricsPixelFormat
        XCTAssertEqual(own.pixelFormat, expectedFormat)
        XCTAssertEqual(before.groups, after.groups)
        // Outside the rect the view still scrolls and takes clicks.
        XCTAssertEqual(view.bounds.size, size)
        #if os(macOS)
        XCTAssertTrue(view.hitTest(NSPoint(x: 200, y: 660)) === view)
        #else
        XCTAssertTrue(view.point(inside: CGPoint(x: 200, y: 660), with: nil))
        #endif
        XCTAssertEqual(view.snapshotImage(scale: 1)?.height, 700)

        view.visibleCanvasRect = nil
        view.render(at: 1.2)
        XCTAssertNil(view.surface?.croppedLayer)
        XCTAssertNil(cropped.superlayer)
        XCTAssertEqual(own.drawableSize, CGSize(width: 420 * scale, height: 700 * scale))
        view.releaseRenderingResources()
        _ = window
    }

    func testExternalSurfacesIgnoreTheRect() throws {
        let view = try makeView("Showcase/complex.ttml", time: 12, playing: false)
        let window = host(view)
        view.visibleCanvasRect = CGRect(x: 0, y: 0, width: 420, height: 300)
        view.render(at: 1)
        XCTAssertNotNil(view.surface?.croppedLayer)
        let shared = CAMetalLayer()
        shared.device = view.compositeDevice
        shared.pixelFormat = melismaLyricsPixelFormat
        view.attachCheckedCompositeTarget(layer: shared, needsFrame: { false }) { _, _, _ in false }
        XCTAssertNil(view.surface?.croppedLayer)
        view.render(at: 1.1)
        XCTAssertEqual(shared.drawableSize.height, 700 * shared.contentsScale)
        view.detachCompositeTarget()
        view.render(at: 1.2)
        XCTAssertEqual(view.surface?.croppedLayer?.drawableSize.height, 300 * shared.contentsScale)
        view.releaseRenderingResources()
        _ = window
    }

    // MARK: Compact drawable

    private func compactPixels(_ snapshot: LyricsRenderSnapshot, _ renderer: LyricsMetalRenderer) throws -> [SIMD4<UInt8>] {
        let width = Int(snapshot.drawableSize.width), height = Int(snapshot.drawableSize.height)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: LyricsMetalRenderer.compactPixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let target = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
        let buffer = try XCTUnwrap(renderer.commandQueueHandle.makeCommandBuffer())
        XCTAssertTrue(renderer.encode(snapshot, target: target, commandBuffer: buffer))
        buffer.commit()
        buffer.waitUntilCompleted()
        XCTAssertEqual(buffer.status, .completed)
        var result = [SIMD4<UInt8>](repeating: .zero, count: width * height)
        target.getBytes(&result, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return result
    }

    func testCompactDrawableStaysWithinOneStepOfTheFullFormat() throws {
        for additive in [false, true] {
            let view = try makeView("Showcase/glow-showcase.ttml", time: 0)
            view.configuration.effects.glowRadiusScale = 3
            view.configuration.effects.glowExposure = 1.2
            var palette = LyricsPalette.dark
            palette.mainActive = LyricsColor(1, 0.1, 0.05, displayP3: true)
            palette.emphasisGlow = LyricsColor(0.55, 0.3, 1, displayP3: true)
            view.configuration.appearance.palette = palette
            view.configuration.appearance.compositing.surfaceBlendMode = additive ? .plusLighter : .normal
            let renderers = try Comparison(view)
            guard renderers.cropped.prepareCompactDrawables() else { throw XCTSkip("Framebuffer fetch required") }
            var frozen: LyricsRenderSnapshot?
            for frame in 0..<360 {
                view.render(at: Double(frame) / 30)
                guard view.shadowGlowGlyphCount > (frozen?.glowGlyphs.count ?? 0) else { continue }
                view.surface?.atlas.flush()
                view.render(at: Double(frame) / 30)
                frozen = view.lastRenderSnapshot
            }
            var snapshot = try XCTUnwrap(frozen)
            snapshot.drawableScale = 2
            let reference = try pixels(snapshot, renderers.full, over: nil)
            let compact = try compactPixels(snapshot, renderers.cropped)
            var worst = 0.0, stained = 0, inconsistent = 0, soft = 0
            for (value, actual) in zip(reference, compact) {
                func channel(_ index: Int) -> Double {
                    Double(Float16(bitPattern: UInt16(truncatingIfNeeded: value >> (16 * UInt64(index)))))
                }
                let raw = channel(3), alpha = min(1, max(0, raw))
                if raw <= 0 { stained += actual == .zero ? 0 : 1; continue }
                if alpha < 0.3 { soft += 1 }
                let r = channel(0) / raw, g = channel(1) / raw, b = channel(2) / raw
                let p3 = [0.01708263 * r + 0.07239744 * g + 0.91051993 * b, 0.0331942 * r + 0.9668058 * g,
                          0.82246197 * r + 0.17753803 * g]
                for index in 0..<3 {
                    let linear = min(1, max(0, p3[index]))
                    let shown = linear <= 0.0031308 ? linear * 12.92 : 1.055 * pow(linear, 1 / 2.4) - 0.055
                    worst = max(worst, abs(shown * alpha * 255 - Double(actual[index])))
                }
                worst = max(worst, abs(alpha * 255 - Double(actual.w)))
                if max(actual.x, actual.y, actual.z) > actual.w { inconsistent += 1 }
            }
            // One dither step, plus float rounding of the reference.
            XCTAssertLessThan(worst, 1.1)
            XCTAssertEqual(stained, 0, "transparent pixels must stay clear")
            XCTAssertEqual(inconsistent, 0, "color must not exceed coverage")
            XCTAssertGreaterThan(soft, 10_000)
            XCTAssertEqual(try compactPixels(snapshot, renderers.cropped), compact, "a still frame must not shimmer")

            // The pattern belongs to the view, so a cropped canvas keeps it.
            let region = PixelRect(minX: 0, minY: 96, maxX: 840, maxY: 700)
            snapshot.visiblePixels = region
            let cropped = try compactPixels(snapshot, renderers.cropped)
            let expected = compact[(region.minY * 840)..<(region.maxY * 840)]
            XCTAssertLessThan(zip(cropped, expected).filter { $0 != $1 }.count, cropped.count / 200)
        }
    }

    func testCompactDrawableFormatFollowsTheProperty() throws {
        let view = try makeView("Showcase/complex.ttml", time: 12, playing: false)
        let window = host(view)
        let own = try ownLayer(view)
        let supported = view.surface?.usesCompactDrawables == true
        let compact = supported ? LyricsMetalRenderer.compactPixelFormat : melismaLyricsPixelFormat
        view.render(at: 1)
        XCTAssertEqual(own.pixelFormat, compact)
        view.visibleCanvasRect = CGRect(x: 0, y: 0, width: 420, height: 300)
        view.render(at: 1.2)
        XCTAssertEqual(view.surface?.croppedLayer?.pixelFormat, compact)
        view.releaseRenderingResources()
        XCTAssertEqual(own.drawableSize, CGSize(width: 1, height: 1))
        view.surface?.queue.resume()
        view.prefersCompactDrawable = false
        view.visibleCanvasRect = nil
        view.render(at: 2)
        XCTAssertEqual(own.pixelFormat, melismaLyricsPixelFormat)
        XCTAssertEqual(own.colorspace?.name, CGColorSpace.extendedLinearSRGB)
        view.prefersCompactDrawable = true
        view.render(at: 2.1)
        XCTAssertEqual(own.pixelFormat, compact)
        view.releaseRenderingResources()
        _ = window
    }

    // MARK: Drawable release

    func testReleaseDropsDrawablesAndTheNextFrameRestoresThem() throws {
        for rect in [nil, CGRect(x: 0, y: 0, width: 420, height: 300)] {
            let view = try makeView("Showcase/complex.ttml", time: 12, playing: false)
            let window = host(view)
            let own = try ownLayer(view)
            let scale = own.contentsScale
            view.visibleCanvasRect = rect
            view.render(at: 1)
            XCTAssertEqual(view.surface?.croppedLayer == nil, rect == nil)
            let expectedFormat = view.surface?.usesCompactDrawables == true
                ? LyricsMetalRenderer.compactPixelFormat : melismaLyricsPixelFormat
            for round in 1...2 {
                autoreleasepool { view.releaseRenderingResources() }
                XCTAssertEqual(own.drawableSize, CGSize(width: 1, height: 1))
                XCTAssertEqual(own.pixelFormat, expectedFormat)
                XCTAssertNil(view.surface?.croppedLayer)
                view.surface?.queue.resume()
                view.render(at: 1 + Double(round))
                view.surface?.atlas.flush()
                view.render(at: 1 + Double(round))
                let active = view.surface?.croppedLayer ?? own
                XCTAssertEqual(active.drawableSize, CGSize(width: 420 * scale, height: (rect?.height ?? 700) * scale))
                XCTAssertGreaterThan(view.lastRenderSnapshot?.glyphCount ?? 0, 0)
            }
            view.releaseRenderingResources()
            _ = window
        }
    }

    /// Steady frames present from a Metal callback thread, resized ones in the
    /// transaction of the caller. Neither may keep a removed layer alive.
    func testReleaseFreesTheCroppedLayerAfterMixedFrames() throws {
        let view = try makeView("Showcase/complex.ttml", time: 12)
        let window = host(view)
        for round in 0..<6 {
            weak var removed: CAMetalLayer?
            view.surface?.queue.resume()
            // Deliberately outside any pool of its own, as in a host callback.
            for step in 0..<12 {
                view.visibleCanvasRect = CGRect(x: 0, y: 0, width: 420, height: 200 + 40 * CGFloat(step))
                for frame in 0..<3 { view.render(at: Double(round) + Double(step * 3 + frame) / 60) }
            }
            autoreleasepool {
                removed = view.surface?.croppedLayer
                XCTAssertNotNil(removed)
                view.releaseRenderingResources()
            }
            CATransaction.flush()
            XCTAssertNil(removed, "round \(round): the layer still holds its drawables")
        }
        _ = window
    }

    func testAViewShownRightAfterReleaseKeepsItsCanvas() throws {
        for rect in [nil, CGRect(x: 0, y: 0, width: 420, height: 300)] {
            let view = try makeView("Showcase/complex.ttml", time: 12, playing: false)
            let window = host(view)
            let own = try ownLayer(view)
            view.visibleCanvasRect = rect
            view.render(at: 1)
            view.isHidden = true
            view.releaseRenderingResources()
            view.isHidden = false
            view.render(at: 1.1)
            let expected = CGSize(width: 420 * own.contentsScale, height: (rect?.height ?? 700) * own.contentsScale)
            XCTAssertEqual((view.surface?.croppedLayer ?? own).drawableSize, expected)
            // Outlive the deferred discard of the view's own layer.
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            view.surface?.atlas.flush()
            view.render(at: 1.2)
            XCTAssertEqual((view.surface?.croppedLayer ?? own).drawableSize, expected)
            XCTAssertEqual(view.surface?.croppedLayer == nil, rect == nil)
            XCTAssertGreaterThan(view.lastRenderSnapshot?.glyphCount ?? 0, 0)
            view.releaseRenderingResources()
            _ = window
        }
    }

    /// Reports every switch to transactional presentation.
    private final class PresentationProbeLayer: CAMetalLayer {
        var onTransactional: (() -> Void)?
        override var presentsWithTransaction: Bool {
            get { super.presentsWithTransaction }
            set { if newValue { onTransactional?() }; super.presentsWithTransaction = newValue }
        }
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var stored = 0
        var value: Int { lock.lock(); defer { lock.unlock() }; return stored }
        func increment() { lock.lock(); stored += 1; lock.unlock() }
    }

    /// Holds GPU work back. Older SDKs do not mark `MTLSharedEvent` as Sendable.
    private final class Gate: @unchecked Sendable {
        let event: MTLSharedEvent
        init(_ event: MTLSharedEvent) { self.event = event }
        func open() { event.signaledValue = 1 }
    }

    func testAResizeWaitsForTheFrameInFlightBeforePresentingInATransaction() throws {
        let view = try makeView("Showcase/complex.ttml", time: 12, playing: false)
        view.render(at: 1)
        let surface = try XCTUnwrap(view.surface)
        var snapshot = try XCTUnwrap(view.lastRenderSnapshot)
        let layer = PresentationProbeLayer()
        layer.device = surface.device
        layer.pixelFormat = melismaLyricsPixelFormat
        let renderer = try LyricsMetalRenderer(device: surface.device, atlas: surface.atlas)
        let queue = MetalRenderQueue(layer: layer, renderer: renderer)
        let completed = Counter()
        queue.onCompleted = { _, _, _ in completed.increment() }
        XCTAssertTrue(queue.submitResized(snapshot))
        queue.waitUntilIdle()
        XCTAssertEqual(completed.value, 1)

        // Hold the next frame on the GPU while the resize arrives.
        let gate = Gate(try XCTUnwrap(surface.device.makeSharedEvent()))
        let encoded = expectation(description: "frame encoded")
        queue.encodeBackdrop = { buffer, _, _ in
            buffer.encodeWaitForEvent(gate.event, value: 1)
            encoded.fulfill()
            return false
        }
        queue.submit(snapshot)
        wait(for: [encoded], timeout: 5)
        queue.sync { queue.encodeBackdrop = nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { gate.open() }
        var seen: [Int] = []
        layer.onTransactional = { seen.append(completed.value) }
        snapshot.visiblePixels = PixelRect(minX: 0, minY: 0, maxX: 320, maxY: 320)
        XCTAssertTrue(queue.submitResized(snapshot))
        XCTAssertEqual(seen, [2])
        queue.waitUntilIdle()
    }

    func testReleaseLeavesAnExternalCanvasAlone() throws {
        let view = try makeView("Showcase/complex.ttml", time: 12, playing: false)
        let window = host(view)
        let shared = CAMetalLayer()
        shared.device = view.compositeDevice
        shared.pixelFormat = melismaLyricsPixelFormat
        view.attachCheckedCompositeTarget(layer: shared, needsFrame: { false }) { _, _, _ in false }
        view.render(at: 1)
        let size = shared.drawableSize
        XCTAssertGreaterThan(size.width, 1)
        view.releaseRenderingResources()
        XCTAssertEqual(shared.drawableSize, size)
        _ = window
    }

    func testBackdropWithoutDocumentReturnsAfterRelease() throws {
        let view = LyricsView(frame: CGRect(origin: .zero, size: size))
        view.configuration.appearance.backdropColor = LyricsColor(0.2, 0.1, 0.3)
        let window = host(view)
        view.automaticDisplayUpdates = false
        view.releaseRenderingResources()
        view.automaticDisplayUpdates = true
        let own = try ownLayer(view)
        XCTAssertEqual(own.drawableSize.height, 700 * own.contentsScale)
        view.releaseRenderingResources()
        _ = window
    }
}
