import CoreGraphics
import Foundation

/// Pure CoreGraphics vector outlines for Play, Pause, and Skip transport symbols.
///
/// All paths use a top-left origin (`y` increases downward) so macOS (`isFlipped = true`)
/// and iOS share identical geometry without coordinate-flipping workarounds.
internal enum ControlSymbols {
    private static func mapPoint(
        _ x: CGFloat,
        _ y: CGFloat,
        in rect: CGRect,
        viewBox: CGFloat
    ) -> CGPoint {
        let scale = min(rect.width, rect.height) / viewBox
        let dx = rect.midX - (viewBox / 2) * scale
        let dy = rect.midY - (viewBox / 2) * scale
        return CGPoint(x: dx + x * scale, y: dy + y * scale)
    }

    private static func isValidRect(_ rect: CGRect) -> Bool {
        !rect.isNull &&
        !rect.isInfinite &&
        rect.size.width.isFinite &&
        rect.size.height.isFinite &&
        rect.size.width > 0 &&
        rect.size.height > 0 &&
        rect.origin.x.isFinite &&
        rect.origin.y.isFinite
    }

    /// Solid play triangle with rounded leading edge and corners (`38 x 38` viewBox).
    static func playPath(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        guard isValidRect(rect) else { return path }

        let vb: CGFloat = 38
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            mapPoint(x, y, in: rect, viewBox: vb)
        }

