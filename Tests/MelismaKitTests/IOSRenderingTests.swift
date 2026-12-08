import CoreGraphics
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
