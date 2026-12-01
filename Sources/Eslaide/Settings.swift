import Foundation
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

/// User preferences, persisted in UserDefaults.
final class Settings: ObservableObject {
    static let shared = Settings()

    private let defaults = UserDefaults.standard

    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: "enabled") } }
    @Published var hapticsEnabled: Bool { didSet { defaults.set(hapticsEnabled, forKey: "hapticsEnabled") } }
    @Published var hapticStrength: HapticStrength { didSet { defaults.set(hapticStrength.rawValue, forKey: "hapticStrength") } }
    /// Width of each active edge, as a fraction of the trackpad width.
    @Published var edgeWidth: Double { didSet { defaults.set(edgeWidth, forKey: "edgeWidth") } }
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
        ])
        enabled = defaults.bool(forKey: "enabled")
        hapticsEnabled = defaults.bool(forKey: "hapticsEnabled")
        hapticStrength = HapticStrength(rawValue: defaults.integer(forKey: "hapticStrength")) ?? .light
        edgeWidth = defaults.double(forKey: "edgeWidth")
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
