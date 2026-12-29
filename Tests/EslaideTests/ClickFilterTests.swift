import XCTest
@testable import Eslaide

final class ClickFilterTests: XCTestCase {
    func testHidesAClickMadeDuringTheSlideEvenIfReleasedAfter() {
        var clicks = ClickFilter()
        XCTAssertTrue(clicks.swallowsPress(of: 0, sliding: true))
        XCTAssertTrue(clicks.isWaitingForRelease)
        XCTAssertTrue(clicks.swallowsRelease(of: 0))
        XCTAssertFalse(clicks.isWaitingForRelease)
    }

    func testLetsThroughTheReleaseOfAnEarlierPress() {
        var clicks = ClickFilter()
        XCTAssertFalse(clicks.swallowsRelease(of: 0))
    }

    func testButtonsAreIndependent() {
        var clicks = ClickFilter()
        XCTAssertTrue(clicks.swallowsPress(of: 1, sliding: true))
        XCTAssertFalse(clicks.swallowsPress(of: 0, sliding: false))
        XCTAssertFalse(clicks.swallowsRelease(of: 0))
        XCTAssertTrue(clicks.swallowsRelease(of: 1))
    }
}
