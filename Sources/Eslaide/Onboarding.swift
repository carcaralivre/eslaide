import AppKit
import SwiftUI

/// The welcome window shown the first time Eslaide opens: what the gesture is,
/// the Accessibility permission, and where the app lives.
final class Onboarding: NSObject, NSWindowDelegate {
    static let shared = Onboarding()

    private var window: NSWindow?

    func showIfNeeded() {
        if !Settings.shared.onboarded { show() }
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func finish() {
        Settings.shared.onboarded = true
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        Settings.shared.onboarded = true
        window = nil
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingView(rootView: OnboardingView(onDone: { [weak self] in self?.finish() }))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 600),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.setContentSize(hosting.fittingSize)
        window.delegate = self
        return window
    }
}

struct OnboardingView: View {
    @ObservedObject var state = AppState.shared
    var onDone: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 76, height: 76)
                Text("Bem-vindo ao Eslaide")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("Volume, brilho e luz do teclado nas bordas do trackpad.")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            GestureDemo()
                .frame(height: 170)

            VStack(alignment: .leading, spacing: 14) {
                StepRow(number: 1, title: "Deslize ao longo de uma borda",
                        detail: "Comece bem na borda. Para cima e para baixo nas laterais, para os lados no topo.")
                StepRow(number: 2, title: "Permita Acessibilidade",
                        detail: "Para mostrar o aviso do Mac e manter o ponteiro parado enquanto você desliza.") {
                    if state.accessibilityGranted {
                        Label("Permitido", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color(hex: 0x34C77B))
                    } else {
                        PillButton(title: "Permitir", prominent: true) {
                            MediaKeys.requestPermission()
                            MediaKeys.openAccessibilitySettings()
                        }
                    }
                }
                StepRow(number: 3, title: "Ajuste pela barra de menus",
                        detail: "Clique no ícone do Eslaide para escolher o que cada borda faz e a sensibilidade.")
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.primary.opacity(0.05)))

            PillButton(title: "Começar", prominent: true, wide: true, action: onDone)
                .controlSize(.large)
        }
        .padding(.horizontal, 28)
        .padding(.top, 36)
        .padding(.bottom, 24)
        .frame(width: 480)
        .fontDesign(.rounded)
    }
}

private struct StepRow<Trailing: View>: View {
    var number: Int
    var title: String
    var detail: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Control.volume.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                Text(detail)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

private extension StepRow where Trailing == EmptyView {
    init(number: Int, title: String, detail: String) {
        self.init(number: number, title: title, detail: detail) { EmptyView() }
    }
}

/// The trackpad picture with a finger sliding along each edge in turn.
struct GestureDemo: View {
    @ObservedObject var settings = Settings.shared

    var body: some View {
        TimelineView(.animation) { context in
            let frame = GestureDemo.frame(at: context.date.timeIntervalSinceReferenceDate, settings: settings)
            TrackpadDiagram(settings: settings, active: frame.edge, finger: frame.finger)
        }
    }

    /// Length of one loop: each configured edge gets a slide, then a short pause.
    static let slideDuration = 2.4
    static let pause = 0.5

    static func edges(_ settings: Settings) -> [Edge] {
        let all: [Edge] = [.right, .left, .top]
        let used = all.filter { settings.action(for: $0) != .none }
        return used.isEmpty ? all : used
    }

    static func loopDuration(_ settings: Settings) -> Double {
        Double(edges(settings).count) * (slideDuration + pause)
    }

    /// Where the demo finger is at time `t` (seconds): which edge, and the
    /// position on the trackpad (0…1, origin bottom-left).
    static func frame(at t: Double, settings: Settings) -> (edge: Edge?, finger: CGPoint) {
        let edges = edges(settings)
        let segment = slideDuration + pause
        let local = t.truncatingRemainder(dividingBy: Double(edges.count) * segment)
        let index = min(edges.count - 1, Int(local / segment))
        let p = local - Double(index) * segment
        guard p < slideDuration else { return (nil, CGPoint(x: 0.5, y: 0.5)) }
        // Up, down and back to the middle, eased.
        let wave = 0.5 + 0.38 * sin(p / slideDuration * 2 * .pi)
        switch edges[index] {
        case .left, .right: return (edges[index], CGPoint(x: 0.5, y: wave))
        case .top: return (.top, CGPoint(x: wave, y: 0.95))
        }
    }
}
