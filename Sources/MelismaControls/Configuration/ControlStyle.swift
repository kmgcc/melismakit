import Foundation

#if os(macOS)
import CoreImage
#endif

#if canImport(SwiftUI)
import SwiftUI
#endif

/// Cross-platform blend mode aligned with SwiftUI `BlendMode`.
///
/// - In SwiftUI views (`PlayPauseButton`, `SkipButton`, `TransportControls`), all 18 modes
///   are applied through the public `.blendMode(_:)` modifier, falling back to `.normal`
///   when disabled.
/// - In native AppKit views on macOS, modes with an official public `CIFilter` equivalent
///   are mapped onto `CALayer.compositingFilter`. `.plusDarker` has no public `CIFilter`
///   counterpart and falls back to `.normal`.
/// - In native UIKit views on iOS, `CALayer.compositingFilter` is never used; host apps
///   should wrap controls in `UIVisualEffectView` vibrancy or use the SwiftUI wrappers.
public enum ControlBlendMode: String, CaseIterable, Hashable, Codable, Sendable {
    case normal
    case plusLighter
    case plusDarker
    case multiply
    case screen
    case overlay
    case darken
    case lighten
    case colorDodge
    case colorBurn
    case softLight
    case hardLight
    case difference
    case exclusion
    case hue
    case saturation
    case color
    case luminosity

    #if os(macOS)
    /// Public Core Image filter name for AppKit `CALayer.compositingFilter`, or `nil` for default compositing.
    internal var publicCoreImageFilterName: String? {
        switch self {
        case .normal: return nil
        case .plusLighter: return "CIAdditionCompositing"
        case .plusDarker: return nil
        case .multiply: return "CIMultiplyBlendMode"
        case .screen: return "CIScreenBlendMode"
        case .overlay: return "CIOverlayBlendMode"
        case .darken: return "CIDarkenBlendMode"
        case .lighten: return "CILightenBlendMode"
        case .colorDodge: return "CIColorDodgeBlendMode"
        case .colorBurn: return "CIColorBurnBlendMode"
        case .softLight: return "CISoftLightBlendMode"
        case .hardLight: return "CIHardLightBlendMode"
        case .difference: return "CIDifferenceBlendMode"
        case .exclusion: return "CIExclusionBlendMode"
        case .hue: return "CIHueBlendMode"
        case .saturation: return "CISaturationBlendMode"
        case .color: return "CIColorBlendMode"
        case .luminosity: return "CILuminosityBlendMode"
        }
    }

    internal func makeCoreImageFilter() -> CIFilter? {
        guard let name = publicCoreImageFilterName else { return nil }
        return CIFilter(name: name)
    }
    #endif

    #if canImport(SwiftUI)
    internal var swiftUIBlendMode: BlendMode {
        switch self {
        case .normal: return .normal
        case .plusLighter: return .plusLighter
        case .plusDarker: return .plusDarker
        case .multiply: return .multiply
        case .screen: return .screen
        case .overlay: return .overlay
        case .darken: return .darken
        case .lighten: return .lighten
        case .colorDodge: return .colorDodge
        case .colorBurn: return .colorBurn
        case .softLight: return .softLight
        case .hardLight: return .hardLight
        case .difference: return .difference
        case .exclusion: return .exclusion
        case .hue: return .hue
        case .saturation: return .saturation
        case .color: return .color
        case .luminosity: return .luminosity
        }
    }
    #endif
}

/// Haptic feedback policy triggered when a transport button commits an action.
public enum ControlHapticFeedback: String, CaseIterable, Hashable, Codable, Sendable {
    /// Platform default: `.light` on iOS, `.none` on macOS.
    case automatic
    case none
    case light
    case medium
    case selection
}

/// Policy controlling how system Reduce Motion preferences affect control animations.
public enum ControlReduceMotionBehavior: String, CaseIterable, Hashable, Codable, Sendable {
    /// Follow system and SwiftUI environment Reduce Motion settings.
    case system
    /// Always use reduced-motion crossfades and restrained press feedback.
    case forceReduced
    /// Ignore system Reduce Motion settings and run full spring animations.
    case ignore
}

/// Visual styling and feedback options for transport controls.
public struct ControlStyle: Equatable, Hashable, Sendable {
    private static let defaultColorTransitionDuration: TimeInterval = 0.35
    private static let defaultDisabledOpacity: Double = 0.35

    private var _colorTransitionDuration: TimeInterval
    private var _disabledOpacity: Double

    /// Symbol fill color when enabled. Defaults to `.primary`.
    public var tintColor: ControlColor

    /// Optional explicit symbol fill color when disabled.
    /// When `nil` (the default), disabled controls preserve `tintColor` at `disabledOpacity`.
    public var disabledColor: ControlColor?

    /// Opacity multiplier applied to `tintColor` when disabled and `disabledColor == nil`.
    /// Defaults to `0.35`. Clamped to `0...1`.
    public var disabledOpacity: Double {
        get { _disabledOpacity }
        set { _disabledOpacity = Self.sanitizeOpacity(newValue) }
    }

    /// Duration in seconds for animated color transitions. Defaults to `0.35`. Clamped to `>= 0`.
    public var colorTransitionDuration: TimeInterval {
        get { _colorTransitionDuration }
        set { _colorTransitionDuration = Self.sanitizeDuration(newValue) }
    }

    /// Blend mode applied when enabled; disabled controls always fall back to `.normal`.
    public var blendMode: ControlBlendMode

    /// Show a translucent, tint-colored circle behind a pressed transport symbol.
    public var showsPressHighlight: Bool

    /// Show the translucent press highlight circle on external/programmatic feedback triggers
    /// (such as keyboard media keys, Control Center, or `triggerPressFeedback`).
    /// Defaults to `false` so external feedback animates only the button body unless opted in.
    public var showsExternalPressHighlight: Bool = false

    internal var createsPressHighlightLayer: Bool {
        showsPressHighlight || showsExternalPressHighlight
    }

    /// Haptic feedback policy. Defaults to `.automatic`.
    public var hapticFeedback: ControlHapticFeedback

    public init(
        tintColor: ControlColor = .primary,
        disabledColor: ControlColor? = nil,
        disabledOpacity: Double = 0.35,
        colorTransitionDuration: TimeInterval = 0.35,
        blendMode: ControlBlendMode = .normal,
        hapticFeedback: ControlHapticFeedback = .automatic,
        showsPressHighlight: Bool = false
    ) {
        self.tintColor = tintColor
        self.disabledColor = disabledColor
        self._disabledOpacity = Self.sanitizeOpacity(disabledOpacity)
        self._colorTransitionDuration = Self.sanitizeDuration(colorTransitionDuration)
        self.blendMode = blendMode
        self.hapticFeedback = hapticFeedback
        self.showsPressHighlight = showsPressHighlight
    }

    public static let standard = ControlStyle()

    private static func sanitizeDuration(_ value: TimeInterval) -> TimeInterval {
        guard value.isFinite else { return defaultColorTransitionDuration }
        return max(0, value)
    }

    private static func sanitizeOpacity(_ value: Double) -> Double {
        guard value.isFinite else { return defaultDisabledOpacity }
        return min(1, max(0, value))
    }
}
