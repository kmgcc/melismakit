import XCTest
@testable import MelismaControls

final class ControlSpringSampleTests: XCTestCase {
    func testRetargetPreservesValueAndVelocityAcrossDampingRegimes() {
        for damping in [5.0, 10.0, 20.0] {
            func motion(_ time: Double) -> ControlSpringSample {
                ControlSpringSample.at(time, from: 0.95, to: 0.05, velocity: -0.4,
                                       frequencySquared: 100, halfDamping: damping)
            }
            let t = 0.17, delta = 1e-6, mid = motion(t)
            XCTAssertGreaterThan(mid.value, 0.05)
            XCTAssertLessThan(mid.value, 0.95)
            let derivative = (motion(t + delta).value - motion(t - delta).value) / (2 * delta)
            XCTAssertEqual(derivative, mid.velocity, accuracy: 0.00001)
            let reversed = ControlSpringSample.at(0, from: mid.value, to: 1, velocity: mid.velocity,
                                                  frequencySquared: 225, halfDamping: 11)
            XCTAssertEqual(reversed, mid)
            XCTAssertEqual(motion(25).value, 0.05, accuracy: 0.00001)
        }
    }
}
