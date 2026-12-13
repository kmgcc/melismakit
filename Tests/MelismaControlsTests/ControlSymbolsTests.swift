import CoreGraphics
import XCTest
@testable import MelismaControls

final class ControlSymbolsTests: XCTestCase {
    func testPlayAndPausePathsAreNonEmptyFiniteAndInsideStage() {
        let stage = CGRect(x: 0, y: 0, width: 24, height: 24)
        let play = ControlSymbols.playPath(in: stage)
        let pause = ControlSymbols.pausePath(in: stage)

        for (label, path) in [("play", play), ("pause", pause)] {
            XCTAssertFalse(path.isEmpty, label)
            let box = path.boundingBoxOfPath
            XCTAssertFalse(box.isNull, label)
            XCTAssertTrue(box.minX >= stage.minX - 0.01, label)
            XCTAssertTrue(box.maxX <= stage.maxX + 0.01, label)
            XCTAssertTrue(box.minY >= stage.minY - 0.01, label)
            XCTAssertTrue(box.maxY <= stage.maxY + 0.01, label)
            XCTAssertGreaterThan(box.width, stage.width * 0.5, label)
            XCTAssertGreaterThan(box.height, stage.height * 0.5, label)
        }
    }

    func testSkipArrowPreviousAndNextAreHorizontallyCenteredAndSymmetric() {
        let stage = CGRect(x: 0, y: 0, width: 134, height: 134)
        let nextPath = ControlSymbols.skipArrowPath(in: stage, mirrored: false)
        let prevPath = ControlSymbols.skipArrowPath(in: stage, mirrored: true)

        XCTAssertFalse(nextPath.isEmpty)
        XCTAssertFalse(prevPath.isEmpty)

        let nextBox = nextPath.boundingBoxOfPath
        let prevBox = prevPath.boundingBoxOfPath

        XCTAssertEqual(nextBox.width, prevBox.width, accuracy: 0.05)
        XCTAssertEqual(nextBox.height, prevBox.height, accuracy: 0.05)

        // Centered on the arrow's own bounding box, eliminating previous-vs-next lopsidedness.
        XCTAssertEqual(nextBox.midX, stage.midX, accuracy: 0.25)
        XCTAssertEqual(prevBox.midX, stage.midX, accuracy: 0.25)
        XCTAssertEqual(nextBox.midY, stage.midY, accuracy: 0.1)
        XCTAssertEqual(prevBox.midY, stage.midY, accuracy: 0.1)

        // Exact mirror reflection around stage.midX.
        let reflectedMinX = stage.width - nextBox.maxX
        let reflectedMaxX = stage.width - nextBox.minX
        XCTAssertEqual(prevBox.minX, reflectedMinX, accuracy: 0.05)
        XCTAssertEqual(prevBox.maxX, reflectedMaxX, accuracy: 0.05)
    }

    func testInvalidRectReturnsSafeEmptyPath() {
        XCTAssertTrue(ControlSymbols.playPath(in: .zero).isEmpty)
        XCTAssertTrue(ControlSymbols.pausePath(in: CGRect(x: 0, y: 0, width: -10, height: 10)).isEmpty)
        XCTAssertTrue(ControlSymbols.skipArrowPath(in: CGRect(x: 0, y: 0, width: CGFloat.nan, height: 20), mirrored: false).isEmpty)
    }

