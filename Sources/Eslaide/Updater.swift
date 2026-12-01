import AppKit
import Security

/// Keeps Eslaide up to date from the GitHub releases.
///
/// Looks at the latest release, downloads `Eslaide.zip`, checks that the new
/// app is signed by the same developer as the running one, then swaps the app
/// bundle in place and relaunches.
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

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { self.check(userInitiated: false) }
        timer = Timer.scheduledTimer(withTimeInterval: checkInterval, repeats: true) { [weak self] _ in
            self?.check(userInitiated: false)
        }
    }

    func check(userInitiated: Bool) {
        if case .installing = status { return }
        status = .checking
        var request = URLRequest(url: latestURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Eslaide-Updater", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, _, error in
            DispatchQueue.main.async {
                guard error == nil, let data,
                      let release = try? JSONDecoder().decode(Release.self, from: data) else {
                    self.status = userInitiated ? .failed("Não consegui falar com o GitHub.") : .idle
                    return
                }
                let version = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                guard Self.isNewer(version, than: Self.currentVersion),
                      let asset = release.assets.first(where: { $0.name == "Eslaide.zip" }) else {
                    self.status = .upToDate
                    return
                }
                self.downloadURL = asset.browserDownloadURL
                self.status = .available(version)
                if Settings.shared.autoUpdate { self.install() }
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
        status = .installing(version)

        URLSession.shared.downloadTask(with: downloadURL) { file, _, error in
            let result: Result<URL, UpdateError>
            if let file, error == nil {
                result = Self.prepare(zip: file)
            } else {
                result = .failure(UpdateError("O download falhou."))
            }
            DispatchQueue.main.async {
                switch result {
                case .success(let app): self.replaceAndRelaunch(with: app)
                case .failure(let error): self.status = .failed(error.message)
                }
            }
        }.resume()
    }

    // MARK: Steps

    /// Unzips the download and checks its signature. Returns the new app's URL.
    private static func prepare(zip: URL) -> Result<URL, UpdateError> {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("eslaide-update-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let zipCopy = dir.appendingPathComponent("Eslaide.zip")
            try fm.moveItem(at: zip, to: zipCopy)
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zipCopy.path, dir.path]
            try unzip.run()
            unzip.waitUntilExit()
            guard unzip.terminationStatus == 0 else { return .failure(UpdateError("Não consegui abrir o arquivo baixado.")) }
        } catch {
            return .failure(UpdateError("Não consegui preparar a atualização."))
        }
        let app = dir.appendingPathComponent("Eslaide.app")
        guard fm.fileExists(atPath: app.path) else { return .failure(UpdateError("O arquivo baixado não tem o app.")) }
        guard isSignedLikeMe(app) else { return .failure(UpdateError("A assinatura da atualização não confere.")) }
        return .success(app)
    }

    /// True only if `app` satisfies the running app's own designated requirement:
    /// same bundle identifier, signed by the same certificate.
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

    /// Hands off to a tiny shell script that waits for Eslaide to quit, swaps the
    /// bundle and opens the new version.
    private func replaceAndRelaunch(with newApp: URL) {
        let target = Bundle.main.bundleURL.path
        let script = """
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        rm -rf "\(target)" && /usr/bin/ditto "\(newApp.path)" "\(target)" && xattr -cr "\(target)"
        open "\(target)"
        """
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", script]
        do {
            try shell.run()
        } catch {
            status = .failed("Não consegui instalar a atualização.")
            return
        }
        NSApp.terminate(nil)
    }

    /// Compares dotted version numbers ("1.10" > "1.9").
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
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
