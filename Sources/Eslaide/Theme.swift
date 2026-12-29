import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension Control {
    /// Warm for brightness, cool for volume — the same colours as the app icon —
    /// and mint for the keyboard light.
    var colors: [Color] {
        switch self {
        case .brightness: return [Color(hex: 0xFFD24A), Color(hex: 0xFF6A5C)]
        case .volume: return [Color(hex: 0x4FE0FF), Color(hex: 0x7B5CFF)]
        case .keyboard: return [Color(hex: 0x9CF7C9), Color(hex: 0x1DB99F)]
        }
    }

    var tint: Color { colors[1] }

    var gradient: LinearGradient {
        LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }

    var verticalGradient: LinearGradient {
        LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    func symbol(for value: Double) -> String {
        switch self {
        case .brightness:
            return value < 0.34 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            if value <= 0.001 { return "speaker.slash.fill" }
            if value < 0.34 { return "speaker.wave.1.fill" }
            if value < 0.67 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        case .keyboard:
            return value < 0.34 ? "light.min" : "light.max"
        }
    }
}

extension LinearGradient {
    /// Behind white text: the app's blue to purple, dark enough to read on.
    static let button = LinearGradient(colors: [Color(hex: 0x1F6FD6), Color(hex: 0x6A45F0)],
                                       startPoint: .leading, endPoint: .trailing)
}

/// Menu bar glyph: a rounded trackpad with a slider on each edge.
enum StatusIcon {
    static let image: NSImage = {
        let size = NSSize(width: 20, height: 15)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.set()

            let pad = NSBezierPath(roundedRect: NSRect(x: 1, y: 1, width: 18, height: 13), xRadius: 3.6, yRadius: 3.6)
            pad.lineWidth = 1.5
            pad.stroke()

            // Left slider: short fill. Right slider: tall fill.
            NSBezierPath(roundedRect: NSRect(x: 4, y: 3.5, width: 2.2, height: 4.5), xRadius: 1.1, yRadius: 1.1).fill()
            NSBezierPath(roundedRect: NSRect(x: 13.8, y: 3.5, width: 2.2, height: 8), xRadius: 1.1, yRadius: 1.1).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
