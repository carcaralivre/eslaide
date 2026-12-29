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

    /// Set by the README image generator so screenshots don't depend on what
    /// happens to be running on this Mac.
    static var ignoreRunning = false

    /// Name of the first such app that is running, if any.
    static var running: String? {
        if ignoreRunning { return nil }
        for app in NSWorkspace.shared.runningApplications {
            if let id = app.bundleIdentifier, let name = known[id] { return name }
        }
        return nil
    }
}

/// What sliding on an edge controls.
enum EdgeAction: Int, CaseIterable, Identifiable {
    case none, volume, brightness, keyboard

    var id: Int { rawValue }

    var control: Control? {
        switch self {
        case .none: return nil
        case .volume: return .volume
        case .brightness: return .brightness
        case .keyboard: return .keyboard
        }
    }

    var title: String { control?.title ?? "Nada" }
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
    @Published var leftAction: EdgeAction { didSet { defaults.set(leftAction.rawValue, forKey: "leftAction") } }
    @Published var rightAction: EdgeAction { didSet { defaults.set(rightAction.rawValue, forKey: "rightAction") } }
    @Published var topAction: EdgeAction { didSet { defaults.set(topAction.rawValue, forKey: "topAction") } }
    /// Download and install new versions from GitHub on its own.
    @Published var autoUpdate: Bool { didSet { defaults.set(autoUpdate, forKey: "autoUpdate") } }
    /// 0 = slow (long slide for 0 → 100 %), 1 = fast (short slide).
    @Published var sensitivity: Double { didSet { defaults.set(sensitivity, forKey: "sensitivity") } }
    /// Whether the welcome window has been shown.
    @Published var onboarded: Bool { didSet { defaults.set(onboarded, forKey: "onboarded") } }

    /// Fraction of the trackpad height a side-edge slide needs to go 0 → 100 %.
    var verticalTravel: Float { Float(0.9 - 0.55 * sensitivity) }
    /// Same for the top edge (the trackpad is wider, so a bit less).
    var horizontalTravel: Float { verticalTravel * 0.83 }

    var sensitivityTitle: String {
        switch sensitivity {
        case ..<0.3: return "Lenta"
        case ..<0.7: return "Normal"
        default: return "Rápida"
        }
    }

    /// What an edge does on this Mac: one set to the keyboard light does nothing
    /// when there is no such light, like on a Mac mini.
    func action(for edge: Edge) -> EdgeAction {
        let action: EdgeAction
        switch edge {
        case .left: action = leftAction
        case .right: action = rightAction
        case .top: action = topAction
        }
        return action == .keyboard && !KeyboardBacklight.isAvailable ? .none : action
    }

    func setAction(_ action: EdgeAction, for edge: Edge) {
        switch edge {
        case .left: leftAction = action
        case .right: rightAction = action
        case .top: topAction = action
        }
    }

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

    @Published private(set) var launchAtLogin: Bool
    /// macOS is waiting for the user to approve the login item in its settings.
    @Published private(set) var loginItemNeedsApproval = false

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Eslaide: login item change failed: \(error)")
        }
        refreshLoginItem()
    }

    /// The login item can also be changed in the system settings.
    func refreshLoginItem() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled
        loginItemNeedsApproval = status == .requiresApproval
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
            "leftAction": EdgeAction.brightness.rawValue,
            "rightAction": EdgeAction.volume.rawValue,
            "topAction": EdgeAction.keyboard.rawValue,
            "autoUpdate": true,
            "sensitivity": 0.55,
            "onboarded": false,
        ])
        enabled = defaults.bool(forKey: "enabled")
        hapticsEnabled = defaults.bool(forKey: "hapticsEnabled")
        hapticStrength = HapticStrength(rawValue: defaults.integer(forKey: "hapticStrength")) ?? .light
        edgeWidth = defaults.double(forKey: "edgeWidth")
        hudMode = HUDMode(rawValue: defaults.integer(forKey: "hudMode")) ?? .automatic
        volumeSound = defaults.bool(forKey: "volumeSound")
        leftAction = EdgeAction(rawValue: defaults.integer(forKey: "leftAction")) ?? .brightness
        rightAction = EdgeAction(rawValue: defaults.integer(forKey: "rightAction")) ?? .volume
        topAction = EdgeAction(rawValue: defaults.integer(forKey: "topAction")) ?? .keyboard
        autoUpdate = defaults.bool(forKey: "autoUpdate")
        sensitivity = defaults.double(forKey: "sensitivity")
        onboarded = defaults.bool(forKey: "onboarded")
        launchAtLogin = SMAppService.mainApp.status == .enabled
        loginItemNeedsApproval = SMAppService.mainApp.status == .requiresApproval
    }
}
