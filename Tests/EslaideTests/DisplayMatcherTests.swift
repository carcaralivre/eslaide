import XCTest
@testable import Eslaide

final class DisplayMatcherTests: XCTestCase {
    func testMatchesByLocationWhateverTheOrder() {
        let result = DisplayMatcher.match(displays: [(2, "b"), (1, "a")], outputs: ["a", "b"])
        XCTAssertEqual(result, [1: 0, 2: 1])
    }

    func testSingleMonitorWithoutLocation() {
        XCTAssertEqual(DisplayMatcher.match(displays: [(1, nil)], outputs: [nil]), [1: 0])
        XCTAssertEqual(DisplayMatcher.match(displays: [(1, "x")], outputs: ["y"]), [1: 0])
    }

    func testVirtualDisplayDoesNotShiftTheOthers() {
        let result = DisplayMatcher.match(displays: [(9, nil), (1, "a")], outputs: ["a"])
        XCTAssertEqual(result, [1: 0])
    }

    func testLeavesOutMonitorsInDoubt() {
        XCTAssertEqual(DisplayMatcher.match(displays: [(1, nil), (2, nil)], outputs: [nil, nil]), [:])
        XCTAssertEqual(DisplayMatcher.match(displays: [(1, "x"), (2, "y")], outputs: ["a", "b"]), [:])
    }
}
