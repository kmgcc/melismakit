import Foundation

/// Closed-form position and derivative for both precomputed relay frames and interrupted
/// Core Animation springs. Velocities here are in absolute property units per second.
internal struct ControlSpringSample: Equatable, Sendable {
    let value: Double
    let velocity: Double

    static func at(_ time: TimeInterval, from: Double, to: Double, velocity: Double,
                   frequencySquared: Double, halfDamping gamma: Double) -> Self {
        guard time.isFinite, frequencySquared.isFinite, frequencySquared > 0,
              gamma.isFinite, gamma >= 0 else { return Self(value: to, velocity: 0) }
        guard time > 0 else { return Self(value: from, velocity: velocity) }
        let d = from - to
        let z = frequencySquared - gamma * gamma
        let x, dx: Double
        if abs(z) < 1e-7 * max(1, frequencySquared) {
            let b = velocity + gamma * d
            let decay = exp(-gamma * time)
            x = decay * (d + b * time)
            dx = decay * b - gamma * x
        } else if z > 0 {
            let w = sqrt(z)
            let b = (velocity + gamma * d) / w
            let phase = w * time
            let cosine = cos(phase), sine = sin(phase), decay = exp(-gamma * time)
            x = decay * (d * cosine + b * sine)
            dx = decay * w * (-d * sine + b * cosine) - gamma * x
        } else {
            let w = sqrt(-z)
            let r1 = -gamma + w, r2 = -gamma - w
            let a = (velocity - r2 * d) / (r1 - r2)
            let first = a * exp(r1 * time), second = (d - a) * exp(r2 * time)
            x = first + second
            dx = first * r1 + second * r2
        }
        let result = to + x
        return Self(value: result.isFinite ? result : to, velocity: dx.isFinite ? dx : 0)
    }
}
