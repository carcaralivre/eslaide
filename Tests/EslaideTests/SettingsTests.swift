import XCTest
@testable import Eslaide

final class SettingsTests: XCTestCase {
    private let suite = "eslaide.tests.\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suite)!

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func action(_ key: String) -> EdgeAction? {
        (defaults.object(forKey: key) as? Int).flatMap(EdgeAction.init)
    }

    func testUntouchedSettingsUseTheNewDefaults() {
        Settings.moveKeyboardLightDown(in: defaults)
        XCTAssertNil(action("topAction"))
        XCTAssertNil(action("bottomAction"))
    }

    func testKeyboardLightOnTopMovesDown() {
        defaults.set(EdgeAction.keyboard.rawValue, forKey: "topAction")
        Settings.moveKeyboardLightDown(in: defaults)
        XCTAssertNil(action("topAction"))
        XCTAssertNil(action("bottomAction"))
    }

    func testACustomTopEdgeStaysAndTheBottomStaysOff() {
        defaults.set(EdgeAction.volume.rawValue, forKey: "topAction")
        Settings.moveKeyboardLightDown(in: defaults)
        XCTAssertEqual(action("topAction"), .volume)
        XCTAssertEqual(action("bottomAction"), EdgeAction.none)
    }

    func testRunsOnlyOnce() {
        Settings.moveKeyboardLightDown(in: defaults)
        defaults.set(EdgeAction.keyboard.rawValue, forKey: "topAction")
        Settings.moveKeyboardLightDown(in: defaults)
        XCTAssertEqual(action("topAction"), .keyboard)
    }
}
