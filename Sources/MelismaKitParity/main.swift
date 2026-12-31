#if os(macOS)
import AppKit
import MelismaKit
import MelismaKitBenchCore

/// Compare the same deterministic playback with and without GPU row reuse.
/// Only the current pair of frames is retained.
private enum MelismaKitParity {
    enum Failure: Error { case capture, missingInk }

    @MainActor
    static func makeView(data: Data) throws -> LyricsView {
        let view = LyricsView(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
        view.automaticDisplayUpdates = false
        view.lowPowerModeOverride = false
        view.configuration.appearance.palette = .dark
        view.configuration.performance.renderScale = 0.75
        view.configuration.effects.wordFadeWidth = 0.7
        view.configuration.performance.overscan = 260
        try view.load(ttml: data, time: 0.5, playing: true, hostTime: 0)
        return view
    }

    static func pixels(_ image: CGImage) throws -> Data {
        let w = image.width, h = image.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let address = context.data else { throw Failure.capture }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return Data(bytes: address, count: w * h * 4)
    }

    static func save(_ image: CGImage, _ name: String) throws {
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw Failure.capture }
        try data.write(to: URL(fileURLWithPath: "/tmp/parity_\(name).png"), options: .atomic)
    }

    @MainActor
    static func run() throws {
        _ = NSApplication.shared
        let transition = CommandLine.arguments.dropFirst().first == "transition"
        let data = Data(SyntheticTTML.scaled(lines: 14, mode: .word).utf8)
        let view = try makeView(data: data)
        let compare = try view.makeBlurComparison()
        var hits = 0
        var changed = 0
        var focus = Set<Int>()
        let count = transition ? 150 : 1
        for i in 0..<(40 + count) {
            try autoreleasepool {
                let time = Double(i) / 30
                let frame = view.render(at: time)
                // A settled comparison must exercise a real reuse, even if
                // the entry animation is still changing between clock ticks.
                if !transition && i == 40 { _ = compare() }
                guard let (a, b, reused) = compare() else { throw Failure.capture }
                guard i >= 40 else { return }
                hits += reused
                focus.insert(frame.timeline.focus)
                let lhs = try pixels(a), rhs = try pixels(b)
                if i == 40 {
                    guard lhs.contains(where: { $0 > 160 && $0 < 255 }),
                          frame.groups.contains(where: { $0.blur > 0 }) else { throw Failure.missingInk }
                }
                let different = lhs != rhs
                let index = i - 40
                if !transition || [0, 10, 26, 46].contains(index) || (different && changed == 0) {
                    let prefix = transition ? "t\(index)_" : ""
                    try save(a, prefix + "live")
                    try save(b, prefix + "baked")
                }
                if different { changed += 1 }
            }
        }
        print("hits=\(hits) frames=\(count) differing=\(changed) focus=\(focus.sorted())")
        if changed > 0 || hits == 0 || (transition && focus.count < 2) { exit(1) }
    }
}

try MainActor.assumeIsolated {
    try MelismaKitParity.run()
}
#else
import Foundation

// Xcode also links the package's executables when building the iOS package scheme.
FileHandle.standardError.write(Data("MelismaKitParity requires macOS.\n".utf8))
exit(EXIT_FAILURE)
#endif
