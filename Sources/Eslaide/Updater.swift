import AppKit
import Security

/// Keeps Eslaide up to date from the GitHub releases.
///
/// Looks at the latest release, downloads `Eslaide.zip`, checks that the new
/// app is signed by the same developer as the running one and really is the
/// announced version, then swaps the app bundle in place and relaunches.
final class Updater: ObservableObject {
    static let shared = Updater()

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(String)
        case installing(String)
        case failed(String)
    }

    @Published private(set) var status: Status = .idle

    private let latestURL = URL(string: "https://api.github.com/repos/carcaralivre/eslaide/releases/latest")!
    private let checkInterval: TimeInterval = 6 * 60 * 60
    private var timer: Timer?
    private var downloadURL: URL?

    /// A version that was downloaded but couldn't be installed. It is not tried
    /// again on its own, only when the user asks.
    private var rejectedVersion: String? {
        get { UserDefaults.standard.string(forKey: "rejectedUpdate") }
        set { UserDefaults.standard.set(newValue, forKey: "rejectedUpdate") }
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    func start() {
        Self.removeLeftovers()
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { self.check(userInitiated: false) }
        timer = Timer.scheduledTimer(withTimeInterval: checkInterval, repeats: true) { [weak self] _ in
            self?.check(userInitiated: false)
        }
    }

    func check(userInitiated: Bool) {
        if case .installing = status { return }
        if status == .checking { return }
        let previous = status
        status = .checking
        var request = URLRequest(url: latestURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Eslaide-Updater", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                guard error == nil, Self.isOK(response), let data,
                      let release = try? JSONDecoder().decode(Release.self, from: data) else {
                    // In the background, keep what was already known.
                    self.status = userInitiated ? .failed("Não consegui falar com o GitHub.") : previous
                    return
                }
                let version = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                guard UpdatePolicy.isNewer(version, than: Self.currentVersion),
                      let asset = release.assets.first(where: { $0.name == "Eslaide.zip" }) else {
                    self.status = .upToDate
                    return
                }
                self.downloadURL = asset.browserDownloadURL
                self.status = .available(version)
                if Settings.shared.autoUpdate, self.rejectedVersion != version { self.install() }
            }
        }.resume()
    }

    func install() {
        guard case let .available(version) = status, let downloadURL else { return }
        // Never swap the app out from under a finger mid-slide; try again shortly.
        guard !TouchEngine.shared.isSliding else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.install() }
            return
        }
        let bundle = Bundle.main.bundleURL
        if let problem = UpdatePolicy.locationProblem(
            bundlePath: bundle.path,
            folderIsWritable: FileManager.default.isWritableFile(atPath: bundle.deletingLastPathComponent().path)) {
            // Nothing was downloaded: check again next time, the app may have moved.
            status = .failed(problem)
            return
        }
        status = .installing(version)

        URLSession.shared.downloadTask(with: downloadURL) { file, response, error in
            guard let file, error == nil, Self.isOK(response) else {
                // Likely the network: worth another try at the next check.
                DispatchQueue.main.async { self.status = .failed("O download falhou.") }
                return
            }
            let result = Self.replaceApp(with: file, version: version)
            DispatchQueue.main.async {
                switch result {
                case .success: self.relaunch()
                case .failure(let error): self.reject(version, error.message)
                }
            }
        }.resume()
    }

    private func reject(_ version: String, _ message: String) {
        rejectedVersion = version
        status = .failed(message)
    }

    private static func isOK(_ response: URLResponse?) -> Bool {
        (response as? HTTPURLResponse)?.statusCode == 200
    }

    // MARK: Steps

    /// Unzips and checks the download, then swaps it with the running app.
    ///
    /// Everything that can go wrong happens before the swap, and the swap itself
    /// either completes or leaves the current app in place. The running copy
    /// keeps working until it quits.
    private static func replaceApp(with zip: URL, version: String) -> Result<Void, UpdateError> {
        let fm = FileManager.default
        let target = Bundle.main.bundleURL
        // A temporary folder on the same disk as the app, as the swap requires.
        guard let dir = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                    appropriateFor: target, create: true) else {
            return .failure(UpdateError("Não consegui preparar a atualização."))
        }
        defer { try? fm.removeItem(at: dir) }

        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path]) else {
            return .failure(UpdateError("Não consegui abrir o arquivo baixado."))
        }
        let app = dir.appendingPathComponent("Eslaide.app")
        guard fm.fileExists(atPath: app.path) else { return .failure(UpdateError("O arquivo baixado não tem o app.")) }
        _ = run("/usr/bin/xattr", ["-cr", app.path])
        guard isSignedLikeMe(app) else { return .failure(UpdateError("A assinatura da atualização não confere.")) }

        // Signed, so the Info.plist can be trusted.
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
        let os = ProcessInfo.processInfo.operatingSystemVersion
        if let problem = UpdatePolicy.problem(info: info ?? [:], expected: version, current: currentVersion,
                                              system: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)") {
            return .failure(UpdateError(problem))
        }

        do {
            try swap(target, with: app)
            return .success(())
        } catch {
            NSLog("Eslaide: update swap failed: \(error)")
            return .failure(UpdateError("Não consegui instalar a atualização."))
        }
    }

    /// Puts `new` in the place of `target`, or throws and leaves `target` as it was.
    static func swap(_ target: URL, with new: URL) throws {
        _ = try FileManager.default.replaceItemAt(target, withItemAt: new, options: .usingNewMetadataOnly)
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// Versions up to 1.4.1 left their downloads in the temporary folder.
    private static func removeLeftovers() {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
        for item in items where item.lastPathComponent.hasPrefix("eslaide-update-") {
            try? fm.removeItem(at: item)
        }
    }

    /// True only if `app` satisfies the running app's own designated requirement:
    /// same bundle identifier, signed by the same developer.
    private static func isSignedLikeMe(_ app: URL) -> Bool {
        var me: SecStaticCode?
        var requirement: SecRequirement?
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &me) == errSecSuccess, let me,
              SecCodeCopyDesignatedRequirement(me, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &staticCode) == errSecSuccess, let staticCode
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(staticCode, flags, requirement) == errSecSuccess
    }

    /// Waits for this process to quit, then opens the app again. Paths go in as
    /// arguments, never inside the script's text.
    static let relaunchScript = """
    while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
    exec /usr/bin/open "$2"
    """

    private func relaunch() {
        rejectedVersion = nil
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", Self.relaunchScript, "eslaide-relaunch",
                           String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path]
        do {
            try shell.run()
        } catch {
            status = .failed("Atualização instalada. Feche e abra o Eslaide.")
            return
        }
        NSApp.terminate(nil)
    }

    private struct Release: Decodable {
        let tagName: String
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case assets
        }
    }

    private struct Asset: Decodable {
        let name: String
        let browserDownloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }
}

/// A failed update step, with a message for the panel.
struct UpdateError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}
