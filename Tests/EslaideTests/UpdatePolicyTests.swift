import XCTest
@testable import Eslaide

final class UpdatePolicyTests: XCTestCase {
    private func problem(_ version: String?, expected: String = "1.5", minimum: String = "13.0") -> String? {
        var info: [String: Any] = ["LSMinimumSystemVersion": minimum]
        info["CFBundleShortVersionString"] = version
        return UpdatePolicy.problem(info: info, expected: expected, current: "1.4.1", system: "13.6.0")
    }

    func testComparesVersions() {
        XCTAssertTrue(UpdatePolicy.isNewer("1.10", than: "1.9"))
        XCTAssertTrue(UpdatePolicy.isNewer("1.4.1", than: "1.4"))
        XCTAssertFalse(UpdatePolicy.isNewer("1.4", than: "1.4.0"))
        XCTAssertFalse(UpdatePolicy.isNewer("1.4", than: "1.4.1"))
    }

    func testAcceptsTheExpectedVersion() {
        XCTAssertNil(problem("1.5"))
    }

    func testRejectsAnOldAppUnderANewTag() {
        XCTAssertNotNil(problem("1.4.1"))
        XCTAssertNotNil(problem("1.3"))
        XCTAssertNotNil(problem(nil))
    }

    func testRejectsADowngradeEvenIfTheTagAgrees() {
        XCTAssertNotNil(problem("1.4", expected: "1.4"))
    }

    func testRejectsAnAppThatNeedsANewerSystem() {
        XCTAssertNotNil(problem("1.5", minimum: "14.0"))
    }

    func testLocation() {
        XCTAssertNil(UpdatePolicy.locationProblem(bundlePath: "/Applications/Eslaide.app", folderIsWritable: true))
        XCTAssertNotNil(UpdatePolicy.locationProblem(bundlePath: "/Applications/Eslaide.app", folderIsWritable: false))
        XCTAssertNotNil(UpdatePolicy.locationProblem(
            bundlePath: "/private/var/folders/x/AppTranslocation/1/d/Eslaide.app", folderIsWritable: true))
    }
}
