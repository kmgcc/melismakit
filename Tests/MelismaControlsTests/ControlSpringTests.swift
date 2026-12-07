import QuartzCore
import XCTest
@testable import MelismaControls

final class ControlSpringTests: XCTestCase {
    func testParameterClampingAndCodable() throws {
        let clampedLow = ControlSpringParameters(duration: -5, bounce: -10)
        XCTAssertEqual(clampedLow.duration, 0.05, accuracy: 1e-9)
        XCTAssertEqual(clampedLow.bounce, -0.5, accuracy: 1e-9)

        let clampedHigh = ControlSpringParameters(duration: 99, bounce: 5)
        XCTAssertEqual(clampedHigh.duration, 2.0, accuracy: 1e-9)
        XCTAssertEqual(clampedHigh.bounce, 0.6, accuracy: 1e-9)

        var nonFinite = ControlSpringParameters(duration: .nan, bounce: .infinity)
        XCTAssertTrue(nonFinite.duration.isFinite)
        XCTAssertTrue(nonFinite.bounce.isFinite)
        XCTAssertEqual(nonFinite.duration, 0.3, accuracy: 1e-9)
        XCTAssertEqual(nonFinite.bounce, 0.0, accuracy: 1e-9)

        nonFinite.duration = .infinity
        nonFinite.bounce = -.nan
        XCTAssertEqual(nonFinite.duration, 0.3, accuracy: 1e-9)
        XCTAssertEqual(nonFinite.bounce, 0.0, accuracy: 1e-9)

        let json = Data(#"{"duration": 100.0, "bounce": 0.99}"#.utf8)
        let decoded = try JSONDecoder().decode(ControlSpringParameters.self, from: json)
        XCTAssertEqual(decoded.duration, 2.0, accuracy: 1e-9)
        XCTAssertEqual(decoded.bounce, 0.6, accuracy: 1e-9)
    }

    func testAnalyticalSpringBoundaryAndConvergenceAcrossAllThreeRegimes() {
        let cases: [(name: String, params: ControlSpringParameters, expectOvershoot: Bool)] = [
            ("underdamped", ControlSpringParameters(duration: 0.38, bounce: 0.32), true),
            ("criticallyDamped", ControlSpringParameters(duration: 0.30, bounce: 0.0), false),
            ("overdamped", ControlSpringParameters(duration: 0.25, bounce: -0.35), false)
        ]

        for testCase in cases {
            let spring = ControlSpring(parameters: testCase.params)
            XCTAssertEqual(spring.normalizedValue(at: 0), 0.0, accuracy: 1e-12, testCase.name)
            XCTAssertEqual(spring.normalizedValue(at: -0.1), 0.0, accuracy: 1e-12, testCase.name)

            let settling = spring.analyticalSettlingDuration()
            let finalValue = spring.normalizedValue(at: settling)
            XCTAssertLessThan(abs(finalValue - 1.0), 1e-3, "\(testCase.name) did not converge at t=\(settling): \(finalValue)")

            let maxSample = (0...200)
                .map { spring.normalizedValue(at: settling * Double($0) / 200.0) }
                .max() ?? 0
            if testCase.expectOvershoot {
                XCTAssertGreaterThan(maxSample, 1.0, "\(testCase.name) should overshoot slightly")
            } else {
                XCTAssertLessThanOrEqual(maxSample, 1.0 + 1e-9, "\(testCase.name) should not overshoot")
            }
        }
    }

    func testDeterminismAndInitialVelocityClamping() {
        let spring = ControlSpring(parameters: ControlSpringParameters(duration: 0.4, bounce: 0.28))

        let run1 = (0...40).map { spring.normalizedValue(at: Double($0) * 0.02, initialVelocity: 2.0) }
        let run2 = (0...40).map { spring.normalizedValue(at: Double($0) * 0.02, initialVelocity: 2.0) }
        XCTAssertEqual(run1, run2)

        XCTAssertEqual(ControlSpring.clampVelocity(50), 6.0)
        XCTAssertEqual(ControlSpring.clampVelocity(-50), -6.0)
        XCTAssertEqual(ControlSpring.clampVelocity(.nan), 0.0)
        XCTAssertEqual(ControlSpring.clampVelocity(.infinity), 0.0)

        let vClamped = spring.normalizedValue(at: 0.1, initialVelocity: 6.0)
        let vHuge = spring.normalizedValue(at: 0.1, initialVelocity: 10_000.0)
        XCTAssertEqual(vClamped, vHuge, accuracy: 1e-12)
    }

    func testCoreAnimationSettlingDurationConsistency() {
        let params = ControlSpringParameters(duration: 0.54, bounce: 0.32)
        let spring = ControlSpring(parameters: params)
        let caAnim = CASpringAnimation(perceptualDuration: params.duration, bounce: params.bounce)
        caAnim.initialVelocity = 6.0

        let built = spring.makeCoreAnimation(
            keyPath: "transform.scale",
            fromValue: 0.68,
            toValue: 1.0,
            initialVelocity: 100
        )
        XCTAssertEqual(built.initialVelocity, 6.0, accuracy: 1e-9)
        XCTAssertEqual(built.duration, min(max(caAnim.settlingDuration, 0.05), 2.0), accuracy: 1e-6)
        XCTAssertTrue(built.isRemovedOnCompletion)

        let analytical = spring.analyticalSettlingDuration()
        XCTAssertEqual(analytical, spring.coreAnimationSettlingDuration(), accuracy: 0.25)
    }

    func testRelay120HzSamplingBoundedAndExactEndpoints() {
        let spring = ControlSpring(parameters: ControlMotionConfiguration.standard.skipRelay)
        let (duration, values) = spring.sampleRelayProgress(sampleRate: 120.0)

        XCTAssertGreaterThanOrEqual(duration, 0.05)
        XCTAssertLessThanOrEqual(duration, 2.0)
        XCTAssertLessThanOrEqual(values.count, 241)
        XCTAssertGreaterThanOrEqual(values.count, 3)
        XCTAssertEqual(values.first, 0.0)
        XCTAssertEqual(values.last, 1.0)
        XCTAssertTrue(values.allSatisfy(\.isFinite))
    }

    func testReducedMotionSpringHasZeroBounce() {
        let bouncy = ControlSpringParameters(duration: 0.54, bounce: 0.4)
        let reduced = bouncy.reducedMotionParameters()
        XCTAssertEqual(reduced.bounce, 0.0, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(reduced.duration, 0.12)
        XCTAssertLessThanOrEqual(reduced.duration, 0.20)
    }
}
