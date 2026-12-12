import Foundation

/// The Gaussian scale mixture of a softened inverse-square point-spread
/// function. In two dimensions equal energy per log scale yields 1/r².
/// A finite emitter suppresses the smallest scales, and a finite reach caps
/// the largest scales. Integrating the cap within an octave avoids jumps as
/// the user changes reach.
struct GlowProfile {
    let sourceRadius: Double
    let reach: Double
    let pixelsPerPoint: Double

    var weights: [Float] {
        let widestSigma = reach / sqrt(2)
        var weights: [Double] = [0] // Level zero contains the unfiltered emitter.
        for level in 1...8 {
            // Effective width after the 2:1 prefilter and cubic reconstruction.
            let sigma = 0.68 * Double(1 << level) / pixelsPerPoint
            let lower = sigma / sqrt(2)
            let fraction = min(1, max(0, log2(widestSigma / lower)))
            if fraction <= 0, weights.count > 2 { break }
            let sourceRatio = sourceRadius / sigma
            weights.append(fraction * exp(-0.5 * sourceRatio * sourceRatio))
        }
        while weights.count < 3 { weights.append(0) }
        let total = weights.reduce(0, +)
        return weights.map { Float($0 / max(1e-12, total)) }
    }

    /// The continuous response approximated by the scale mixture. Reach is
    /// where the smooth tail window reaches 1/e of the inverse-square term.
    func response(at distance: Double) -> Double {
        let squared = distance * distance
        return exp(-squared / (reach * reach)) / (sourceRadius * sourceRadius + squared)
    }
}
