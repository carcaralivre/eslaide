import AppKit
import SwiftUI

/// The rounded panel that drops down from the menu bar icon.
struct MenuView: View {
    @ObservedObject var settings = Settings.shared
    @ObservedObject var state = AppState.shared
    @State private var poll: Timer?

    var body: some View {
        VStack(spacing: 14) {
            header
            TrackpadDiagram(edgeWidth: settings.edgeWidth, enabled: settings.enabled,
                            active: state.activeControl, fingerY: state.fingerY)
            if !state.accessibilityGranted { permissionCard }
            Card {
                ControlSlider(control: .brightness, value: binding(.brightness))
                ControlSlider(control: .volume, value: binding(.volume))
            }
            Card { settingsRows }
            footer
        }
        .padding(16)
        .frame(width: 330)
        .fontDesign(.rounded)
        .onAppear {
            state.refresh()
            state.accessibilityGranted = MediaKeys.trusted
            poll?.invalidate()
            poll = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                if state.activeControl == nil { state.refresh() }
            }
        }
        .onDisappear {
            poll?.invalidate()
            poll = nil
        }
    }

    private func binding(_ control: Control) -> Binding<Double> {
        Binding(get: { state.value(of: control) },
                set: { state.set(control, to: $0) })
    }

    // MARK: Sections

    private var header: some View {
        HStack(spacing: 11) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text("Eslaide")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text(settings.enabled ? "Deslize nas bordas do trackpad" : "Pausado")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: $settings.enabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(Control.volume.tint)
        }
    }

    private var permissionCard: some View {
        Card {
            SettingRow(symbol: "lock.open.fill", color: Color(hex: 0xFF9F0A), title: "Permitir Acessibilidade") {
                EmptyView()
            }
            Text("Para mostrar o aviso padrão do Mac e manter o ponteiro parado enquanto você desliza.")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                MediaKeys.requestPermission()
                MediaKeys.openAccessibilitySettings()
            } label: {
                Text("Abrir Ajustes")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Control.volume.gradient))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var settingsRows: some View {
        SettingRow(symbol: "hand.tap.fill", color: Color(hex: 0xFF5C8A), title: "Vibração") {
            Toggle("", isOn: $settings.hapticsEnabled)
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                .tint(Control.volume.tint)
        }
        if settings.hapticsEnabled {
            Picker("", selection: $settings.hapticStrength) {
                ForEach(HapticStrength.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.leading, 34)
        }

        Divider().padding(.leading, 34)

        SettingRow(symbol: "rectangle.inset.topright.filled", color: Color(hex: 0x0A84FF), title: "Aviso na tela") {
            EmptyView()
        }
        Picker("", selection: $settings.hudMode) {
            ForEach(HUDMode.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.leading, 34)
        Text(hudCaption)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 34)

        Divider().padding(.leading, 34)

        SettingRow(symbol: "speaker.wave.2.fill", color: Color(hex: 0x30B0C7), title: "Som ao mudar o volume") {
            Toggle("", isOn: $settings.volumeSound)
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                .tint(Control.volume.tint)
        }
        Text("Quando o aviso é do macOS, o som segue o ajuste do próprio sistema.")
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 34)

        Divider().padding(.leading, 34)

        SettingRow(symbol: "arrow.left.and.right", color: Color(hex: 0x7B5CFF), title: "Largura da borda") {
            Text("\(Int((settings.edgeWidth * 100).rounded()))%")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        Slider(value: $settings.edgeWidth, in: Settings.edgeWidthRange, step: 0.01)
            .controlSize(.small)
            .tint(Control.volume.tint)
            .padding(.leading, 34)

        Divider().padding(.leading, 34)

        SettingRow(symbol: "power", color: Color(hex: 0x34C77B), title: "Abrir ao iniciar o Mac") {
            Toggle("", isOn: $settings.launchAtLogin)
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                .tint(Control.volume.tint)
        }
    }

    private var hudCaption: String {
        switch settings.hudMode {
        case .automatic:
            if let app = HUDReplacementApps.running { return "Usando o aviso do \(app)." }
            return "Usando o aviso do macOS. Se o Vorssaint estiver aberto, usa o dele."
        case .system:
            return "Sempre o aviso padrão do Mac."
        case .otherApp:
            return "Muda o nível direto e deixa outro app mostrar o aviso."
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(state.trackpadCount > 0 ? Color(hex: 0x34C77B) : Color(hex: 0xFF6A5C))
                .frame(width: 7, height: 7)
            Text(state.trackpadCount > 0 ? "Trackpad conectado" : "Trackpad não encontrado")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                NSApp.terminate(nil)
            } label: {
                Text("Sair")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q")
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Building blocks

struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(.primary.opacity(0.07), lineWidth: 1)
            )
    }
}

