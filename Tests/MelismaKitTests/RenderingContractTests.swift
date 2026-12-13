import CoreGraphics
import CoreText
import Metal
import QuartzCore
import XCTest
@testable import MelismaKit

final class RenderingContractTests: XCTestCase {
    func testLongTranslationKeepsLogicalWidthAtRetinaScales() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Metal required") }
        let atlas = try XCTUnwrap(GlyphAtlas(device: device, cache: GlyphCache()))
        let font = CTFontCreateWithName("Helvetica" as CFString, 24, nil)
        let text = String(repeating: "Translation ", count: 10)
        let line = TextLayoutEngine.shape(text, font: font)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        XCTAssertGreaterThan(width, 1024)
        let run = GlyphPlacement(text: text, origin: .zero, width: width, font: font, characterIndex: nil)
        for scale in [1.0, 2.0, 3.0] {
            atlas.prefetch([run], scale: scale)
            atlas.flush()
            let slot = try XCTUnwrap(atlas.reserve(run, scale: scale))
            let batch = try XCTUnwrap(atlas.takeUploads(for: slot.generation))
            let upload = try XCTUnwrap(batch.uploads.first)
            XCTAssertLessThanOrEqual(upload.width, 2046)
            XCTAssertEqual(slot.pointSize.width, ceil(width + 2 * 24 * 0.12), accuracy: 1)
            XCTAssertGreaterThan(slot.uv.z, slot.uv.x)
            XCTAssertLessThanOrEqual(slot.uv.z, 1)
            if scale == 1 { XCTAssertEqual(slot.scale, scale) }
            else { XCTAssertLessThan(slot.scale, scale) }
        }
    }

    @MainActor
    func testClearCaptureUsesConfiguredAlphaAndNoStaleLyrics() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal required") }
        let view = LyricsView(frame: CGRect(x: 0, y: 0, width: 160, height: 160))
        view.automaticDisplayUpdates = false
        let source = "<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='0s' end='2s'>A</p></div></body></tt>"
        try view.load(ttml: Data(source.utf8), time: 1, playing: false, hostTime: 0)
        for color in [nil, LyricsColor(0.5, 0.2, 0.1)] {
            view.configuration.appearance.backdropColor = color
            view.clear()
            let image = try XCTUnwrap(view.snapshotImage(scale: 1))
            let context = try XCTUnwrap(CGContext(
                data: nil, width: 160, height: 160, bitsPerComponent: 8, bytesPerRow: 640,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 160, height: 160))
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            let expected: UInt8 = color == nil ? 0 : 255
            XCTAssertTrue((0..<(160 * 160)).allSatisfy { bytes[$0 * 4 + 3] == expected })
        }
    }

    @MainActor
    func testInvalidCompositeFormatDoesNotReplaceOwnLayer() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal required") }
        let view = LyricsView(frame: .zero)
        let layer = CAMetalLayer()
        layer.device = try XCTUnwrap(view.compositeDevice)
        layer.pixelFormat = .bgra8Unorm
        view.attachCheckedCompositeTarget(layer: layer, needsFrame: { true }) { _, _, _ in false }
        XCTAssertFalse(view.isComposingIntoExternalSurface)
    }
}
