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
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 14) {
                StepRow(number: 1, title: "Deslize ao longo de uma borda",
                        detail: "Comece bem na borda. Para cima e para baixo nas laterais, para os lados embaixo.")
                StepRow(number: 2, title: "Permita Acessibilidade",
                        detail: "Para manter o ponteiro parado enquanto você desliza.") {
                    if state.accessibilityGranted {
                        Label("Permitido", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color(hex: 0x34C77B))
                    } else {
                        PillButton(title: "Permitir", prominent: true) { Accessibility.askForPermission() }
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
                .background(Circle().fill(LinearGradient.button))
                .accessibilityHidden(true)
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
            TrackpadDiagram(settings: settings, active: frame.edge, finger: frame.finger,
                            fingerOpacity: frame.opacity, smoothsFinger: false)
        }
    }

    struct Frame {
        var edge: Edge?
        var finger: CGPoint
        var opacity: Double
    }

    // One slide, like a real finger: it lands near one end, glides to the
    // other with an ease-in/ease-out, rests, glides back, rests and lifts.
    static let land = 0.3
    static let glide = 1.0
    static let rest = 0.25
    static let lift = 0.3
    static let pause = 0.45
    static var slideDuration: Double { land + glide + rest + glide + rest + lift }

    static func edges(_ settings: Settings) -> [Edge] {
        let all: [Edge] = [.right, .left, .bottom, .top]
        let used = all.filter { settings.action(for: $0) != .none }
        return used.isEmpty ? all : used
    }

    static func loopDuration(_ settings: Settings) -> Double {
        Double(edges(settings).count) * (slideDuration + pause)
    }

    /// Where the demo finger is at time `t` (seconds).
    static func frame(at t: Double, settings: Settings) -> Frame {
        let edges = edges(settings)
        let segment = slideDuration + pause
        let local = t.truncatingRemainder(dividingBy: Double(edges.count) * segment)
        let index = min(edges.count - 1, Int(local / segment))
        let p = local - Double(index) * segment
        guard p < slideDuration else { return Frame(edge: nil, finger: CGPoint(x: 0.5, y: 0.5), opacity: 0) }

        // Progress along the edge (0 = start end, 1 = far end) and visibility.
        let low = 0.18, high = 0.82
        var progress = 0.0
        var opacity = 1.0
        var clock = p
        if clock < land {
            opacity = ease(clock / land)
        } else if (clock - land) < glide {
            progress = ease((clock - land) / glide)
        } else if (clock - land - glide) < rest {
            progress = 1
        } else if (clock - land - glide - rest) < glide {
            progress = 1 - ease((clock - land - glide - rest) / glide)
        } else {
            clock -= land + glide + rest + glide
            progress = 0
            if clock > rest { opacity = 1 - ease(min(1, (clock - rest) / lift)) }
        }
        let along = low + (high - low) * progress
        switch edges[index] {
        case .left, .right: return Frame(edge: edges[index], finger: CGPoint(x: 0.5, y: along), opacity: opacity)
        case .top: return Frame(edge: .top, finger: CGPoint(x: along, y: 0.95), opacity: opacity)
        case .bottom: return Frame(edge: .bottom, finger: CGPoint(x: along, y: 0.05), opacity: opacity)
        }
    }

    /// Smooth start and stop (ease-in-out).
    private static func ease(_ x: Double) -> Double {
        let t = max(0, min(1, x))
        return t * t * (3 - 2 * t)
    }
}
