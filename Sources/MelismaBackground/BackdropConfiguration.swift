import Foundation

/// Four-band audio energy input driving subtle musical motion and breathing in `FluidBackdropView`.
///
/// Each band expects normalized energy in `0...1` (values outside are clamped internally).
public struct BackdropAudioEnergy: Equatable, Sendable {
    public var bass: Float
    public var lowMid: Float
    public var midHigh: Float
    public var presence: Float

    public static let zero = BackdropAudioEnergy()

    public init(
        bass: Float = 0,
        lowMid: Float = 0,
        midHigh: Float = 0,
        presence: Float = 0
    ) {
        self.bass = bass
        self.lowMid = lowMid
        self.midHigh = midHigh
        self.presence = presence
    }

    /// Convenience initializer for hosts providing a single scalar loudness / level in `0...1`.
    public init(level: Float) {
        let clamped = Self.clampUnit(level)
        self.bass = clamped
        self.lowMid = clamped * 0.85
        self.midHigh = clamped * 0.70
        self.presence = clamped * 0.55
    }

    internal var sanitized: BackdropAudioEnergy {
        BackdropAudioEnergy(
            bass: Self.clampUnit(bass),
            lowMid: Self.clampUnit(lowMid),
            midHigh: Self.clampUnit(midHigh),
            presence: Self.clampUnit(presence)
        )
    }

    internal var peak: Float {
        max(max(bass, lowMid), max(midHigh, presence))
    }

    private static func clampUnit(_ value: Float) -> Float {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }
}

/// Controls the response to normalized band energies, independent of playback volume.
public struct BackdropAudioResponse: Equatable, Sendable {
    /// Minimum bass level before the envelope, 0...0.8.
    public var threshold: Float = 0.10
    /// Fraction of the motion driven by low mids instead of bass, 0...1.
    public var lowMidMix: Float = 0
    /// Maximum fractional zoom at unit reactivity, 0...0.4.
    public var zoom: Float = 0.17
    /// Bass peak decay time constant in seconds, 0.15...1.5.
    public var decay: Float = 0.40
    /// Amount of independent mid-high saturation modulation, 0...1.
    public var colorResponse: Float = 0.15

    public init(
        threshold: Float = 0.10,
        lowMidMix: Float = 0,
        zoom: Float = 0.17,
        decay: Float = 0.40,
        colorResponse: Float = 0.15
    ) {
        self.threshold = threshold
        self.lowMidMix = lowMidMix
        self.zoom = zoom
        self.decay = decay
        self.colorResponse = colorResponse
    }

    internal var decaySeconds: Double {
        decay.isFinite ? Double(min(max(decay, 0.15), 1.5)) : 0.40
    }

    internal func gatedBass(_ input: Float) -> Float {
        let floor = threshold.isFinite ? min(max(threshold, 0), 0.8) : 0.10
        return max(0, input - floor) / (1 - floor)
    }

    internal func zoomFraction(for energy: BackdropAudioEnergy) -> Float {
        let mix = lowMidMix.isFinite ? min(max(lowMidMix, 0), 1) : 0
        let amplitude = zoom.isFinite ? min(max(zoom, 0), 0.4) : 0.17
        let pulse = energy.bass * (1 - mix) + energy.lowMid * mix
        // The envelope already uses quintic shaping. Squaring it again buries moderate hits.
        return amplitude * pulse
    }

    internal var colorGain: Float {
        colorResponse.isFinite ? min(max(colorResponse, 0), 1) : 0.15
    }
}

/// Controls how `MelismaBackground` responds to the system Reduce Motion accessibility setting.
public enum BackdropReduceMotionBehavior: String, CaseIterable, Hashable, Codable, Sendable {
    /// Follows the system Reduce Motion setting (default).
    case system
    /// Always applies reduced-motion rendering regardless of the system setting.
    case forceReduced
    /// Ignores the system Reduce Motion setting and keeps full fluid motion.
    case ignore

    /// A forced policy does not read system preferences.
    package func isReduced(system: @autoclosure () -> Bool) -> Bool {
        switch self {
        case .system: return system()
        case .forceReduced: return true
        case .ignore: return false
        }
    }
}

