import AppKit
import ServiceManagement

enum HapticStrength: Int, CaseIterable, Identifiable {
    case light, medium, strong

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .light: return "Leve"
        case .medium: return "Média"
        case .strong: return "Forte"
        }
    }

    /// MultitouchSupport actuation waveform for one slider step.
    var tickID: Int32 {
        switch self {
        case .light: return 3
        case .medium: return 4
        case .strong: return 6
        }
    }

    /// A firmer bump used when the slider hits 0 % or 100 %.
    var limitID: Int32 { 6 }
}

/// Who draws the volume/brightness indicator while sliding.
enum HUDMode: Int, CaseIterable, Identifiable {
    /// The Mac's own HUD, unless an app that replaces it is running.
    case automatic
    /// Always press the system keys, so macOS shows its HUD.
    case system
    /// Change levels directly and let another app (like Vorssaint) show them.
    case otherApp

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .automatic: return "Automático"
        case .system: return "macOS"
        case .otherApp: return "Outro app"
        }
    }
}

/// Apps that draw their own volume/brightness indicator in place of the system one.
enum HUDReplacementApps {
    static let known: [String: String] = [
        "com.vorssaint.utils": "Vorssaint",
    ]

    /// Name of the first such app that is running, if any.
    static var running: String? {
        for app in NSWorkspace.shared.runningApplications {
            if let id = app.bundleIdentifier, let name = known[id] { return name }
        }
        return nil
    }
}

/// User preferences, persisted in UserDefaults.
final class Settings: ObservableObject {
    static let shared = Settings()

    private let defaults = UserDefaults.standard

    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: "enabled") } }
    @Published var hapticsEnabled: Bool { didSet { defaults.set(hapticsEnabled, forKey: "hapticsEnabled") } }
    @Published var hapticStrength: HapticStrength { didSet { defaults.set(hapticStrength.rawValue, forKey: "hapticStrength") } }
    /// Width of each active edge, as a fraction of the trackpad width.
    @Published var edgeWidth: Double { didSet { defaults.set(edgeWidth, forKey: "edgeWidth") } }
    @Published var hudMode: HUDMode { didSet { defaults.set(hudMode.rawValue, forKey: "hudMode") } }
    /// Play the Mac's volume "pop" on each step when Eslaide sets the volume itself.
    @Published var volumeSound: Bool { didSet { defaults.set(volumeSound, forKey: "volumeSound") } }

    /// Whether slides should press the system keys (system HUD) right now.
    var usesSystemKeys: Bool {
        switch hudMode {
        case .system: return true
        case .otherApp: return false
        case .automatic: return HUDReplacementApps.running == nil
        }
    }
    @Published var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != oldValue else { return }
            do {
                if launchAtLogin {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                NSLog("Eslaide: login item change failed: \(error)")
                DispatchQueue.main.async { self.launchAtLogin = SMAppService.mainApp.status == .enabled }
            }
        }
    }

    static let edgeWidthRange: ClosedRange<Double> = 0.03...0.12

    private init() {
        defaults.register(defaults: [
            "enabled": true,
            "hapticsEnabled": true,
            "hapticStrength": HapticStrength.light.rawValue,
            "edgeWidth": 0.05,
            "hudMode": HUDMode.automatic.rawValue,
            "volumeSound": false,
        ])
        enabled = defaults.bool(forKey: "enabled")
        hapticsEnabled = defaults.bool(forKey: "hapticsEnabled")
        hapticStrength = HapticStrength(rawValue: defaults.integer(forKey: "hapticStrength")) ?? .light
        edgeWidth = defaults.double(forKey: "edgeWidth")
        hudMode = HUDMode(rawValue: defaults.integer(forKey: "hudMode")) ?? .automatic
        volumeSound = defaults.bool(forKey: "volumeSound")
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
