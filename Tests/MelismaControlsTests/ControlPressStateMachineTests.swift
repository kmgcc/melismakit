import CoreGraphics
import XCTest
@testable import MelismaControls

final class ControlPressStateMachineTests: XCTestCase {
    private let bounds = CGRect(x: 0, y: 0, width: 36, height: 36)
    private let slop: CGFloat = 8

    func testNormalPressAndReleaseCommitsAction() {
        var sm = ControlPressStateMachine()
        XCTAssertEqual(sm.phase, .idle)

        XCTAssertEqual(sm.pointerDown(at: CGPoint(x: 18, y: 18), in: bounds, isEnabled: true), .beginPress)
        XCTAssertEqual(sm.phase, .pressing)

        XCTAssertEqual(sm.pointerMoved(to: CGPoint(x: 20, y: 20), in: bounds, hitSlop: slop), .none)
        XCTAssertEqual(sm.phase, .pressing)

        XCTAssertEqual(sm.pointerUp(at: CGPoint(x: 20, y: 20), in: bounds, hitSlop: slop, isEnabled: true), .commitAction)
        XCTAssertEqual(sm.phase, .idle)
    }

    func testPointerDownOutsideOrDisabledIsIgnored() {
        var sm = ControlPressStateMachine()
        XCTAssertEqual(sm.pointerDown(at: CGPoint(x: -1, y: 18), in: bounds, isEnabled: true), .none)
        XCTAssertEqual(sm.phase, .idle)

        XCTAssertEqual(sm.pointerDown(at: CGPoint(x: 18, y: 18), in: bounds, isEnabled: false), .none)
        XCTAssertEqual(sm.phase, .idle)
    }

    func testEightPointSlopBoundaryAndOneWayCancel() {
        var sm = ControlPressStateMachine()
        XCTAssertEqual(sm.pointerDown(at: CGPoint(x: 18, y: 18), in: bounds, isEnabled: true), .beginPress)

        // Exactly 8pt outside on all four edges stays pressing.
        XCTAssertEqual(sm.pointerMoved(to: CGPoint(x: -8, y: 18), in: bounds, hitSlop: slop), .none)
        XCTAssertEqual(sm.pointerMoved(to: CGPoint(x: 44, y: 18), in: bounds, hitSlop: slop), .none)
        XCTAssertEqual(sm.pointerMoved(to: CGPoint(x: 18, y: -8), in: bounds, hitSlop: slop), .none)
        XCTAssertEqual(sm.pointerMoved(to: CGPoint(x: 18, y: 44), in: bounds, hitSlop: slop), .none)
        XCTAssertEqual(sm.phase, .pressing)

        // > 8pt cancels immediately.
        XCTAssertEqual(sm.pointerMoved(to: CGPoint(x: 44.1, y: 18), in: bounds, hitSlop: slop), .cancelPress)
        XCTAssertEqual(sm.phase, .cancelledOutOfBounds)

        // Dragging back inside does NOT restore pressing, and pointerUp does NOT commit.
        XCTAssertEqual(sm.pointerMoved(to: CGPoint(x: 18, y: 18), in: bounds, hitSlop: slop), .none)
        XCTAssertEqual(sm.phase, .cancelledOutOfBounds)
        XCTAssertEqual(sm.pointerUp(at: CGPoint(x: 18, y: 18), in: bounds, hitSlop: slop, isEnabled: true), .none)
        XCTAssertEqual(sm.phase, .idle)
    }

    func testPointerUpOutsideSlopCancelsWithoutCommit() {
        var sm = ControlPressStateMachine()
        XCTAssertEqual(sm.pointerDown(at: CGPoint(x: 18, y: 18), in: bounds, isEnabled: true), .beginPress)
        XCTAssertEqual(sm.pointerUp(at: CGPoint(x: 60, y: 18), in: bounds, hitSlop: slop, isEnabled: true), .cancelPress)
        XCTAssertEqual(sm.phase, .idle)
    }

    func testSystemCancelAndDisabledUpNeverCommit() {
        var sm = ControlPressStateMachine()
        _ = sm.pointerDown(at: CGPoint(x: 18, y: 18), in: bounds, isEnabled: true)
        XCTAssertEqual(sm.cancel(), .cancelPress)
        XCTAssertEqual(sm.phase, .idle)
        XCTAssertEqual(sm.cancel(), .none)

        _ = sm.pointerDown(at: CGPoint(x: 18, y: 18), in: bounds, isEnabled: true)
        XCTAssertEqual(sm.pointerUp(at: CGPoint(x: 18, y: 18), in: bounds, hitSlop: slop, isEnabled: false), .cancelPress)
        XCTAssertEqual(sm.phase, .idle)
    }
}
