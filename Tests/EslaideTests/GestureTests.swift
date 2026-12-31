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
        XCTAssertEqual(firm(to: (0.53, 0.04)), .waiting, "enough for volume, not for these")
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

    // MARK: After the slide starts

    /// Feeds a path at the trackpad's 100 frames a second. Returns the first
    /// verdict that ends the slide.
    private func trace(_ edge: Edge, _ path: [(Float, Float)]) -> SlideTrace.Verdict {
        var trace = SlideTrace(edge: edge, start: finger(path[0].0, path[0].1))
        for p in path.dropFirst() {
            let verdict = trace.follow(finger(p.0, p.1))
            if verdict != .alongTheEdge { return verdict }
        }
        return .alongTheEdge
    }

    /// A round circle under the finger, touching the edge where it starts.
    /// `radius` is in trackpad widths; the trackpad is 1.6 times wider than tall.
    private func circle(_ edge: Edge, radius r: Float, turnsPerSecond: Float, clockwise: Bool) -> [(Float, Float)] {
        (0...100).map { frame in
            let angle = Float(frame) / 100 * turnsPerSecond * 2 * .pi * (clockwise ? -1 : 1)
            let along = r * sin(angle), away = r * (1 - cos(angle))
            switch edge {
            case .left: return (0.02 + away, 0.5 + along * 1.6)
            case .right: return (0.98 - away, 0.5 + along * 1.6)
            case .top: return (0.5 + along, 0.97 - away * 1.6)
            case .bottom: return (0.5 + along, 0.03 + away * 1.6)
            }
        }
    }

    func testCirclesAreUndoneOnEveryEdge() {
        for edge in Edge.allCases {
            for radius: Float in [0.03, 0.06, 0.1, 0.15, 0.2, 0.28] {
                for speed: Float in [1, 2, 3] {
                    for clockwise in [true, false] {
                        let path = circle(edge, radius: radius, turnsPerSecond: speed, clockwise: clockwise)
                        XCTAssertEqual(trace(edge, path), .strayed(early: true),
                                       "\(edge) radius \(radius), \(speed) turns/s")
                    }
                }
            }
        }
    }

    /// Circles that start anywhere in the band, not just where they touch the edge.
    func testCirclesStartingAnywhereOnTheEdgeAreNotSlides() {
        for edge in [Edge.right, .bottom] {
            for radius: Float in [0.03, 0.06, 0.1, 0.15, 0.2] {
                for offset in stride(from: Float(-60), through: 60, by: 5) {
                    for speed: Float in [1, -1, 2, -2] {
                        let path = (0...150).map { frame -> (Float, Float) in
                            let angle = offset * .pi / 180 + Float(frame) / 100 * speed * 2 * .pi
                            let along = radius * sin(angle), away = radius * (1 - cos(angle))
                            return edge == .right ? (0.98 - away, 0.5 + along * 1.6) : (0.5 + along, 0.02 + away * 1.6)
                        }
                        let first = finger(path[0].0, path[0].1)
                        guard Edge.containing(x: first.x, y: first.y, width: 0.05).contains(edge) else { continue }
                        let candidate = SlideCandidate(start: first, edges: [edge], firm: edge == .bottom ? [edge] : [])
                        guard let start = path.firstIndex(where: {
                            candidate.verdict(for: [finger($0.0, $0.1)]) != .waiting
                        }), candidate.verdict(for: [finger(path[start].0, path[start].1)]) == .slide(edge) else { continue }
                        XCTAssertEqual(trace(edge, [path[0]] + path[start...]), .strayed(early: true),
                                       "\(edge) radius \(radius), from \(offset)°, \(speed) turns/s")
                    }
                }
            }
        }
    }

    func testStraightSlideCoversTheWholeEdgeBackAndForth() {
        let up = (0...80).map { (Float(0.97), 0.1 + Float($0) / 100) }
        XCTAssertEqual(trace(.right, up + up.reversed() + up), .alongTheEdge)
        let across = (0...80).map { (0.1 + Float($0) / 100, Float(0.04)) }
        XCTAssertEqual(trace(.bottom, across + across.reversed()), .alongTheEdge)
    }

    /// A thumb pivots, so its slide is an arc: 6 cm long on a 13 cm wide trackpad.
    func testThumbArcIsStillASlide() {
        let r: Float = 6 / 13
        for lean in [-8, 0, 8] {
            let arc = (-22 + lean...22 + lean).map { degrees -> (Float, Float) in
                let a = Float(degrees) * .pi / 180
                return (0.97 - r * (1 - cos(a)), 0.5 + r * sin(a) * 1.6)
            }
            XCTAssertEqual(trace(.right, arc + arc.reversed() + arc), .alongTheEdge, "leaning \(lean)°")
        }
    }

    func testRestingFingerTremblingIsNotStraying() {
        let tremble = (0...500).map { (0.97 + ($0 % 2 == 0 ? 0.003 : -0.003), Float(0.5) + ($0 % 3 == 0 ? 0.004 : 0)) } as [(Float, Float)]
        XCTAssertEqual(trace(.right, tremble), .alongTheEdge)
    }

    /// The level reached by a real slide stays when the finger leaves the edge at the end.
    func testLeavingTheEdgeAfterALongSlideKeepsTheLevel() {
        let slide = (0...75).map { (Float(0.97), 0.1 + Float($0) / 100) }
        let away = (1...30).map { (0.97 - Float($0) / 100, Float(0.85)) }
        XCTAssertEqual(trace(.right, slide + away), .strayed(early: false))
    }
}