struct SettingRow<Accessory: View>: View {
    var symbol: String
    var color: Color
    var title: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color.gradient))
            Text(title)
                .font(.system(size: 13, weight: .medium, design: .rounded))
            Spacer()
            accessory
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
        }
    }
}

/// A Control Center–style capsule slider you can drag.
struct ControlSlider: View {
    var control: Control
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(control.title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                Spacer()
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                let h = geo.size.height
                let fillWidth = h + (geo.size.width - h) * CGFloat(value)
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.09))
                    Capsule()
                        .fill(control.gradient)
                        .frame(width: fillWidth)
                        .shadow(color: control.tint.opacity(0.35), radius: 5, y: 1)
                    Image(systemName: control.symbol(for: value))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: h, height: h)
                }
                .contentShape(Capsule())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { g in
                        let v = Double((g.location.x - h / 2) / (geo.size.width - h))
                        value = (max(0.0, min(1.0, v)) * 16).rounded() / 16
                    }
                )
            }
            .frame(height: 28)
        }
    }
}

/// Live picture of the trackpad: the two active edges, and the finger while sliding.
struct TrackpadDiagram: View {
    var edgeWidth: Double
    var enabled: Bool
    var active: Control?
    var fingerY: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let inset: CGFloat = 8
            let zone = max(12, w * edgeWidth)
            let zoneHeight = h - inset * 2

            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(colors: [.primary.opacity(0.07), .primary.opacity(0.03)],
                                         startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.primary.opacity(0.1), lineWidth: 1)

                edgeZone(.brightness, width: zone, height: zoneHeight)
                    .position(x: inset + zone / 2, y: h / 2)
                edgeZone(.volume, width: zone, height: zoneHeight)
                    .position(x: w - inset - zone / 2, y: h / 2)

                label(.brightness).position(x: inset + zone + 26, y: h / 2)
                label(.volume).position(x: w - inset - zone - 26, y: h / 2)

                VStack(spacing: 3) {
                    Image(systemName: "hand.point.up.left.fill")
                        .font(.system(size: 15))
                    Text("Deslize para cima\nou para baixo")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.tertiary)
                .opacity(active == nil ? 1 : 0.3)

                if let active {
                    let x = active == .brightness ? inset + zone / 2 : w - inset - zone / 2
                    let y = inset + (1 - fingerY) * zoneHeight
                    Circle()
                        .fill(.white)
                        .frame(width: 16, height: 16)
                        .shadow(color: active.tint, radius: 8)
                        .shadow(color: active.tint.opacity(0.6), radius: 16)
                        .position(x: x, y: y)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.25, dampingFraction: 0.85), value: active)
            .animation(.interactiveSpring(), value: fingerY)
            .animation(.spring(response: 0.3), value: edgeWidth)
        }
        .frame(height: 150)
        .saturation(enabled ? 1 : 0)
        .opacity(enabled ? 1 : 0.6)
    }

    private func edgeZone(_ control: Control, width: CGFloat, height: CGFloat) -> some View {
        Capsule()
            .fill(control.verticalGradient)
            .opacity(active == control ? 1 : 0.75)
            .frame(width: width, height: height)
            .shadow(color: control.tint.opacity(active == control ? 0.7 : 0.3), radius: active == control ? 10 : 5)
    }

    private func label(_ control: Control) -> some View {
        VStack(spacing: 4) {
            Image(systemName: control == .brightness ? "sun.max.fill" : "speaker.wave.2.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(control.verticalGradient)
            Text(control.title)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }
}
