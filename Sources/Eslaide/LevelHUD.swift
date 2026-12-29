import AppKit
import SwiftUI

/// The on-screen level for external monitors. macOS only shows its own for
/// displays its brightness keys can change.
enum LevelHUD {
    private final class Model: ObservableObject {
        @Published var control = Control.brightness
        @Published var level = 0.0
    }

    private static let size = NSSize(width: 240, height: 48)
    private static let model = Model()
    private static var hide: DispatchWorkItem?

    private static let panel: NSPanel = {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: Content(model: model))
        return panel
    }()

    static func show(_ control: Control, level: Double, on display: CGDirectDisplayID) {
        guard let screen = NSScreen.screens.first(where: { $0.displayID == display }) else { return }
        model.control = control
        model.level = level
        let area = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: area.maxX - size.width - 12, y: area.maxY - size.height - 12))
        hide?.cancel()
        // Through the animator, to stop a fade-out that is still running.
        NSAnimationContext.runAnimationGroup { $0.duration = 0; panel.animator().alphaValue = 1 }
        panel.orderFrontRegardless()

        let work = DispatchWorkItem {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 0 }
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    private struct Content: View {
        @ObservedObject var model: Model

        var body: some View {
            HStack(spacing: 10) {
                Image(systemName: model.control.symbol(for: model.level))
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 20)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.15))
                        Capsule().fill(model.control.gradient).frame(width: geo.size.width * model.level)
                    }
                }
                .frame(height: 6)
                Text("\(Int((model.level * 100).rounded()))%")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .frame(width: 38, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .frame(width: size.width, height: size.height)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.regularMaterial))
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
