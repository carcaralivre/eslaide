import Foundation

/// Rules for accepting an update. No system calls here, so they can be tested.
enum UpdatePolicy {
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

    /// Why the downloaded app must not be installed, or nil if it may be.
    ///
    /// The release tag is only a name: without checking the app itself, a new
    /// tag with an old zip would install the old version again and again.
    static func problem(info: [String: Any], expected: String, current: String, system: String) -> String? {
        guard let version = info["CFBundleShortVersionString"] as? String,
              !isNewer(version, than: expected), !isNewer(expected, than: version),
              isNewer(version, than: current) else {
            return "O arquivo baixado não é a versão \(expected)."
        }
        if let minimum = info["LSMinimumSystemVersion"] as? String, isNewer(minimum, than: system) {
            return "A versão \(expected) requer o macOS \(minimum)."
        }
        return nil
    }

    /// Why the app can't be replaced where it is, or nil if it can.
    static func locationProblem(bundlePath: String, folderIsWritable: Bool) -> String? {
        // macOS runs apps opened straight from Downloads from a read-only copy.
        if bundlePath.contains("/AppTranslocation/") || !folderIsWritable {
            return "Mova o Eslaide para a pasta Aplicativos para atualizar."
        }
        return nil
    }
}
