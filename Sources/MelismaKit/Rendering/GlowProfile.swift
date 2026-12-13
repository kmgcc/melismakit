import Foundation

/// Radial point response before exposure and backdrop compensation.
struct GlowProfile: Equatable {
    let sourceRadius: Double
    let reach: Double
    let pixelsPerPoint: Double
    var transition: Double = 2
    var falloff: Double = 2

    func response(at distance: Double) -> Double {
        guard reach > 0 else { return 0 }
        let r = abs(distance)
        let tail = r / reach
        return pow(1 + pow(r / sourceRadius, transition), -falloff / transition) * exp(-tail * tail)
    }

    /// Fit the entire curve to positive Gaussian kernels. Each octave has
    /// unit area, so normalizing the fit keeps total exposure independent
    /// of its shape. Level zero is the unfiltered emission texture.
    var weights: [Float] {
        guard reach > 0 else { return [0, 0, 0] }
        // Fade the last basis in continuously as reach grows. An abrupt
        // change of basis would alter the whole fit while dragging the slider.
        let widest = max(1, log2(reach * pixelsPerPoint / (0.9 * sqrt(2))))
        let top = min(8, max(2, Int(ceil(widest))))
        let count = 64
        // Sample logarithmically and fit relative error so faint tails matter.
        let radii = (0..<count).map { expm1(log1p(1.5 * reach) * Double($0) / Double(count - 1)) }
        // A fixed intensity floor creates an artificial plateau. The wide
        // kernels integrate it over a large area and steal most of the light
        // from narrow profiles. The sampled interval ends at 1.5 × reach,
        // so the response stays positive throughout the supported range.
        let target = radii.map { response(at: $0) }
        var kernels = [[Double]]()
        for level in 1...top {
            // Approximate RMS width of the reduction + cubic reconstruction.
            let sigma = 0.9 * Double(1 << level) / pixelsPerPoint
            let variance = sigma * sigma
            kernels.append(radii.indices.map { i in
                exp(-0.5 * radii[i] * radii[i] / variance) / (variance * target[i])
            })
        }

        // Non-negative least squares by coordinate descent. The renderer
        // caches the result until the curve or drawing density changes.
        let dotProducts = kernels.map { $0.reduce(0, +) }
        let norms = kernels.map { row in row.reduce(0) { $0 + $1 * $1 } }
        var residual = Array(repeating: 1.0, count: count)
        var energy = Array(repeating: 0.0, count: top)
        let fraction = min(1, widest - Double(top - 1))
        let cap = fraction * fraction * (3 - 2 * fraction)
        for _ in 0..<32 {
            for j in kernels.indices {
                var dot = 0.0
                for i in radii.indices { dot += residual[i] * kernels[j][i] }
                var change = max(-energy[j], dot / norms[j])
                if j == top - 1 { change = min(change, cap * dotProducts[j] / norms[j] - energy[j]) }
                energy[j] += change
                for i in radii.indices { residual[i] -= change * kernels[j][i] }
            }
        }
        let total = energy.reduce(0, +)
        guard total.isFinite, total > 0 else { return [0, 0, 0] }
        return [0] + energy.map { Float($0 / total) }
    }
}


extension LyricsConfiguration {
    /// Target intensity at a distance in points from a single emitter,
    /// before kernel normalization, glyph coverage and backdrop compensation.
    public func glowIntensity(atDistance distance: Double) -> Double {
        let profile = GlowProfile(sourceRadius: resolvedGlowSourceRadius, reach: resolvedGlowReach,
                                  pixelsPerPoint: 1, transition: resolvedGlowTransition, falloff: resolvedGlowFalloff)
        return resolvedGlowExposure * profile.response(at: distance)
    }
}
