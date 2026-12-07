#if os(iOS)
import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import MelismaKit

/// iOS has no live layer filters, so blur is always baked and emphasis glow is
/// a layer shadow. These tests drive the renderer frame by frame and, when
/// `MELISMA_PREVIEW_DIR` is set (`TEST_RUNNER_MELISMA_PREVIEW_DIR` through
/// xcodebuild), write what the screen shows to PNG files for review.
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
    /// `done` holds. A bake started in a frame is allowed to land before the
    /// next one, as it would on a device, however slow the test machine is.
    @discardableResult
    private func play(_ view: LyricsView, seconds: Double, until done: () -> Bool = { false }) -> Double {
        for frame in 0...Int(seconds * 60) {
            let host = Double(frame) / 60
            view.render(at: host)
            settleBakes(view)
            if done() { return host }
        }
        return seconds
    }

    private func settleBakes(_ view: LyricsView) {
        let deadline = Date().addingTimeInterval(2)
        repeat {
            RunLoop.main.run(until: Date().addingTimeInterval(0.002))
        } while view.hasPendingBlurBake && Date() < deadline
    }

    private func writePreview(_ view: LyricsView, name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["MELISMA_PREVIEW_DIR"] else { return }
        let scale = 3.0
        let width = Int(view.bounds.width * scale), height = Int(view.bounds.height * scale)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.translateBy(x: 0, y: CGFloat(height)); context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        view.layer.render(in: context)
        let image = try XCTUnwrap(context.makeImage())
        let url = URL(fileURLWithPath: directory).appendingPathComponent("\(name).png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    func testBlurredRowsAreBakedDuringPlayback() throws {
        let view = try makeView("complex.ttml", time: 12, playing: true)
        let firstBake = play(view, seconds: 3) { !view.blurBakedGroupIndices.isEmpty }
        // Visible rows settle about a second into the entry animation.
        XCTAssertLessThan(firstBake, 2, "Blurred rows should start baking soon after load")
        play(view, seconds: 0.5)
        let frame = try XCTUnwrap(view.lastFrame)
        let blurred = frame.groups.filter { $0.blur > 0.01 && !$0.active }.map(\.index)
        XCTAssertFalse(blurred.isEmpty, "Expected inactive rows to carry blur")
        XCTAssertFalse(view.blurBakedGroupIndices.isEmpty, "Blurred rows must be baked while playing on iOS")
        XCTAssertTrue(Set(view.blurBakedGroupIndices).isSubset(of: Set(frame.groups.filter { !$0.active }.map(\.index))))
        try writePreview(view, name: "complex-playing")
    }

    func testEmphasisGlowUsesLayerShadow() throws {
        let view = try makeView("glow-showcase.ttml", time: 0, playing: true)
        play(view, seconds: 2.2)
        XCTAssertGreaterThan(view.shadowGlowGlyphCount, 0, "A long emphasized word should cast a shadow glow")
        try writePreview(view, name: "glow-emphasis")
    }

    func testPausedSurfaceSettlesIntoBakedRows() throws {
        let view = try makeView("complex.ttml", time: 20, playing: false)
        play(view, seconds: 3) { view.blurBakedGroupIndices.count >= 3 }
        XCTAssertFalse(view.blurBakedGroupIndices.isEmpty)
        try writePreview(view, name: "complex-paused")
    }

    /// A baked row already carries its blur, so `snapshotImage` must draw it
    /// as is instead of blurring it a second time.
    func testSnapshotMatchesOnScreenRendering() throws {
        let view = try makeView("complex.ttml", time: 20, playing: false)
        // Wait until every blurred row on screen shows its bake; until then the
        // screen draws it sharp while the export already blurs it.
        func blurredRows() -> Set<Int> {
            Set(view.lastFrame?.groups.filter { $0.blur > 0.01 && !$0.active }.map(\.index) ?? [])
        }
        play(view, seconds: 5) { !blurredRows().isEmpty && blurredRows().isSubset(of: Set(view.blurBakedGroupIndices)) }
        XCTAssertGreaterThanOrEqual(view.blurBakedGroupIndices.count, 3)
        let scale = 2.0
        let snapshot = try XCTUnwrap(view.snapshotImage(scale: scale))
        let width = snapshot.width, height = snapshot.height
        func pixels(_ draw: (CGContext) -> Void) throws -> [UInt8] {
            var buffer = [UInt8](repeating: 0, count: width * height * 4)
            let context = try XCTUnwrap(CGContext(
                data: &buffer, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            draw(context)
            return buffer
        }
        let exported = try pixels { $0.draw(snapshot, in: CGRect(x: 0, y: 0, width: width, height: height)) }
        let onScreen = try pixels { context in
            context.translateBy(x: 0, y: CGFloat(height)); context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
            view.layer.render(in: context)
        }
        // Compare only pixels that carry lyrics in either image.
        let backdrop = exported[0..<3].map(Int.init)
        var difference = 0, count = 0
        for i in stride(from: 0, to: exported.count, by: 4) {
            let a = (0..<3).map { Int(exported[i + $0]) }, b = (0..<3).map { Int(onScreen[i + $0]) }
            guard zip(a, backdrop).contains(where: { abs($0 - $1) > 8 }) || zip(b, backdrop).contains(where: { abs($0 - $1) > 8 }) else { continue }
            difference += zip(a, b).map { abs($0 - $1) }.reduce(0, +); count += 3
        }
        if let directory = ProcessInfo.processInfo.environment["MELISMA_PREVIEW_DIR"] {
            for (name, buffer) in [("snapshot-exported", exported), ("snapshot-onscreen", onScreen)] {
                var copy = buffer
                let context = try XCTUnwrap(CGContext(data: &copy, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                let url = URL(fileURLWithPath: directory).appendingPathComponent("\(name).png")
                let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
                CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
                CGImageDestinationFinalize(destination)
            }
        }
        let mean = Double(difference) / Double(max(1, count))
        XCTAssertGreaterThan(count, 1000)
        XCTAssertLessThan(mean, 0.5, "Exported pixels should match what the screen shows")
    }
}

#endif
