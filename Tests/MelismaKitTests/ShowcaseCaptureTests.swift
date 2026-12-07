#if os(iOS)
import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import MelismaKit

/// Renders the README media: a playback frame sequence (turned into a GIF by
/// `script/showcase/make.sh`) and the feature stills. Skipped unless
/// `MELISMA_CAPTURE_DIR` is set (`TEST_RUNNER_MELISMA_CAPTURE_DIR` through
/// xcodebuild), so it never runs in CI.
@MainActor
final class ShowcaseCaptureTests: XCTestCase {
    private let size = CGSize(width: 393, height: 680)

    private func outputDirectory() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["MELISMA_CAPTURE_DIR"] else {
            throw XCTSkip("Set MELISMA_CAPTURE_DIR to render the README media")
        }
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// `resource` is a file in `Fixtures/Showcase`, or an absolute path.
    private func makeView(_ resource: String, time: Double, playing: Bool, configure: (inout LyricsConfiguration) -> Void = { _ in }) throws -> LyricsView {
        let url = resource.hasPrefix("/") ? URL(fileURLWithPath: resource) : repositoryFile("Fixtures/Showcase/\(resource)")
        let data = try Data(contentsOf: url)
        let view = LyricsView(frame: CGRect(origin: .zero, size: size))
        view.automaticDisplayUpdates = false
        var configuration = view.configuration
        configuration.typography.fontSize = 30
        configuration.appearance.backdropColor = nil
        configure(&configuration)
        view.configuration = configuration
        try view.load(ttml: data, time: time, playing: playing, hostTime: 0)
        return view
    }

    /// Advances one frame and gives finished background bakes a moment to
    /// land, the way they would between display refreshes on a device.
    private func step(_ view: LyricsView, host: Double) {
        view.render(at: host)
        let deadline = Date().addingTimeInterval(2)
        repeat {
            RunLoop.main.run(until: Date().addingTimeInterval(0.002))
        } while view.hasPendingBlurBake && Date() < deadline
    }

    /// The lyric surface on a transparent canvas. `script/showcase` composites
    /// it over frames of AMLL's mesh-gradient background.
    private func image(of view: LyricsView, scale: Double) throws -> CGImage {
        let width = Int(size.width * scale), height = Int(size.height * scale)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.translateBy(x: 0, y: CGFloat(height)); context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        view.layer.render(in: context)
        return try XCTUnwrap(context.makeImage())
    }

    private func write(_ image: CGImage, to url: URL) throws {
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    /// Playback of `sunrise-duet.ttml`: a solo line hands over to an
    /// overlapping duet with long held words.
    func testRenderPlaybackFrames() throws {
        let directory = try outputDirectory().appendingPathComponent("frames", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let environment = ProcessInfo.processInfo.environment
        let start = Double(environment["MELISMA_CAPTURE_START"] ?? "") ?? 10
        let duration = Double(environment["MELISMA_CAPTURE_SECONDS"] ?? "") ?? 18
        let fps = Double(environment["MELISMA_CAPTURE_FPS"] ?? "") ?? 20
        let scale = Double(environment["MELISMA_CAPTURE_SCALE"] ?? "") ?? 1.25
        // Begin early and let the entry animation finish before recording.
        let warmUp = 2.5
        let ttml = environment["MELISMA_CAPTURE_TTML"].flatMap { $0.isEmpty ? nil : $0 } ?? "sunrise-duet.ttml"
        let view = try makeView(ttml, time: start - warmUp, playing: true)
        let tick = 1 / 60.0
        var host = 0.0
        while host < warmUp { step(view, host: host); host += tick }
        let frames = Int(duration * fps)
        for frame in 0..<frames {
            let target = warmUp + Double(frame) / fps
            // Springs integrate per tick, so render every 60 Hz step between captures.
            while host < target { step(view, host: host); host += tick }
            step(view, host: target)
            try write(try image(of: view, scale: scale), to: directory.appendingPathComponent(String(format: "frame-%04d.png", frame)))
        }
    }

    /// Stills for the README feature table, one per fixture and media time.
    func testRenderStills() throws {
        let directory = try outputDirectory()
        let stills: [(name: String, resource: String, time: Double)] = [
            ("hero", "sunrise-duet.ttml", 17.2),
            ("word-highlight", "sunrise-duet.ttml", 9.4),
            ("ruby", "duet-ruby.ttml", 1.4),
            ("glow", "glow-showcase.ttml", 2.2),
            ("background-vocals", "chorus-background.ttml", 4.0),
            ("interlude-dots", "complex.ttml", 31.0)
        ]
        let overrides = ProcessInfo.processInfo.environment["MELISMA_CAPTURE_STILLS"]
        for still in stills {
            var time = still.time
            if let match = overrides?.split(separator: ",").first(where: { $0.hasPrefix("\(still.name)=") }),
               let override = Double(match.dropFirst(still.name.count + 1)) {
                time = override
            }
            let warmUp = 2.5
            let view = try makeView(still.resource, time: time - warmUp, playing: true)
            var host = 0.0
            while host <= warmUp { step(view, host: host); host += 1 / 60.0 }
            try write(try image(of: view, scale: 2), to: directory.appendingPathComponent("\(still.name).png"))
        }
    }
}

#endif