        path.move(to: pt(5.80762, 32.4896))
        path.addLine(to: pt(5.80762, 5.4925))
        path.addCurve(to: pt(6.75391, 2.82063), control1: pt(5.80762, 4.305), control2: pt(6.12305, 3.41438))
        path.addCurve(to: pt(9.01758, 1.93), control1: pt(7.38477, 2.22688), control2: pt(8.13932, 1.93))
        path.addCurve(to: pt(11.2812, 2.56086), control1: pt(9.78451, 1.93), control2: pt(10.5391, 2.14029))
        path.addLine(to: pt(33.7324, 15.6605))
        path.addCurve(to: pt(35.6436, 17.1634), control1: pt(34.5859, 16.1553), control2: pt(35.223, 16.6562))
        path.addCurve(to: pt(36.2744, 19.0003), control1: pt(36.0641, 17.6582), control2: pt(36.2744, 18.2705))
        path.addCurve(to: pt(35.6436, 20.8372), control1: pt(36.2744, 19.7054), control2: pt(36.0641, 20.3177))
        path.addCurve(to: pt(33.7324, 22.3216), control1: pt(35.223, 21.3444), control2: pt(34.5859, 21.8392))
        path.addLine(to: pt(11.2812, 35.4212))
        path.addCurve(to: pt(9.01758, 36.0706), control1: pt(10.5391, 35.8542), control2: pt(9.78451, 36.0706))
        path.addCurve(to: pt(6.75391, 35.1614), control1: pt(8.13932, 36.0706), control2: pt(7.38477, 35.7676))
        path.addCurve(to: pt(5.80762, 32.4896), control1: pt(6.12305, 34.5677), control2: pt(5.80762, 33.6771))
        path.closeSubpath()
        return path
    }

    /// Solid pause bars as two rounded vertical capsules (`38 x 38` viewBox).
    static func pausePath(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        guard isValidRect(rect) else { return path }

        let vb: CGFloat = 38
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            mapPoint(x, y, in: rect, viewBox: vb)
        }

        // Left bar
        path.move(to: pt(8.46953, 37))
        path.addCurve(to: pt(6.03359, 36.1814), control1: pt(7.37801, 37), control2: pt(6.56603, 36.7271))
        path.addCurve(to: pt(5.25488, 33.7854), control1: pt(5.51445, 35.6489), control2: pt(5.25488, 34.8502))
        path.addLine(to: pt(5.25488, 4.21464))
        path.addCurve(to: pt(6.05355, 1.81864), control1: pt(5.25488, 3.14975), control2: pt(5.52111, 2.35108))
        path.addCurve(to: pt(8.46953, 1), control1: pt(6.59931, 1.27288), control2: pt(7.40463, 1))
        path.addLine(to: pt(13.3813, 1))
        path.addCurve(to: pt(15.7574, 1.81864), control1: pt(14.4329, 1), control2: pt(15.2249, 1.27288))
        path.addCurve(to: pt(16.576, 4.21464), control1: pt(16.3031, 2.35108), control2: pt(16.576, 3.14975))
        path.addLine(to: pt(16.576, 33.7854))
        path.addCurve(to: pt(15.7574, 36.1814), control1: pt(16.576, 34.8502), control2: pt(16.3031, 35.6489))
        path.addCurve(to: pt(13.3813, 37), control1: pt(15.2249, 36.7271), control2: pt(14.4329, 37))
        path.addLine(to: pt(8.46953, 37))
        path.closeSubpath()

        // Right bar
        path.move(to: pt(24.6426, 37))
        path.addCurve(to: pt(22.2266, 36.1814), control1: pt(23.5644, 37), control2: pt(22.759, 36.7271))
        path.addCurve(to: pt(21.4279, 33.7854), control1: pt(21.6942, 35.6489), control2: pt(21.4279, 34.8502))
        path.addLine(to: pt(21.4279, 4.21464))
        path.addCurve(to: pt(22.2266, 1.81864), control1: pt(21.4279, 3.14975), control2: pt(21.6942, 2.35108))
        path.addCurve(to: pt(24.6426, 1), control1: pt(22.7724, 1.27288), control2: pt(23.5777, 1))
        path.addLine(to: pt(29.5544, 1))
        path.addCurve(to: pt(31.9504, 1.81864), control1: pt(30.6193, 1), control2: pt(31.4179, 1.27288))
        path.addCurve(to: pt(32.7491, 4.21464), control1: pt(32.4828, 2.35108), control2: pt(32.7491, 3.14975))
        path.addLine(to: pt(32.7491, 33.7854))
        path.addCurve(to: pt(31.9504, 36.1814), control1: pt(32.7491, 34.8502), control2: pt(32.4828, 35.6489))
        path.addCurve(to: pt(29.5544, 37), control1: pt(31.4179, 36.7271), control2: pt(30.6193, 37))
        path.addLine(to: pt(24.6426, 37))
        path.closeSubpath()

        return path
    }

    /// Single skip arrow centered on its own bounding box inside a `134 x 134` viewBox.
    ///
    /// Centering on the arrow's own bounding-box midpoint (`48.785` / mirrored `85.215`)
    /// rather than the raw viewBox center (`67`) ensures symmetrical left/right visual
    /// alignment for both `.previous` and `.next`.
    static func skipArrowPath(in rect: CGRect, mirrored: Bool) -> CGPath {
        let path = CGMutablePath()
        guard isValidRect(rect) else { return path }

        let viewBox: CGFloat = 134
        let scale = min(rect.width, rect.height) / viewBox
        let bboxCenterX: CGFloat = mirrored ? (viewBox - 48.785) : 48.785

        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let screenX = mirrored ? (viewBox - x) : x
            return CGPoint(
                x: rect.midX + (screenX - bboxCenterX) * scale,
                y: rect.midY + (y - 67) * scale
            )
        }

        path.move(to: pt(62, 60.0717))
        path.addCurve(to: pt(68.5677, 64.9662), control1: pt(65.938, 62.3453), control2: pt(67.9069, 63.4821))
        path.addCurve(to: pt(68.5677, 69.0336), control1: pt(69.1441, 66.2608), control2: pt(69.1441, 67.7391))
        path.addCurve(to: pt(62, 73.9281), control1: pt(67.9069, 70.5177), control2: pt(65.938, 71.6545))
        path.addLine(to: pt(41, 86.0525))
        path.addCurve(to: pt(33.4774, 89.293), control1: pt(37.062, 88.326), control2: pt(35.0931, 89.4628))
        path.addCurve(to: pt(29.9549, 87.2593), control1: pt(32.0681, 89.1449), control2: pt(30.7878, 88.4057))
        path.addCurve(to: pt(29, 79.1243), control1: pt(29, 85.945), control2: pt(29, 83.6714))
        path.addLine(to: pt(29, 54.8755))
        path.addCurve(to: pt(29.9549, 46.7405), control1: pt(29, 50.3284), control2: pt(29, 48.0548))
        path.addCurve(to: pt(33.4774, 44.7068), control1: pt(30.7878, 45.5941), control2: pt(32.0681, 44.8549))
        path.addCurve(to: pt(41, 47.9473), control1: pt(35.0931, 44.537), control2: pt(37.062, 45.6738))
        path.addLine(to: pt(62, 60.0717))
        path.closeSubpath()

        return path
    }
}

/// Pose of a single arrow in the three-arrow skip relay.
internal struct SkipArrowPose: Equatable, Sendable {
    let x: CGFloat
    let scale: CGFloat
    let opacity: CGFloat
}

