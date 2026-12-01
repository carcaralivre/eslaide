import AppKit
import SwiftUI

/// The rounded panel that drops down from the menu bar icon.
struct MenuView: View {
    enum Tab: String, CaseIterable { case home = "Início", settings = "Ajustes" }

    @ObservedObject var settings = Settings.shared
    @ObservedObject var state = AppState.shared
    @ObservedObject var updater = Updater.shared
    @State private var tab: Tab
    @State private var poll: Timer?

    init(initialTab: Tab = .home) {
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 14) {
            header
            TabSwitcher(selection: $tab)
            switch tab {
            case .home: home
            case .settings: settingsTab
            }
            footer
        }
        .padding(16)
        .frame(width: 340)
        .fontDesign(.rounded)
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: tab)
        .onAppear {
            state.refresh()
            state.accessibilityGranted = MediaKeys.trusted
            poll?.invalidate()
            poll = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                if state.activeEdge == nil { state.refresh() }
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

    // MARK: Header & footer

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
                .toggleStyle(CapsuleSwitchStyle(width: 46, height: 26))
                .labelsHidden()
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(state.trackpadCount > 0 ? Color(hex: 0x34C77B) : Color(hex: 0xFF6A5C))
                .frame(width: 7, height: 7)
            Text(trackpadStatus)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
            Spacer()
            if case let .available(version) = updater.status, !settings.autoUpdate {
                PillButton(title: "Atualizar para \(version)", prominent: true) { updater.install() }
            }
            PillButton(title: "Sair") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(.horizontal, 4)
    }

    // MARK: Home

    @ViewBuilder
    private var home: some View {
        TrackpadDiagram(settings: settings, active: state.activeEdge, finger: state.finger)
        if !state.accessibilityGranted { permissionCard }
        Card {
            ControlSlider(control: .brightness, value: binding(.brightness))
            ControlSlider(control: .volume, value: binding(.volume))
            if KeyboardBacklight.isAvailable {
                ControlSlider(control: .keyboard, value: binding(.keyboard))
            }
        }
    }

    private var permissionCard: some View {
        Card {
            SettingRow(symbol: "lock.open.fill", color: Color(hex: 0xFF9F0A), title: "Permitir Acessibilidade") {
                EmptyView()
            }
            Caption("Para mostrar o aviso padrão do Mac e manter o ponteiro parado enquanto você desliza.")
            PillButton(title: "Abrir Ajustes", prominent: true, wide: true) {
                MediaKeys.requestPermission()
                MediaKeys.openAccessibilitySettings()
            }
        }
    }

    // MARK: Settings

    @ViewBuilder
    private var settingsTab: some View {
        Card {
            SectionTitle("Bordas")
            ForEach(Edge.allCases) { edge in
                SettingRow(symbol: edge.symbol, color: settings.action(for: edge).color, title: edge.title) {
                    Picker("", selection: Binding(get: { settings.action(for: edge) },
                                                  set: { settings.setAction($0, for: edge) })) {
                        ForEach(EdgeAction.allCases) { action in
                            if action != .keyboard || KeyboardBacklight.isAvailable {
                                Text(action.title).tag(action)
                            }
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
            }
            Divider().padding(.leading, 34)
            SettingRow(symbol: "arrow.left.and.right", color: Color(hex: 0x8E8E93), title: "Largura da borda") {
                Text("\(Int((settings.edgeWidth * 100).rounded()))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: $settings.edgeWidth, in: Settings.edgeWidthRange, step: 0.01)
                .controlSize(.small)
                .tint(Control.volume.tint)
                .padding(.leading, 34)
            SettingRow(symbol: "gauge.with.dots.needle.67percent", color: Color(hex: 0xFF9F0A), title: "Sensibilidade") {
                Text(settings.sensitivityTitle)
                    .foregroundStyle(.secondary)
            }
            Slider(value: $settings.sensitivity, in: 0...1)
                .controlSize(.small)
                .tint(Control.volume.tint)
                .padding(.leading, 34)
            Caption("O brilho muda a tela onde está o cursor. Em monitores que não aceitam controle, a imagem é escurecida.")
        }

        Card {
            SettingRow(symbol: "rectangle.inset.topright.filled", color: Color(hex: 0x0A84FF), title: "Aviso na tela") {
                Picker("", selection: $settings.hudMode) {
                    ForEach(HUDMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }
            Caption(hudCaption)
            Divider().padding(.leading, 34)
            SettingRow(symbol: "speaker.wave.2.fill", color: Color(hex: 0x30B0C7), title: "Som ao mudar o volume") {
                SmallSwitch(isOn: $settings.volumeSound)
            }
        }

        Card {
            SettingRow(symbol: "hand.tap.fill", color: Color(hex: 0xFF5C8A), title: "Vibração") {
                if settings.hapticsEnabled {
                    Picker("", selection: $settings.hapticStrength) {
                        ForEach(HapticStrength.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                SmallSwitch(isOn: $settings.hapticsEnabled)
            }
            SettingRow(symbol: "power", color: Color(hex: 0x34C77B), title: "Abrir ao iniciar o Mac") {
                SmallSwitch(isOn: $settings.launchAtLogin)
            }
            SettingRow(symbol: "sparkles", color: Color(hex: 0xBF5AF2), title: "Introdução") {
                PillButton(title: "Ver de novo") { Onboarding.shared.show() }
            }
            SettingRow(symbol: "arrow.triangle.2.circlepath", color: Color(hex: 0x5E5CE6), title: "Atualizar sozinho") {
                SmallSwitch(isOn: $settings.autoUpdate)
            }
            HStack {
                Caption(updateCaption)
                Spacer()
                if case .available = updater.status {
                    PillButton(title: "Instalar", prominent: true) { updater.install() }
                } else if updater.status != .checking, !isInstalling {
                    PillButton(title: "Procurar agora") { updater.check(userInitiated: true) }
                }
            }
        }
    }

    private var trackpadStatus: String {
        switch state.trackpadCount {
        case 0: return "Trackpad não encontrado"
        case 1: return "Trackpad conectado"
        default: return "\(state.trackpadCount) trackpads conectados"
        }
    }

    private var isInstalling: Bool {
        if case .installing = updater.status { return true }
        return false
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

    private var updateCaption: String {
        let current = "Versão \(Updater.currentVersion)"
        switch updater.status {
        case .idle: return current
        case .checking: return "\(current) · procurando…"
        case .upToDate: return "\(current) · em dia"
        case let .available(v): return "\(current) · \(v) disponível"
        case let .installing(v): return "Instalando \(v)…"
        case let .failed(message): return message
        }
    }
}

// MARK: - Building blocks

extension Edge {
    var symbol: String {
        switch self {
        case .left: return "rectangle.lefthalf.inset.filled"
        case .right: return "rectangle.righthalf.inset.filled"
        case .top: return "rectangle.tophalf.inset.filled"
        }
    }
}

extension EdgeAction {
    var color: Color { control?.tint ?? Color(hex: 0x8E8E93) }
}

struct TabSwitcher: View {
    @Binding var selection: MenuView.Tab
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 4) {
            ForEach(MenuView.Tab.allCases, id: \.self) { tab in
                Text(tab.rawValue)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(selection == tab ? .primary : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        if selection == tab {
                            Capsule()
                                .fill(.background.opacity(0.9))
                                .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                                .matchedGeometryEffect(id: "tab", in: namespace)
                        }
                    }
                    .contentShape(Capsule())
                    .onTapGesture { selection = tab }
            }
        }
        .padding(3)
        .background(Capsule().fill(.primary.opacity(0.07)))
    }
}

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

struct SectionTitle: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }
}

struct Caption: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 34)
    }
}

struct SmallSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle("", isOn: $isOn)
            .toggleStyle(CapsuleSwitchStyle())
            .labelsHidden()
    }
}

/// A rounded switch in the app's gradient, drawn by SwiftUI so it looks the
/// same in the panel, in screenshots and whether or not the app is active.
struct CapsuleSwitchStyle: ToggleStyle {
    var width: CGFloat = 36
    var height: CGFloat = 21

    func makeBody(configuration: Configuration) -> some View {
        let knob = height - 4
        ZStack(alignment: configuration.isOn ? .trailing : .leading) {
            Capsule()
                .fill(configuration.isOn ? AnyShapeStyle(Control.volume.gradient) : AnyShapeStyle(.primary.opacity(0.16)))
                .shadow(color: configuration.isOn ? Control.volume.tint.opacity(0.35) : .clear, radius: 4, y: 1)
            Circle()
                .fill(.white)
                .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                .frame(width: knob, height: knob)
                .padding(2)
        }
        .frame(width: width, height: height)
        .contentShape(Capsule())
        .onTapGesture {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { configuration.isOn.toggle() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(configuration.isOn ? "Ligado" : "Desligado")
        .accessibilityAddTraits(.isButton)
    }
}

struct PillButton: View {
    var title: String
    var prominent = false
    var wide = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(maxWidth: wide ? .infinity : nil)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background {
                    if prominent {
                        Capsule().fill(Control.volume.gradient)
                    } else {
                        Capsule().fill(.primary.opacity(0.08))
                    }
                }
        }
        .buttonStyle(.plain)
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

/// Live picture of the trackpad: the active edges in their colours, and the
/// finger while sliding.
struct TrackpadDiagram: View {
    @ObservedObject var settings: Settings
    var active: Edge?
    var finger: CGPoint
    /// How visible the finger dot is (the demo fades it in and out as it lands and lifts).
    var fingerOpacity: Double = 1
    /// Smooth the dot between updates. Right for the live trackpad, which reports
    /// in bursts; off for the demo, which already moves it every frame.
    var smoothsFinger = true

    private let inset: CGFloat = 8
    private let gap: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let zone = max(12, w * settings.edgeWidth)
            let topZone = zone * 0.9
            let sideTop = inset + (settings.topAction != .none ? topZone + gap : 0)
            let sideHeight = h - inset - sideTop
            let topStart = inset + (settings.leftAction != .none ? zone + gap : 0)
            let topEnd = w - inset - (settings.rightAction != .none ? zone + gap : 0)

            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(colors: [.primary.opacity(0.07), .primary.opacity(0.03)],
                                         startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.primary.opacity(0.1), lineWidth: 1)

                if let c = settings.leftAction.control {
                    zoneShape(c, edge: .left, width: zone, height: sideHeight)
                        .position(x: inset + zone / 2, y: sideTop + sideHeight / 2)
                    label(c).position(x: inset + zone + 30, y: sideTop + sideHeight / 2)
                }
                if let c = settings.rightAction.control {
                    zoneShape(c, edge: .right, width: zone, height: sideHeight)
                        .position(x: w - inset - zone / 2, y: sideTop + sideHeight / 2)
                    label(c).position(x: w - inset - zone - 30, y: sideTop + sideHeight / 2)
                }
                if let c = settings.topAction.control {
                    zoneShape(c, edge: .top, width: topEnd - topStart, height: topZone)
                        .position(x: (topStart + topEnd) / 2, y: inset + topZone / 2)
                    label(c).position(x: w / 2, y: inset + topZone + 22)
                }

                VStack(spacing: 3) {
                    Image(systemName: "hand.point.up.left.fill")
                        .font(.system(size: 14))
                    Text("Deslize ao longo\nde uma borda")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.tertiary)
                .offset(y: 16)
                .opacity(active == nil ? 1 : 0.3)

                if let active, let control = settings.action(for: active).control {
                    let point: CGPoint = {
                        switch active {
                        case .left: return CGPoint(x: inset + zone / 2, y: sideTop + (1 - finger.y) * sideHeight)
                        case .right: return CGPoint(x: w - inset - zone / 2, y: sideTop + (1 - finger.y) * sideHeight)
                        case .top: return CGPoint(x: topStart + finger.x * (topEnd - topStart), y: inset + topZone / 2)
                        }
                    }()
                    Circle()
                        .fill(.white)
                        .frame(width: 16, height: 16)
                        .shadow(color: control.tint, radius: 8)
                        .shadow(color: control.tint.opacity(0.6), radius: 16)
                        .scaleEffect(0.6 + 0.4 * fingerOpacity)
                        .opacity(fingerOpacity)
                        .position(point)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.25, dampingFraction: 0.85), value: active)
            .animation(smoothsFinger ? .interactiveSpring() : nil, value: finger)
            .animation(.spring(response: 0.3), value: settings.edgeWidth)
        }
        .frame(height: 160)
        .saturation(settings.enabled ? 1 : 0)
        .opacity(settings.enabled ? 1 : 0.6)
    }

    private func zoneShape(_ control: Control, edge: Edge, width: CGFloat, height: CGFloat) -> some View {
        Capsule()
            .fill(edge.isVertical ? control.verticalGradient : control.gradient)
            .opacity(active == edge ? 1 : 0.75)
            .frame(width: width, height: height)
            .shadow(color: control.tint.opacity(active == edge ? 0.7 : 0.3), radius: active == edge ? 10 : 5)
    }

    private func label(_ control: Control) -> some View {
        VStack(spacing: 3) {
            Image(systemName: control.symbol(for: 1))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(control.verticalGradient)
            Text(control.shortTitle)
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }
}

extension Control {
    var shortTitle: String { self == .keyboard ? "Teclado" : title }
}
