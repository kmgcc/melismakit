import Foundation
import QuartzCore

/// Zero-dependency analytical second-order damped spring solver and `CASpringAnimation` builder.
internal struct ControlSpring: Equatable, Hashable, Sendable {
    static let maximumInitialVelocityMagnitude: Double = 6.0
    static let minimumSettlingDuration: TimeInterval = 0.05
    static let maximumSettlingDuration: TimeInterval = 2.0

    let parameters: ControlSpringParameters
    let mass: Double = 1.0
    let angularFrequency: Double
    let stiffness: Double
    let dampingRatio: Double
    let damping: Double

    init(parameters: ControlSpringParameters) {
        self.parameters = parameters
        let omega0 = (2.0 * Double.pi) / parameters.duration
        let zeta: Double
        if parameters.bounce >= 0 {
            zeta = 1.0 - parameters.bounce
        } else {
            zeta = 1.0 / (1.0 + parameters.bounce)
        }
        self.angularFrequency = omega0
        self.stiffness = omega0 * omega0
        self.dampingRatio = zeta
        self.damping = 2.0 * zeta * omega0
    }

    /// Clamps normalized initial velocity to `[-6.0, 6.0]` and guards non-finite input.
    static func clampVelocity(_ velocity: Double) -> Double {
        guard velocity.isFinite else { return 0 }
        return min(max(velocity, -maximumInitialVelocityMagnitude), maximumInitialVelocityMagnitude)
    }

    /// Clamps settling duration to `[0.05, 2.0]` seconds.
    static func clampSettlingDuration(_ duration: TimeInterval, fallback: TimeInterval) -> TimeInterval {
        let candidate = duration.isFinite ? duration : fallback
        return min(max(candidate, minimumSettlingDuration), maximumSettlingDuration)
    }

    /// Analytical normalized displacement `f(t)` transitioning from `0` to `1`.
    func normalizedValue(at time: TimeInterval, initialVelocity: Double = 0) -> Double {
        value(at: time, from: 0, velocity: Self.clampVelocity(initialVelocity))
    }

    /// Solve towards 1 using absolute units. A quick tap may start at 1 with
    /// nonzero velocity, where a velocity relative to the travel is undefined.
    private func value(at time: TimeInterval, from start: Double, velocity v0: Double) -> Double {
        guard time.isFinite else { return 1 }
        if time <= 0 { return start }
        let gap = 1 - start
        let w0 = angularFrequency
        let zeta = dampingRatio
        let epsilon = 1e-6

        let error: Double
        if zeta < 1.0 - epsilon {
            // Underdamped
            let wd = w0 * sqrt(1.0 - zeta * zeta)
            let decay = exp(-zeta * w0 * time)
            let sinCoeff = (gap * zeta * w0 - v0) / wd
            error = decay * (gap * cos(wd * time) + sinCoeff * sin(wd * time))
        } else if abs(zeta - 1.0) <= epsilon {
            // Critically damped
            let decay = exp(-w0 * time)
            error = decay * (gap + (gap * w0 - v0) * time)
        } else {
            // Overdamped
            let s = w0 * sqrt(zeta * zeta - 1.0)
            let r1 = -zeta * w0 + s
            let r2 = -zeta * w0 - s
            let c1 = (-v0 - gap * r2) / (2.0 * s)
            let c2 = (r1 + v0) / (2.0 * s)
            error = c1 * exp(r1 * time) + c2 * exp(r2 * time)
        }

        let value = 1.0 - error
        return value.isFinite ? value : 1.0
    }

    /// Complete the untravelled part of a tap as an inward impulse while
    /// the relay is already moving. A held button simply springs back.
    func skipRebound(from scale: Double, pressedScale: Double) -> CAKeyframeAnimation {
        let remaining = max(0, min(1, scale) - pressedScale)
        // Peak of a unit-velocity damped oscillator is exp(-ζωtPeak) / ω.
        let zeta = dampingRatio
        let peakPhase: Double
        if zeta < 1 {
            peakPhase = acos(zeta) / sqrt(1 - zeta * zeta)
        } else if zeta > 1 {
            peakPhase = acosh(zeta) / sqrt(zeta * zeta - 1)
        } else {
            peakPhase = 1
        }
        let velocity = -remaining * angularFrequency * exp(zeta * peakPhase)
        let animation = CAKeyframeAnimation(keyPath: "transform.scale")
        animation.duration = coreAnimationSettlingDuration()
        let steps = max(2, Int(ceil(animation.duration * 120)))
        animation.values = (0...steps).map { index -> Double in
            if index == steps { return 1 }
            let time = animation.duration * Double(index) / Double(steps)
            return value(at: time, from: scale, velocity: velocity)
        }
        return animation
    }