    func testSkipRelayPose0AndPose1ContinuityInvariant() {
        let stageSize: CGFloat = 38
        let stageBounds = CGRect(x: 0, y: 0, width: stageSize, height: stageSize)

        for direction in SkipDirection.allCases {
            let base = ControlSymbols.skipArrowPath(in: stageBounds, mirrored: direction == .previous)
            let anchors = SkipRelayGeometry.anchors(for: direction)
            let p0 = SkipRelayGeometry.poses(progress: 0, stageSize: stageSize, direction: direction)
            let p1 = SkipRelayGeometry.poses(progress: 1, stageSize: stageSize, direction: direction)

            // At p = 0, visible arrows are gliding (index 1) and exiting (index 2).
            XCTAssertEqual(p0[0].opacity, 0, accuracy: 1e-6)
            XCTAssertEqual(p0[1].opacity, 1, accuracy: 1e-6)
            XCTAssertEqual(p0[2].opacity, 1, accuracy: 1e-6)

            // At p = 1, visible arrows are standby (index 0) and gliding (index 1).
            XCTAssertEqual(p1[0].opacity, 1, accuracy: 1e-6)
            XCTAssertEqual(p1[1].opacity, 1, accuracy: 1e-6)
            XCTAssertEqual(p1[2].opacity, 0, accuracy: 1e-6)

            // Transformed visual bounding boxes at p=0 (gliding, exiting) must match p=1 (standby, gliding).
            let p0GlidingBox = SkipRelayGeometry.transformedPath(
                basePath: base, pose: p0[1], anchorRatio: anchors[1], stageBounds: stageBounds
            ).boundingBoxOfPath
            let p0ExitingBox = SkipRelayGeometry.transformedPath(
                basePath: base, pose: p0[2], anchorRatio: anchors[2], stageBounds: stageBounds
            ).boundingBoxOfPath

            let p1StandbyBox = SkipRelayGeometry.transformedPath(
                basePath: base, pose: p1[0], anchorRatio: anchors[0], stageBounds: stageBounds
            ).boundingBoxOfPath
            let p1GlidingBox = SkipRelayGeometry.transformedPath(
                basePath: base, pose: p1[1], anchorRatio: anchors[1], stageBounds: stageBounds
            ).boundingBoxOfPath

            XCTAssertEqual(p0GlidingBox.minX, p1StandbyBox.minX, accuracy: 0.05, "\(direction) home lane mismatch")
            XCTAssertEqual(p0GlidingBox.width, p1StandbyBox.width, accuracy: 0.05, "\(direction) home width mismatch")
            XCTAssertEqual(p0ExitingBox.minX, p1GlidingBox.minX, accuracy: 0.05, "\(direction) away lane mismatch")
            XCTAssertEqual(p0ExitingBox.width, p1GlidingBox.width, accuracy: 0.05, "\(direction) away width mismatch")
        }
    }

    func testQuickTapKeepsDistinctPeaksAfterContainerRebound() throws {
        let motion = ControlMotionConfiguration.standard
        XCTAssertEqual(motion.symbolEnter, .init(duration: 0.45, bounce: 0.40))
        XCTAssertEqual(motion.skipRelease, .init(duration: 0.60, bounce: 0.40))
        XCTAssertEqual(motion.skipRelay, .init(duration: 0.48, bounce: 0.45))
        try checkPeakDelay(motion, framesAt60Hz: 8)
        let reference = ControlMotionConfiguration(
            skipRelease: .init(duration: 0.54, bounce: 0.40),
            skipRelay: .init(duration: 0.54, bounce: 0.38)
        )
        try checkPeakDelay(reference, framesAt60Hz: 5)
    }

    private func checkPeakDelay(_ motion: ControlMotionConfiguration, framesAt60Hz: Double) throws {
        let rebound = ControlSpring(parameters: motion.skipRelease)
            .skipRebound(from: 0.97, pressedScale: motion.skipPressScale)
        let scales = try XCTUnwrap(rebound.values as? [Double])
        let (duration, frames) = SkipRelayGeometry.sampleRelay(
            spring: ControlSpring(parameters: motion.skipRelay), stageSize: 46, direction: .next
        )
        let step = duration / Double(frames.count - 1)
        func peak(_ arrow: Int) throws -> Int {
            let heights = frames.indices.map { i -> Double in
                let t = Double(i) * step / rebound.duration
                let index = Int((min(1, t) * Double(scales.count - 1)).rounded())
                return scales[index] * frames[i][arrow].scale
            }
            return try XCTUnwrap(heights.indices.max { heights[$0] < heights[$1] })
        }
        let delay = try Double(peak(1) - peak(0)) * step
        XCTAssertEqual(delay, framesAt60Hz / 60, accuracy: 2.0 / 60)
    }

