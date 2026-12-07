import CoreGraphics
import Foundation

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

#if canImport(SwiftUI)
import SwiftUI
#endif

/// Cross-platform dynamic color value used by transport controls.
///
/// Supports semantic system colors, explicit sRGB and Display P3 values,
/// explicit light/dark pairs, and bridging from AppKit, UIKit, or SwiftUI colors.
public struct ControlColor: Equatable, Hashable, Sendable {
    internal enum Semantic: Hashable, Sendable {
        case primary
        case secondary
        case tertiary
    }

    internal indirect enum Storage: Hashable, @unchecked Sendable {
        case semantic(Semantic)
        case srgb(red: Double, green: Double, blue: Double, alpha: Double)
        case displayP3(red: Double, green: Double, blue: Double, alpha: Double)
        case dynamic(light: ControlColor, dark: ControlColor)
        #if os(macOS)
        case platform(NSColor)
        #elseif os(iOS)
        case platform(UIColor)
        #endif
        #if canImport(SwiftUI)
        case swiftUI(Color)
        #endif
    }

    internal let storage: Storage

    internal init(storage: Storage) {
        self.storage = storage
    }

    /// Primary label color that adapts automatically to light, dark, and high-contrast appearances.
    public static let primary = ControlColor(storage: .semantic(.primary))

    /// Secondary label color that adapts automatically to light, dark, and high-contrast appearances.
    public static let secondary = ControlColor(storage: .semantic(.secondary))

    /// Tertiary label color that adapts automatically to light, dark, and high-contrast appearances.
    public static let tertiary = ControlColor(storage: .semantic(.tertiary))

    /// Creates a color in the sRGB color space.
    public static func srgb(
        red: Double,
        green: Double,
        blue: Double,
        alpha: Double = 1
    ) -> ControlColor {
        ControlColor(
            storage: .srgb(
                red: sanitizeComponent(red),
                green: sanitizeComponent(green),
                blue: sanitizeComponent(blue),
                alpha: sanitizeAlpha(alpha)
            )
        )
    }

    /// Creates a color in the Display P3 color space.
    public static func displayP3(
        red: Double,
        green: Double,
        blue: Double,
        alpha: Double = 1
    ) -> ControlColor {
        ControlColor(
            storage: .displayP3(
                red: sanitizeComponent(red),
                green: sanitizeComponent(green),
                blue: sanitizeComponent(blue),
                alpha: sanitizeAlpha(alpha)
            )
        )
    }

    /// Creates an achromatic sRGB color.
    public static func white(_ white: Double = 1, alpha: Double = 1) -> ControlColor {
        let w = sanitizeComponent(white)
        return .srgb(red: w, green: w, blue: w, alpha: alpha)
    }

    /// Creates a dynamic color that resolves to `light` or `dark` based on the active appearance.
    public static func dynamic(light: ControlColor, dark: ControlColor) -> ControlColor {
        ControlColor(storage: .dynamic(light: light, dark: dark))
    }

    #if os(macOS)
    public init(_ nsColor: NSColor) {
        self.storage = .platform(nsColor)
    }
    #elseif os(iOS)
    public init(_ uiColor: UIColor) {
        self.storage = .platform(uiColor)
    }
    #endif

    #if canImport(SwiftUI)
    public init(_ color: Color) {
        self.storage = .swiftUI(color)
    }
    #endif

    private static func sanitizeComponent(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return value
    }

    private static func sanitizeAlpha(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return min(max(value, 0), 1)
    }

    private static let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let displayP3Space = CGColorSpace(name: CGColorSpace.displayP3) ?? srgbSpace

    private static func makeCGColor(
        space: CGColorSpace,
        red: Double,
        green: Double,
        blue: Double,
        alpha: Double
    ) -> CGColor {
        let components: [CGFloat] = [CGFloat(red), CGFloat(green), CGFloat(blue), CGFloat(alpha)]
        return CGColor(colorSpace: space, components: components)
            ?? CGColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    }

    #if os(macOS)
    internal func resolvedCGColor(for appearance: NSAppearance) -> CGColor {
        switch storage {
        case let .semantic(semantic):
            let nsColor: NSColor
            switch semantic {
            case .primary: nsColor = .labelColor
            case .secondary: nsColor = .secondaryLabelColor
            case .tertiary: nsColor = .tertiaryLabelColor
            }
            return Self.resolveNSColor(nsColor, in: appearance)
        case let .srgb(red, green, blue, alpha):
            return Self.makeCGColor(space: Self.srgbSpace, red: red, green: green, blue: blue, alpha: alpha)
        case let .displayP3(red, green, blue, alpha):
            return Self.makeCGColor(space: Self.displayP3Space, red: red, green: green, blue: blue, alpha: alpha)
        case let .dynamic(light, dark):
            let isDark = Self.isDarkAppearance(appearance)
            return (isDark ? dark : light).resolvedCGColor(for: appearance)
        case let .platform(nsColor):
            return Self.resolveNSColor(nsColor, in: appearance)
        #if canImport(SwiftUI)
        case let .swiftUI(color):
            return Self.resolveNSColor(NSColor(color), in: appearance)
        #endif
        }
    }

    private static func isDarkAppearance(_ appearance: NSAppearance) -> Bool {
        let match = appearance.bestMatch(from: [
            .accessibilityHighContrastDarkAqua,
            .darkAqua,
            .accessibilityHighContrastAqua,
            .aqua
        ])
        return match == .darkAqua || match == .accessibilityHighContrastDarkAqua
    }

    private static func resolveNSColor(_ nsColor: NSColor, in appearance: NSAppearance) -> CGColor {
        var resolved: CGColor?
        appearance.performAsCurrentDrawingAppearance {
            resolved = nsColor.cgColor
        }
        return resolved ?? nsColor.cgColor
    }
    #elseif os(iOS)
    internal func resolvedCGColor(for traitCollection: UITraitCollection) -> CGColor {
        switch storage {
        case let .semantic(semantic):
            let uiColor: UIColor
            switch semantic {
            case .primary: uiColor = .label
            case .secondary: uiColor = .secondaryLabel
            case .tertiary: uiColor = .tertiaryLabel
            }
            return uiColor.resolvedColor(with: traitCollection).cgColor
        case let .srgb(red, green, blue, alpha):
            return Self.makeCGColor(space: Self.srgbSpace, red: red, green: green, blue: blue, alpha: alpha)
        case let .displayP3(red, green, blue, alpha):
            return Self.makeCGColor(space: Self.displayP3Space, red: red, green: green, blue: blue, alpha: alpha)
        case let .dynamic(light, dark):
            let isDark = traitCollection.userInterfaceStyle == .dark
            return (isDark ? dark : light).resolvedCGColor(for: traitCollection)
        case let .platform(uiColor):
            return uiColor.resolvedColor(with: traitCollection).cgColor
        #if canImport(SwiftUI)
        case let .swiftUI(color):
            return UIColor(color).resolvedColor(with: traitCollection).cgColor
        #endif
        }
    }
    #endif
}