/// Visual grading, pinch-wave motion, and power-management configuration for `FluidBackdropView`.
public struct BackdropConfiguration: Equatable, Sendable {
    /// Rec.709 color saturation multiplier applied in perceptual sRGB space (`1.80` default).
    public var saturation: Float
    /// Gentle darkening applied before saturation so bright covers stay luminous and readable (`0.30` default).
    public var dimAmount: Float
    /// Soft atmospheric mist lift toward white (`0.08` default) keeping shadows luminous and velvety.
    public var shadowLift: Float
    /// Overall luminance multiplier applied after perceptual gamut taming (`1.0` default, clamped `0.1...2.0`).
    public var brightness: Float
    /// Multiplier on quarter-resolution Gaussian blur sigma (`0.75` default, clamped `0.25...2.0`).
    public var blurScale: Float
    /// Sweeping monotonic pinch-wave intensity (`0.0` open blurred wash, `1.0` full wave composition, clamped `0...1`).
    public var foldIntensity: Float
    /// Orbital rotation and pinch-wave breathing speed multiplier (`1.0` default).
    public var flowSpeed: Float
    /// Intensity multiplier for audio-reactive pulse scale, contrast, and saturation (`0.85` default).
    public var audioReactivity: Float
    public var audioResponse: BackdropAudioResponse
    /// Crossfade duration in seconds when transitioning between artworks (`0.8` default).
    public var crossfadeDuration: Double
    /// Preferred Metal render frame rate, automatically clamped to `1...120`.
    public var preferredFramesPerSecond: Int {
        didSet {
            preferredFramesPerSecond = Self.clampFPS(preferredFramesPerSecond)
        }
    }
    /// When `true`, smoothly relaxes toward an open wide wash and pauses the display loop once `isPlaying` is `false`
    /// and transitions/audio energy have settled.
    public var pauseWhenIdle: Bool
    /// Isotropic blue-noise dither strength for integer pixel formats (`1.0` applies `±0.5 LSB`; floating-point targets bypass dithering).
    public var ditherStrength: Float
    /// Controls how the backdrop responds to the system Reduce Motion accessibility setting (default: `.system`).
    ///
    /// When reduced motion is active, continuous fluid rotation and audio-reactive pulsing pause
    /// into a calm static artwork wash while still crossfading cleanly across artwork changes.
    public var reduceMotionBehavior: BackdropReduceMotionBehavior = .system

    /// Balanced standard configuration designed to look airy, velvety, and lyric-friendly across all covers.
    public static let standard = BackdropConfiguration()

    public init(
        saturation: Float = 1.80,
        dimAmount: Float = 0.30,
        shadowLift: Float = 0.08,
        brightness: Float = 1.0,
        blurScale: Float = 0.75,
        foldIntensity: Float = 1.0,
        flowSpeed: Float = 1.0,
        audioReactivity: Float = 0.85,
        audioResponse: BackdropAudioResponse = .init(),
        crossfadeDuration: Double = 0.8,
        preferredFramesPerSecond: Int = 60,
        pauseWhenIdle: Bool = true,
        ditherStrength: Float = 1.0
    ) {
        self.saturation = saturation
        self.dimAmount = dimAmount
        self.shadowLift = shadowLift
        self.brightness = brightness
        self.blurScale = blurScale
        self.foldIntensity = foldIntensity
        self.flowSpeed = flowSpeed
        self.audioReactivity = audioReactivity
        self.audioResponse = audioResponse
        self.crossfadeDuration = crossfadeDuration
        self.preferredFramesPerSecond = Self.clampFPS(preferredFramesPerSecond)
        self.pauseWhenIdle = pauseWhenIdle
        self.ditherStrength = ditherStrength
    }

    public init(
        saturation: Float = 1.80,
        dimAmount: Float = 0.30,
        shadowLift: Float = 0.08,
        brightness: Float = 1.0,
        blurScale: Float = 0.75,
        foldIntensity: Float = 1.0,
        flowSpeed: Float = 1.0,
        audioReactivity: Float = 0.85,
        audioResponse: BackdropAudioResponse = .init(),
        crossfadeDuration: Double = 0.8,
        preferredFramesPerSecond: Int = 60,
        pauseWhenIdle: Bool = true,
        ditherStrength: Float = 1.0,
        reduceMotionBehavior: BackdropReduceMotionBehavior
    ) {
        self.init(
            saturation: saturation,
            dimAmount: dimAmount,
            shadowLift: shadowLift,
            brightness: brightness,
            blurScale: blurScale,
            foldIntensity: foldIntensity,
            flowSpeed: flowSpeed,
            audioReactivity: audioReactivity,
            audioResponse: audioResponse,
            crossfadeDuration: crossfadeDuration,
            preferredFramesPerSecond: preferredFramesPerSecond,
            pauseWhenIdle: pauseWhenIdle,
            ditherStrength: ditherStrength
        )
        self.reduceMotionBehavior = reduceMotionBehavior
    }

    internal static func clampFPS(_ fps: Int) -> Int {
        min(max(fps, 1), 120)
    }
}
