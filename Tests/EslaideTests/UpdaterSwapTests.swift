#if canImport(AppKit)
import XCTest
@testable import Eslaide

/// The swap on real folders, since a mistake here deletes the user's app.
final class UpdaterSwapTests: XCTestCase {
    private var folder: URL!
    private var target: URL { folder.appendingPathComponent("Apps $x `id`/Eslaide.app") }
    private let fm = FileManager.default

    override func setUpWithError() throws {
        folder = fm.temporaryDirectory.appendingPathComponent("eslaide-test-\(UUID().uuidString)")
        try makeApp(target, "old")
    }

    override func tearDownWithError() throws {
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.deletingLastPathComponent().path)
        try fm.removeItem(at: folder)
    }

    private func makeApp(_ url: URL, _ version: String) throws {
        let contents = url.appendingPathComponent("Contents")
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        try version.write(to: contents.appendingPathComponent("version"), atomically: true, encoding: .utf8)
    }

    private func version() throws -> String {
        try String(contentsOf: target.appendingPathComponent("Contents/version"), encoding: .utf8)
    }

    func testReplacesTheApp() throws {
        let staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
        defer { try? fm.removeItem(at: staging) }
        let new = staging.appendingPathComponent("Eslaide.app")
        try makeApp(new, "new")
        try Updater.swap(target, with: new)
        XCTAssertEqual(try version(), "new")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: target.deletingLastPathComponent().path), ["Eslaide.app"])
    }

    func testKeepsTheOldAppWhenTheFolderIsReadOnly() throws {
        let new = folder.appendingPathComponent("new/Eslaide.app")
        try makeApp(new, "new")
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: target.deletingLastPathComponent().path)
        XCTAssertThrowsError(try Updater.swap(target, with: new))
        XCTAssertEqual(try version(), "old")
    }

    func testKeepsTheOldAppWhenTheNewOneIsMissing() throws {
        XCTAssertThrowsError(try Updater.swap(target, with: folder.appendingPathComponent("missing.app")))
        XCTAssertEqual(try version(), "old")
    }

    func testRelaunchScriptReceivesThePathUntouched() throws {
        let script = Updater.relaunchScript.replacingOccurrences(of: "exec /usr/bin/open", with: "printf %s")
        let shell = Process(), output = Pipe()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        // No process has this id, so there is nothing to wait for.
        shell.arguments = ["-c", script, "test", "99999999", target.path]
        shell.standardOutput = output
        try shell.run()
        shell.waitUntilExit()
        XCTAssertEqual(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), target.path)
    }
}
#endif
