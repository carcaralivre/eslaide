import XCTest
@testable import Eslaide

final class GestureTests: XCTestCase {
    private func finger(_ x: Float, _ y: Float, id: Int32 = 1, size: Float = 0.8, major: Float = 10) -> Finger {
        Finger(id: id, x: x, y: y, size: size, major: major)
    }

    private func verdict(_ edges: [Edge], from: (Float, Float), to: (Float, Float)) -> SlideCandidate.Verdict {
        SlideCandidate(start: finger(from.0, from.1), edges: edges).verdict(for: [finger(to.0, to.1)])
    }

    func testBands() {
        XCTAssertEqual(Edge.containing(x: 0.5, y: 0.5, width: 0.05), [])
        XCTAssertEqual(Edge.containing(x: 0.03, y: 0.5, width: 0.05), [.left])
        XCTAssertEqual(Edge.containing(x: 0.97, y: 0.5, width: 0.05), [.right])
        XCTAssertEqual(Edge.containing(x: 0.5, y: 0.93, width: 0.05), [.top])
        XCTAssertEqual(Edge.containing(x: 0.99, y: 0.99, width: 0.05), [.right, .top])
        XCTAssertEqual(Edge.containing(x: 0.5, y: 0.07, width: 0.05), [.bottom])
        XCTAssertEqual(Edge.containing(x: 0.01, y: 0.01, width: 0.05), [.left, .bottom])
    }

    func testSlidesAlongTheEdge() {
        XCTAssertEqual(verdict([.left], from: (0.02, 0.5), to: (0.02, 0.51)), .waiting)
        XCTAssertEqual(verdict([.left], from: (0.02, 0.5), to: (0.02, 0.53)), .slide(.left))
        XCTAssertEqual(verdict([.top], from: (0.5, 0.97), to: (0.47, 0.97)), .slide(.top))
    }

    func testMovingAcrossTheEdgeIsNotASlide() {
        XCTAssertEqual(verdict([.left], from: (0.02, 0.5), to: (0.05, 0.5)), .waiting)
        XCTAssertEqual(verdict([.left], from: (0.02, 0.5), to: (0.08, 0.5)), .rejected)
        XCTAssertEqual(verdict([.top], from: (0.5, 0.97), to: (0.5, 0.9)), .rejected)
    }

    func testCornerFollowsTheDirection() {
        XCTAssertEqual(verdict([.right, .top], from: (0.98, 0.98), to: (0.98, 0.95)), .slide(.right))
        XCTAssertEqual(verdict([.right, .top], from: (0.98, 0.98), to: (0.95, 0.98)), .slide(.top))
    }

    func testFirmEdgesNeedALongerStraighterSlide() {
        func firm(to: (Float, Float)) -> SlideCandidate.Verdict {
            SlideCandidate(start: finger(0.5, 0.04), edges: [.bottom], firm: [.bottom])
                .verdict(for: [finger(to.0, to.1)])
        }
        XCTAssertEqual(firm(to: (0.53, 0.04)), .waiting, "enough for the others, not for these")
        XCTAssertEqual(firm(to: (0.56, 0.05)), .slide(.bottom))
        XCTAssertEqual(firm(to: (0.56, 0.08)), .rejected, "diagonal: moving the pointer")
        XCTAssertEqual(firm(to: (0.5, 0.1)), .rejected)
    }

    func testSecondOrOtherFingerRejects() {
        let candidate = SlideCandidate(start: finger(0.02, 0.5), edges: [.left])
        XCTAssertEqual(candidate.verdict(for: [finger(0.02, 0.55), finger(0.5, 0.5, id: 2)]), .rejected)
        XCTAssertEqual(candidate.verdict(for: [finger(0.02, 0.55, id: 2)]), .rejected)
    }

    func testPalmRejects() {
        let candidate = SlideCandidate(start: finger(0.02, 0.5), edges: [.left])
        XCTAssertEqual(candidate.verdict(for: [finger(0.02, 0.55, major: 19)]), .palm)
        XCTAssertEqual(candidate.verdict(for: [finger(0.02, 0.55, size: 3)]), .palm)
    }
}