/// Deterministic geometry for the three-arrow skip relay choreography.
internal enum SkipRelayGeometry {
    static let laneRatio: CGFloat = 40.0 / 134.0
    static let backAnchorRatio: CGFloat = 0.35236
    static let centerAnchorRatio: CGFloat = 0.5
    static let tipAnchorRatio: CGFloat = 0.64764

    /// Scaling anchor ratios along the stage width for `[standby, gliding, exiting]`.
    static func anchors(for direction: SkipDirection) -> [CGFloat] {
        let isNext = direction == .next
        return [
            isNext ? backAnchorRatio : tipAnchorRatio,
            centerAnchorRatio,
            isNext ? tipAnchorRatio : backAnchorRatio
        ]
    }

    /// Ease the pair inward while the new arrow grows, then let both edges
    /// return together. Zero velocity at either end avoids a second pop.
    static func sampleRelay(
        spring: ControlSpring, stageSize: CGFloat, direction: SkipDirection
    ) -> (duration: TimeInterval, frames: [[SkipArrowPose]]) {
        let (duration, samples) = spring.sampleRelayProgress()
        let step = duration / Double(samples.count - 1)
        let recovery = min(duration, spring.parameters.duration * 0.8)
        let frames = samples.enumerated().map { index, progress in
            let phase = min(1, Double(index) * step / recovery)
            let envelope = 4 * phase * (1 - phase)
            return poses(progress: CGFloat(progress),
                         compression: CGFloat(0.03 * envelope * envelope),
                         stageSize: stageSize, direction: direction)
        }
        return (duration, frames)
    }

    // A smooth onset at the lane boundary avoids a velocity jump at progress 1.
    private static func overshootReduction(_ progress: CGFloat) -> CGFloat {
        let excess = max(0, progress - 1)
        return 0.45 * excess * (excess / (excess + 0.03))
    }

    /// Computes `[standby, gliding, exiting]` poses for normalized progress `p`.
    ///
    /// At `p == 0` and `p == 1`, the two visible arrows occupy identical positions
    /// and scales (with rotated roles), ensuring seamless back-to-back relays.
    static func poses(
        progress rawProgress: CGFloat,
        compression: CGFloat = 0,
        stageSize: CGFloat,
        direction: SkipDirection
    ) -> [SkipArrowPose] {
        let p = rawProgress.isFinite ? rawProgress : 1
        let size = stageSize.isFinite ? max(0, stageSize) : 0
        let lane = size * laneRatio
        let isNext = direction == .next
        let home: CGFloat = isNext ? -lane / 2 : lane / 2
        let away = -home
        let back: CGFloat = isNext ? backAnchorRatio : tipAnchorRatio
        let tip: CGFloat = isNext ? tipAnchorRatio : backAnchorRatio
        // Shrink the leading arrow towards its tip. The cubic tail keeps it
        // visible during the handoff without crossing the advancing arrow.
        let remaining = min(1, max(0, 1 - p))
        let exitScale = remaining * remaining * remaining

        let growth = p - overshootReduction(p)
        // The incoming back edge moves inward by exactly the width lost by
        // the gliding arrow. Carry this displacement through their shared seam.
        let inset = (away - home) * compression
        let glidingScale = 1 - compression
        let seamShift = (centerAnchorRatio - back) * size * (glidingScale - 1)
        let standby = SkipArrowPose(
            x: back * size + home + inset,
            scale: max(0.001, growth),
            opacity: min(1, max(0, p * 3))
        )
        let gliding = SkipArrowPose(
            x: size / 2 + home + inset + growth * (away - home) + seamShift,
            scale: glidingScale,
            opacity: 1
        )
        let exiting = SkipArrowPose(
            x: tip * size + away,
            scale: max(0.001, exitScale),
            opacity: exitScale
        )
        return [standby, gliding, exiting]
    }

    /// Transforms a centered `basePath` around its role anchor into the target `pose`.
    static func transformedPath(
        basePath: CGPath,
        pose: SkipArrowPose,
        anchorRatio: CGFloat,
        stageBounds: CGRect
    ) -> CGPath {
        guard stageBounds.width.isFinite, stageBounds.height.isFinite,
              stageBounds.width > 0, stageBounds.height > 0,
              pose.x.isFinite, pose.scale.isFinite else {
            return basePath
        }
        let originX = anchorRatio * stageBounds.width
        let midY = stageBounds.midY
        let safeScale = max(0.001, pose.scale)
        var transform = CGAffineTransform(translationX: pose.x, y: midY)
            .scaledBy(x: safeScale, y: safeScale)
            .translatedBy(x: -originX, y: -midY)
        return basePath.copy(using: &transform) ?? basePath
    }
}
