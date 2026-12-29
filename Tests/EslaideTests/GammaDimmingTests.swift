import XCTest
@testable import Eslaide

final class GammaDimmingTests: XCTestCase {
    /// A display that keeps whatever table was last set, like macOS does.
    private var screen = GammaTable(red: [0, 1], green: [0, 1], blue: [0, 1])
    private var dimming = GammaDimming()

    private func apply(_ level: Double) {
        if let table = dimming.table(for: 1, level: level, current: { screen }) { screen = table }
    }

    func testReapplyingDoesNotDarkenFurther() {
        apply(0.5)
        let once = screen
        for _ in 0..<5 {
            dimming.keepOnly([1])
            apply(0.5)
        }
        XCTAssertEqual(screen, once)
        apply(1)
        XCTAssertEqual(screen.red, [0, 1])
    }

    func testNeverFullyBlack() {
        apply(0)
        XCTAssertEqual(screen.red[1], GammaDimming.floor, accuracy: 0.0001)
    }

    func testReadsTheOriginalAgainAfterReconnecting() {
        apply(0.5)
        dimming.keepOnly([])
        screen = GammaTable(red: [0, 0.9], green: [0, 1], blue: [0, 1])
        apply(1)
        XCTAssertEqual(screen.red[1], 0.9, accuracy: 0.0001)
    }
}
