import CoreGraphics
import Foundation

/// Per-button relay keyframes (at most one bounded set, no display link). Express all three
/// poses at a common anchor so consecutive relays can rotate arrow roles without teleporting.
internal struct SkipRelayTransition {
    let startedAt: TimeInterval
    let duration: TimeInterval
    let frames: [[SkipArrowPose]]

    private static let roleOrders = [[0, 1, 2], [1, 2, 0], [2, 0, 1], [0, 2, 1], [2, 1, 0], [1, 0, 2]]

    init(spring: ControlSpring, size: CGFloat, direction: SkipDirection,
         at time: TimeInterval, interrupting live: [SkipArrowPose]?) {
        let (duration, source) = SkipRelayGeometry.sampleRelay(spring: spring, stageSize: size, direction: direction)
        self.startedAt = time
        self.duration = duration
        let anchors = SkipRelayGeometry.anchors(for: direction)
        func centered(_ poses: [SkipArrowPose]) -> [SkipArrowPose] {
            poses.enumerated().map { i, p in
                SkipArrowPose(x: p.x + (0.5 - anchors[i]) * size * p.scale, scale: p.scale, opacity: p.opacity)
            }
        }
        guard let live, live.count == 3 else {
            self.frames = source.map(centered)
            return
        }
        let first = centered(source[0])
        func cost(_ order: [Int]) -> CGFloat {
            var total: CGFloat = 0
            for i in 0..<3 {
                let a = live[i], b = first[order[i]]
                let dx = (a.x - b.x) / max(1, size)
                let ds = a.scale - b.scale, da = a.opacity - b.opacity
                total += dx * dx * min(a.opacity, b.opacity) + ds * ds + da * da
            }
            return total
        }
        let order = Self.roleOrders.min { cost($0) < cost($1) } ?? [0, 1, 2]
        let bridge = min(0.065, duration / 3)
        self.frames = source.enumerated().map { index, poses in
            if index == 0 { return live }
            let t = min(1, duration * Double(index) / Double(source.count - 1) / bridge)
            let residual = CGFloat(1 - t * t * (3 - 2 * t))
            let target = centered(poses)
            return (0..<3).map { i in
                let role = order[i]
                let a = live[i], b = first[role], p = target[role]
                return SkipArrowPose(x: p.x + (a.x - b.x) * residual,
                                     scale: max(0.001, p.scale + (a.scale - b.scale) * residual),
                                     opacity: min(1, max(0, p.opacity + (a.opacity - b.opacity) * residual)))
            }
        }
    }

    /// CA linearly interpolates the translated/scaled paths and opacity at uniform key times.
    func sample(at time: TimeInterval) -> [SkipArrowPose]? {
        let t = max(0, time - startedAt)
        guard t < duration else { return nil }
        let index = min(Double(frames.count - 1), t / duration * Double(frames.count - 1))
        let i = Int(index), j = min(i + 1, frames.count - 1), f = CGFloat(index - Double(i))
        return zip(frames[i], frames[j]).map { a, b in
            SkipArrowPose(x: a.x + (b.x - a.x) * f, scale: a.scale + (b.scale - a.scale) * f,
                          opacity: a.opacity + (b.opacity - a.opacity) * f)
        }
    }
}