    func testSkipRelayReturnsBothArrowEdgesWithoutALateScalePulse() throws {
        let size: CGFloat = 46
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        for direction in SkipDirection.allCases {
            let path = ControlSymbols.skipArrowPath(in: bounds, mirrored: direction == .previous)
            let anchors = SkipRelayGeometry.anchors(for: direction)
            for parameters in [ControlMotionConfiguration.standard.skipRelay,
                               .init(duration: 0.32, bounce: 0.58),
                               .init(duration: 0.76, bounce: 0.38)] {
                let (_, frames) = SkipRelayGeometry.sampleRelay(
                    spring: ControlSpring(parameters: parameters), stageSize: size, direction: direction
                )
                let first = try XCTUnwrap(frames.indices.max { frames[$0][0].scale < frames[$1][0].scale })
                let deepest = try XCTUnwrap(frames.indices.min { frames[$0][1].scale < frames[$1][1].scale })
                XCTAssertGreaterThan(frames[first][0].scale, 1)
                XCTAssertLessThan(deepest, first)
                XCTAssertEqual(frames[deepest][1].scale, 0.97, accuracy: 0.001)
                XCTAssertTrue(frames.allSatisfy { $0[1].scale <= 1 })
                let sign: CGFloat = direction == .next ? 1 : -1
                let home = frames[0][0].x
                XCTAssertGreaterThan(sign * (frames[deepest][0].x - home), 0)
                for index in (deepest + 1)..<frames.count {
                    let previous = frames[index - 1]
                    let current = frames[index]
                    XCTAssertGreaterThanOrEqual(current[1].scale, previous[1].scale)
                    XCTAssertLessThanOrEqual(sign * (current[0].x - previous[0].x), 0)
                }
                for frame in frames where frame[0].opacity > 0.1 {
                    let boxes = (0...1).map {
                        SkipRelayGeometry.transformedPath(basePath: path, pose: frame[$0],
                            anchorRatio: anchors[$0], stageBounds: bounds).boundingBoxOfPath
                    }
                    let gap = direction == .next ? boxes[1].minX - boxes[0].maxX : boxes[0].minX - boxes[1].maxX
                    XCTAssertLessThan(abs(gap), 0.25)
                }
                XCTAssertEqual(frames.last, SkipRelayGeometry.poses(progress: 1, stageSize: size, direction: direction))
            }
        }
    }

    func testSkipRelayOvershootAndNegativeProgressSafety() {
        let stageSize: CGFloat = 46
        let stageBounds = CGRect(x: 0, y: 0, width: stageSize, height: stageSize)

        for direction in SkipDirection.allCases {
            let base = ControlSymbols.skipArrowPath(in: stageBounds, mirrored: direction == .previous)
            let anchors = SkipRelayGeometry.anchors(for: direction)

            // Overshoot p = 1.15
            let overshoot = SkipRelayGeometry.poses(progress: 1.15, stageSize: stageSize, direction: direction)
            XCTAssertEqual(overshoot[2].opacity, 0, accuracy: 1e-6)
            XCTAssertEqual(overshoot[2].scale, 0.001, accuracy: 1e-6)
            XCTAssertEqual(overshoot[0].opacity, 1, accuracy: 1e-6)

            // Verify standby tip tracks gliding back edge during overshoot.
            let standbyBox = SkipRelayGeometry.transformedPath(
                basePath: base, pose: overshoot[0], anchorRatio: anchors[0], stageBounds: stageBounds
            ).boundingBoxOfPath
            let glidingBox = SkipRelayGeometry.transformedPath(
                basePath: base, pose: overshoot[1], anchorRatio: anchors[1], stageBounds: stageBounds
            ).boundingBoxOfPath

            if direction == .next {
                XCTAssertEqual(standbyBox.maxX, glidingBox.minX, accuracy: stageSize * 0.02)
            } else {
                XCTAssertEqual(standbyBox.minX, glidingBox.maxX, accuracy: stageSize * 0.02)
            }

            // Negative progress p = -0.25 must never produce negative scale or out-of-range opacity.
            let negative = SkipRelayGeometry.poses(progress: -0.25, stageSize: stageSize, direction: direction)
            for pose in negative {
                XCTAssertGreaterThanOrEqual(pose.scale, 0.001)
                XCTAssertGreaterThanOrEqual(pose.opacity, 0)
                XCTAssertLessThanOrEqual(pose.opacity, 1)
            }
        }
    }
}
