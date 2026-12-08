// Platform host types shared across macOS (AppKit) and iOS (UIKit).

import CoreGraphics
import Metal

/// Pixel format of the lyrics Metal canvas.
///
/// A composite host (`MelismaStage`) must configure its `CAMetalLayer` with the
/// same format so the backdrop and the lyrics can share one drawable.
public let melismaLyricsPixelFormat: MTLPixelFormat = .rgba16Float
#if os(macOS)
import AppKit

/// The native view class `LyricsView` inherits from: `NSView` on macOS.
public typealias MelismaPlatformView = NSView

/// The native menu item type for host context menus: `NSMenuItem` on macOS.
public typealias MelismaPlatformMenuItem = NSMenuItem

typealias PlatformFont = NSFont

enum PlatformColor {
    static func white(alpha: Double = 1) -> CGColor {
        NSColor(white: 1, alpha: alpha).cgColor
    }

    static var clear: CGColor {
        NSColor.clear.cgColor
    }

    static func srgb(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double) -> CGColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha).cgColor
    }

    static func displayP3(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double) -> CGColor {
        NSColor(displayP3Red: red, green: green, blue: blue, alpha: alpha).cgColor
    }
}
#elseif os(iOS)
import UIKit

/// The native view class `LyricsView` inherits from: `UIView` on iOS.
public typealias MelismaPlatformView = UIView

/// The native menu element type for host context menus: `UIMenuElement` on iOS.
public typealias MelismaPlatformMenuItem = UIMenuElement

typealias PlatformFont = UIFont

enum PlatformColor {
    static func white(alpha: Double = 1) -> CGColor {
        UIColor(white: 1, alpha: alpha).cgColor
    }

    static var clear: CGColor {
        UIColor.clear.cgColor
    }

    static func srgb(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double) -> CGColor {
        UIColor(red: red, green: green, blue: blue, alpha: alpha).cgColor
    }

    static func displayP3(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double) -> CGColor {
        UIColor(displayP3Red: red, green: green, blue: blue, alpha: alpha).cgColor
    }
}
#endif
