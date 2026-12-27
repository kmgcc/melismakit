import CoreGraphics
import CoreText
import Foundation
@testable import MelismaKit
#if os(macOS)
import AppKit

/// Whether `family` is installed on macOS.
func fontFamilyAvailable(_ family: String) -> Bool {
    NSFontManager.shared.availableMembers(ofFontFamily: family) != nil
}
#elseif os(iOS)
import UIKit

/// Lets the shared tests spell view frames the AppKit way on every platform.
typealias NSRect = CGRect
typealias NSSize = CGSize

extension UIView {
    /// AppKit's resize entry point, so resize tests read the same on iOS.
    func setFrameSize(_ size: CGSize) { frame.size = size }
}

/// Whether `family` is installed on iOS.
func fontFamilyAvailable(_ family: String) -> Bool {
    !UIFont.fontNames(forFamilyName: family).isEmpty
}
#endif

/// The device-RGB components of one pixel, with `y` counted from the top row.
func pixelComponents(of image: CGImage, x: Int, y: Int) -> (red: Double, green: Double, blue: Double, alpha: Double)? {
    var pixel = [UInt8](repeating: 0, count: 4)
    guard let context = CGContext(
        data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    // Shift the image so the requested pixel lands on the 1x1 canvas.
    context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
    let alpha = Double(pixel[3]) / 255
    guard alpha > 0 else { return (0, 0, 0, 0) }
    return (Double(pixel[0]) / 255 / alpha, Double(pixel[1]) / 255 / alpha, Double(pixel[2]) / 255 / alpha, alpha)
}

/// Every resolved glyph visual of `line`, in declaration order: the main words
/// first, then the sub-line (translation / romanization) glyphs.
func glyphVisuals(of line: LineNode) -> [GlyphVisual] {
    line.words.flatMap(\.glyphs).compactMap(\.visual) + line.sublines.compactMap(\.visual)
}

/// A file under the repository, located relative to this source file.
func repositoryFile(_ relativePath: String) -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent(relativePath)
}

extension LyricsView {
    /// Measures every row without advancing time. A frame stops measuring after
    /// 4 ms of wall-clock time but always handles one row, so on a busy machine
    /// the first frame of a document can still hold estimated heights.
    @MainActor
    func finishLayout(at now: Double) {
        for _ in 0..<(document?.groups.count ?? 0) { render(at: now) }
    }
}

/// Manual frame stepping alone still inherits accessibility settings from
/// the host. Motion assertions need the animated path even on headless CI.
/// The explicit Reduce Motion case is exercised in Phase2CoreAPITests.
@MainActor
func makeMotionTestView(frame: CGRect) -> LyricsView {
    let view = LyricsView(frame: frame)
    view.automaticDisplayUpdates = false
    view.reduceMotionOverride = false
    view.lowPowerModeOverride = false
    return view
}
