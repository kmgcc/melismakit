import Foundation
import QuartzCore

/// Sample a layer only when a new command arrives. Core Animation owns every intervening frame.
@MainActor
internal enum ControlSymbolMotion {
    enum Channel: Equatable {
        case scale, opacity

        var key: String { self == .scale ? "symbol.scale" : "symbol.opacity" }
        var path: String { self == .scale ? "transform.scale" : "opacity" }

        func value(of layer: CALayer) -> Double {
            self == .scale ? Double(layer.transform.m11) : Double(layer.opacity)
        }

        func bounded(_ value: Double) -> Double {
            self == .scale ? max(0.001, value) : min(1, max(0, value))
        }
    }

    struct Sample {
        var value: Double
        var velocity: Double = 0   // property units per layer-local second
        var isMoving = false
    }

    /// During the backwards-filled delay or before the first transaction reaches the render
    /// server there may not be a presentation layer. The animation's explicit local start
    /// time still determines the visible pose; the model layer already holds the *end* pose.
    static func sample(_ channel: Channel, on layer: CALayer, at time: CFTimeInterval) -> Sample {
        guard let animation = layer.animation(forKey: channel.key) as? CASpringAnimation,
              let from = (animation.fromValue as? NSNumber)?.doubleValue,
              let to = (animation.toValue as? NSNumber)?.doubleValue else {
            return Sample(value: channel.bounded(channel.value(of: layer)))
        }
        let elapsed = time - animation.beginTime
        if elapsed <= 0 { return Sample(value: from, isMoving: true) }
        if elapsed >= animation.duration { return Sample(value: to) }

        // Solve the same oscillator as the installed CASpringAnimation, with its actual
        // mass, damping and stiffness (not an estimate from perceptual duration).
        let gamma = Double(animation.damping / (2 * animation.mass))
        let omega2 = Double(animation.stiffness / animation.mass)
        let d = from - to
        let v = Double(animation.initialVelocity) * (to - from)
        let z = omega2 - gamma * gamma
        let x, dx: Double
        if abs(z) < 1e-7 * max(1, omega2) {
            let b = v + gamma * d
            let decay = exp(-gamma * elapsed)
            x = decay * (d + b * elapsed)
            dx = decay * b - gamma * x
        } else if z > 0 {
            let w = sqrt(z)
            let b = (v + gamma * d) / w
            let phase = w * elapsed
            let decay = exp(-gamma * elapsed)
            x = decay * (d * cos(phase) + b * sin(phase))
            dx = decay * w * (-d * sin(phase) + b * cos(phase)) - gamma * x
        } else {
            let w = sqrt(-z)
            let r1 = -gamma + w, r2 = -gamma - w
            let a = (v - r2 * d) / (r1 - r2)
            let first = a * exp(r1 * elapsed), second = (d - a) * exp(r2 * elapsed)
            x = first + second
            dx = first * r1 + second * r2
        }
        let raw = layer.presentation().map { channel.value(of: $0) } ?? (to + x)
        let value = channel.bounded(raw)
        return Sample(value: value, velocity: raw == value && dx.isFinite ? dx : 0, isMoving: true)
    }

    @discardableResult
    static func animate(
        _ channel: Channel, on layer: CALayer, from sample: Sample, to end: Double,
        spring: ControlSpring, at time: CFTimeInterval, delay: TimeInterval = 0
    ) -> TimeInterval {
        let distance = end - sample.value
        let velocity = abs(distance) > 1e-6 ? sample.velocity / distance : 0
        let animation = spring.makeCoreAnimation(
            keyPath: channel.path, fromValue: sample.value, toValue: end, initialVelocity: velocity
        )
        animation.beginTime = time + delay
        if delay > 0 { animation.fillMode = .backwards }
        layer.add(animation, forKey: channel.key)
        return delay + animation.duration
    }
}