    /// Builds a configured `CASpringAnimation` matching perceptual `duration` and `bounce`.
    func makeCoreAnimation(
        keyPath: String,
        fromValue: Any,
        toValue: Any,
        initialVelocity: Double = 0
    ) -> CASpringAnimation {
        let animation = CASpringAnimation(
            perceptualDuration: parameters.duration,
            bounce: parameters.bounce
        )
        animation.keyPath = keyPath
        animation.fromValue = fromValue
        animation.toValue = toValue
        animation.initialVelocity = Self.clampVelocity(initialVelocity)
        animation.duration = Self.clampSettlingDuration(
            animation.settlingDuration,
            fallback: parameters.duration
        )
        animation.isRemovedOnCompletion = true
        return animation
    }

    /// Clamped Core Animation settling duration for scheduling cleanup and 120 Hz sampling.
    func coreAnimationSettlingDuration(initialVelocity: Double = 0) -> TimeInterval {
        let animation = CASpringAnimation(
            perceptualDuration: parameters.duration,
            bounce: parameters.bounce
        )
        animation.initialVelocity = Self.clampVelocity(initialVelocity)
        return Self.clampSettlingDuration(animation.settlingDuration, fallback: parameters.duration)
    }

    /// Purely analytical settling time where the spring envelope drops below `epsilon`,
    /// clamped to `[0.05, 2.0]` seconds.
    func analyticalSettlingDuration(initialVelocity: Double = 0, epsilon: Double = 1e-3) -> TimeInterval {
        let safeEps = min(max(epsilon, 1e-6), 0.1) * 0.9
        let v0 = Self.clampVelocity(initialVelocity)
        let w0 = angularFrequency
        let zeta = dampingRatio

        let raw: Double
        if zeta < 1.0 - 1e-6 {
            let wd = w0 * sqrt(1.0 - zeta * zeta)
            let sinCoeff = (zeta * w0 - v0) / wd
            let amplitude = hypot(1.0, sinCoeff)
            raw = log(max(amplitude, 1.0) / safeEps) / (zeta * w0)
        } else if abs(zeta - 1.0) <= 1e-6 {
            // Solve e^(-w0 t) * (1 + |w0 - v0| t) <= safeEps.
            let slope = abs(w0 - v0)
            var t = log(1.0 / safeEps) / w0
            for _ in 0..<16 {
                let factor = 1.0 + slope * t
                t = log(factor / safeEps) / w0
            }
            raw = t
        } else {
            let s = w0 * sqrt(zeta * zeta - 1.0)
            let r1 = -zeta * w0 + s // slower negative root
            let r2 = -zeta * w0 - s
            let c1 = abs((-v0 - r2) / (2.0 * s))
            let c2 = abs((r1 + v0) / (2.0 * s))
            let dominant = max(c1 + c2, 1.0)
            raw = log(dominant / safeEps) / abs(r1)
        }
        return Self.clampSettlingDuration(raw, fallback: parameters.duration)
    }

    /// Returns deterministic 120 Hz normalized progress samples `[0 ... 1]`, with final sample forced to `1`.
    func sampleRelayProgress(
        sampleRate: Double = 120.0,
        initialVelocity: Double = 0
    ) -> (duration: TimeInterval, values: [Double]) {
        let duration = coreAnimationSettlingDuration(initialVelocity: initialVelocity)
        let clampedRate = max(30.0, sampleRate)
        let steps = max(2, Int((duration * clampedRate).rounded(.up)))
        var values = (0...steps).map { index -> Double in
            if index == steps { return 1.0 }
            let time = duration * Double(index) / Double(steps)
            return normalizedValue(at: time, initialVelocity: initialVelocity)
        }
        values[0] = 0.0
        values[steps] = 1.0
        return (duration, values)
    }
}

internal extension ControlSpringParameters {
    /// Reduced-motion counterpart: zero bounce with concise, gentle damping duration.
    func reducedMotionParameters() -> ControlSpringParameters {
        ControlSpringParameters(
            duration: min(max(duration, 0.12), 0.20),
            bounce: 0
        )
    }
}
