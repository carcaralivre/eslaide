import XCTest
@testable import Eslaide

final class FrameGateTests: XCTestCase {
    private var gate = FrameGate(width: 0.12)
    private let middle = Finger(id: 1, x: 0.5, y: 0.5)
    private let edge = Finger(id: 1, x: 0.01, y: 0.5)

    func testStopsTouchesThatStartInTheMiddle() {
        XCTAssertFalse(gate.lets(middle, count: 1, from: 0))
        XCTAssertFalse(gate.lets(edge, count: 1, from: 0), "reaching an edge later doesn't count")
        XCTAssertFalse(gate.lets(nil, count: 0, from: 0))
    }

    func testFollowsAnEdgeTouchUntilItLifts() {
        XCTAssertTrue(gate.lets(edge, count: 1, from: 0))
        XCTAssertTrue(gate.lets(middle, count: 2, from: 0))
        XCTAssertTrue(gate.lets(nil, count: 0, from: 0), "the engine must see the lift-off")
        XCTAssertFalse(gate.lets(nil, count: 0, from: 0))
        XCTAssertTrue(gate.lets(edge, count: 1, from: 0))
    }

    func testStopsTouchesThatStartWithTwoFingers() {
        XCTAssertFalse(gate.lets(edge, count: 2, from: 0))
    }

    func testTrackpadsAreIndependent() {
        XCTAssertFalse(gate.lets(middle, count: 1, from: 0))
        XCTAssertTrue(gate.lets(edge, count: 1, from: 1))
    }
}
