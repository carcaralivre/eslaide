import AppKit
import ServiceManagement
import SwiftUI

/// The rounded panel that drops down from the menu bar icon.
struct MenuView: View {
    enum Tab: String, CaseIterable { case home = "Início", settings = "Ajustes" }

    /// Debug aid: posting this with a `Tab` switches to it (see `--open-panel`).
    static let debugTab = Notification.Name("eslaide.debug.tab")

    @ObservedObject var settings = Settings.shared
    @ObservedObject var state = AppState.shared
    @ObservedObject var updater = Updater.shared
    @State private var tab: Tab
    @State private var poll: Timer?

    @ObservedObject var layout = PanelLayout.shared
    /// Measured heights, to scroll only when the tab doesn't fit on screen.
    @State private var contentHeight: CGFloat = 0
    @State private var topHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0
    /// The menu bar window this panel lives in.
    @State private var window: NSWindow?

    static let width: CGFloat = 360
    private static let padding: CGFloat = 16
    private static let spacing: CGFloat = 14

    init(initialTab: Tab = .home) {
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: Self.spacing) {
            VStack(spacing: Self.spacing) {
                header
                TabSwitcher(selection: $tab)
            }
            .readHeight { topHeight = $0 }
            content
            footer
                .readHeight { footerHeight = $0 }
        }
        .padding(Self.padding)
        .frame(width: Self.width)
        .fontDesign(.rounded)
        .background(WindowReader { found in
            if window !== found { window = found }
            place(on: found?.screen)
        })
        .readHeight { fitWindow(toHeight: $0) }
        .onAppear {
            place(on: window?.screen ?? NSScreen.main)
            state.refresh()
            state.accessibilityGranted = MediaKeys.trusted
            settings.refreshLoginItem()
            poll?.invalidate()
            poll = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                if state.activeEdge == nil { state.refresh() }
            }
        }
        .onDisappear {
            poll?.invalidate()
            poll = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeScreenNotification)) { note in
            if let window, note.object as? NSWindow === window { place(on: window.screen) }
        }
        .onReceive(NotificationCenter.default.publisher(for: MenuView.debugTab)) { note in
            if let t = note.object as? Tab { tab = t }
        }
    }

    /// Adapts to the screen the panel opened on.
    private func place(on screen: NSScreen?) {
        guard let screen else { return }
        // Room below the menu bar; a tab taller than this scrolls.
        let height = screen.visibleFrame.height - 12
        if layout.maxHeight != height { layout.maxHeight = height }
        if let display = screen.displayID, state.panelDisplay != display {
            state.panelDisplay = display
            Displays.rereadLevel(of: display)
            state.refresh()
        }
    }

    /// Says which display it is when there is more than one.
    private var brightnessTitle: String {
        guard !state.frozen, NSScreen.screens.count > 1 else { return Control.brightness.title }
        return "\(Control.brightness.title) · \(Displays.name(of: state.brightnessDisplay))"
    }

    /// The panel grows with each tab. Only if a tab is taller than the screen
    /// does it scroll, with the scroll bar showing.
    @ViewBuilder private var content: some View {
        if let available = availableContentHeight, contentHeight > available {
            ScrollView(.vertical) { tabContent }
                .scrollIndicators(.visible)
                .frame(height: available)
        } else {
            tabContent
        }
    }

    private var availableContentHeight: CGFloat? {
        guard let max = layout.maxHeight, topHeight > 0, footerHeight > 0 else { return nil }
        return max - topHeight - footerHeight - 2 * Self.padding - 2 * Self.spacing
    }

    private var tabContent: some View {
        VStack(spacing: Self.spacing) {
            switch tab {
            case .home: home
            case .settings: settingsTab
            }
        }
        .readHeight { contentHeight = $0 }
    }

    /// The menu bar window grows with its content but never shrinks back; left
    /// alone, going from Ajustes to Início leaves the short tab floating in a
    /// tall window. This shrinks it to fit, keeping the top edge under the icon.
    private func fitWindow(toHeight height: CGFloat) {
        guard let window, height > 0, abs(window.frame.height - height) > 0.5 else { return }
        var frame = window.frame
        frame.origin.y = frame.maxY - height
        frame.size.height = height
        window.setFrame(frame, display: true)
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
            Toggle("Deslizar nas bordas", isOn: $settings.enabled)
                .toggleStyle(CapsuleSwitchStyle(width: 46, height: 26))
                .labelsHidden()
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(trackpadColor)
                .frame(width: 7, height: 7)
            Text(trackpadStatus)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
            Spacer()
            if case let .available(version) = updater.status {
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
            .accessibilityHidden(true)
        if !state.accessibilityGranted { permissionCard }
        Card {
            ControlSlider(control: .brightness, title: brightnessTitle, value: binding(.brightness))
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
                MediaKeys.askForPermission()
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
                    Picker(edge.title, selection: Binding(get: { settings.action(for: edge) },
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
            SettingRow(symbol: "arrow.left.and.right", color: Color(hex: 0x8E8E93), title: "Largura") {
                InlineSlider(title: "Largura da borda", value: $settings.edgeWidth, range: Settings.edgeWidthRange, step: 0.01,
                             label: "\(Int((settings.edgeWidth * 100).rounded()))%")
            }
            SettingRow(symbol: "gauge.with.dots.needle.67percent", color: Color(hex: 0xFF9F0A), title: "Sensibilidade") {
                InlineSlider(title: "Sensibilidade", value: $settings.sensitivity, range: 0...1, label: settings.sensitivityTitle)
            }
            Caption("O brilho segue a tela onde está o cursor.")
        }

        Card {
            SettingRow(symbol: "rectangle.inset.topright.filled", color: Color(hex: 0x0A84FF), title: "Aviso na tela") {
                Picker("Aviso na tela", selection: $settings.hudMode) {
                    ForEach(HUDMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }
            Caption(hudCaption)
            Divider().padding(.leading, 34)
            SettingRow(symbol: "speaker.wave.2.fill", color: Color(hex: 0x30B0C7), title: "Som ao mudar o volume") {
                SmallSwitch("Som ao mudar o volume", isOn: $settings.volumeSound)
            }
        }

        Card {
            SettingRow(symbol: "hand.tap.fill", color: Color(hex: 0xFF5C8A), title: "Vibração") {
                if settings.hapticsEnabled {
                    Picker("Força da vibração", selection: $settings.hapticStrength) {
                        ForEach(HapticStrength.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                SmallSwitch("Vibração", isOn: $settings.hapticsEnabled)
            }
            SettingRow(symbol: "power", color: Color(hex: 0x34C77B), title: "Abrir ao iniciar o Mac") {
                SmallSwitch("Abrir ao iniciar o Mac", isOn: Binding(get: { settings.launchAtLogin },
                                                                    set: { settings.setLaunchAtLogin($0) }))
            }
            if settings.loginItemNeedsApproval {
                HStack {
                    Caption("Falta aprovar o Eslaide nos Itens de Início do macOS.")
                    Spacer()
                    PillButton(title: "Aprovar") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            SettingRow(symbol: "sparkles", color: Color(hex: 0xBF5AF2), title: "Introdução") {
                PillButton(title: "Ver de novo") { Onboarding.shared.show() }
            }
            SettingRow(symbol: "arrow.triangle.2.circlepath", color: Color(hex: 0x5E5CE6), title: "Atualizar sozinho") {
                SmallSwitch("Atualizar sozinho", isOn: $settings.autoUpdate)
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

    private var trackpadColor: Color {
        guard settings.enabled else { return Color(hex: 0x8E8E93) }
        return state.trackpadCount > 0 ? Color(hex: 0x34C77B) : Color(hex: 0xFF6A5C)
    }

    private var trackpadStatus: String {
        guard settings.enabled else { return "Trackpad em pausa" }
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
            return "Usa o do Vorssaint quando ele estiver aberto."
        case .system:
            return "O aviso padrão do Mac. Em monitores externos, o do Eslaide."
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

/// A short slider that sits on the same line as its setting, with its value.
struct InlineSlider: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double?
    var label: String

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let step {
                    Slider(value: $value, in: range, step: step)
                } else {
                    Slider(value: $value, in: range)
                }
            }
            .controlSize(.small)
            .tint(Control.volume.tint)
            .frame(width: 84)
            .accessibilityLabel(title)
            .accessibilityValue(label)
            Text(label)
                .accessibilityHidden(true)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 46, alignment: .trailing)
        }
    }
}

/// Finds the window a SwiftUI view is in.
private struct WindowReader: NSViewRepresentable {
    var onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { onWindow(view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { onWindow(view.window) }
    }
}

/// Where the panel may grow to; set when the panel appears.
final class PanelLayout: ObservableObject {
    static let shared = PanelLayout()
    /// Tallest the whole panel may be (the screen below the menu bar), or nil
    /// when not shown in a panel (README images).
    @Published var maxHeight: CGFloat?
}

private struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

extension View {
    /// Reports this view's height as it lays out.
    func readHeight(_ onChange: @escaping (CGFloat) -> Void) -> some View {
        background(GeometryReader { Color.clear.preference(key: HeightKey.self, value: $0.size.height) })
            .onPreferenceChange(HeightKey.self, perform: onChange)
    }
}

struct TabSwitcher: View {
    @Binding var selection: MenuView.Tab
    /// Where the sliding capsule is. Kept apart from `selection` so only the
    /// capsule animates: switching tabs also resizes the panel, and animating
    /// the whole switcher made the labels drift to their new spot.
    @State private var indicator: MenuView.Tab?

    private let gap: CGFloat = 4

    var body: some View {
        HStack(spacing: gap) {
            ForEach(MenuView.Tab.allCases, id: \.self) { tab in
                Button { selection = tab } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(selection == tab ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .background(alignment: .leading) {
            GeometryReader { geo in
                let width = (geo.size.width - gap) / 2
                Capsule()
                    .fill(.background.opacity(0.9))
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                    .frame(width: width, height: geo.size.height)
                    .offset(x: (indicator ?? selection) == .home ? 0 : width + gap)
            }
        }
        .padding(3)
        .background(Capsule().fill(.primary.opacity(0.07)))
        .onAppear { indicator = selection }
        .onChange(of: selection) { newValue in
            withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { indicator = newValue }
        }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(13)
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
    var title: String
    @Binding var isOn: Bool

    /// - Parameter title: read by VoiceOver; the row already shows it.
    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Toggle(title, isOn: $isOn)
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
        Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { configuration.isOn.toggle() }
        } label: {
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
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
        }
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
                        Capsule().fill(LinearGradient.button)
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
                .lineLimit(1)
            Spacer(minLength: 6)
            accessory
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
        }
    }
}

/// A Control Center–style capsule slider you can drag, or move with the arrow
/// keys when macOS keyboard navigation is on.
struct ControlSlider: View {
    var control: Control
    var title: String?
    @Binding var value: Double

    private func step(by steps: Double) {
        value = max(0, min(1, ((value * 16).rounded() + steps) / 16))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title ?? control.title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .lineLimit(1)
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
                    // Dark: white all but disappears on the light end of the gradients.
                    Image(systemName: control.symbol(for: value))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.black.opacity(0.7))
                        .frame(width: h, height: h)
                }
                .contentShape(Capsule())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { g in
                        let v = Double((g.location.x - h / 2) / (geo.size.width - h))
                        let stepped = (max(0.0, min(1.0, v)) * 16).rounded() / 16
                        if stepped != value { value = stepped }
                    }
                )
            }
            .frame(height: 28)
        }
        .focusable(NSApp.isFullKeyboardAccessEnabled)
        .onMoveCommand { direction in
            switch direction {
            case .left, .down: step(by: -1)
            case .right, .up: step(by: 1)
            @unknown default: break
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title ?? control.title)
        .accessibilityValue("\(Int((value * 100).rounded()))%")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(by: 1)
            case .decrement: step(by: -1)
            @unknown default: break
            }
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
            let sideTop = inset + (settings.action(for: .top) != .none ? topZone + gap : 0)
            let sideHeight = h - inset - sideTop
            let topStart = inset + (settings.action(for: .left) != .none ? zone + gap : 0)
            let topEnd = w - inset - (settings.action(for: .right) != .none ? zone + gap : 0)

            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(colors: [.primary.opacity(0.07), .primary.opacity(0.03)],
                                         startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.primary.opacity(0.1), lineWidth: 1)

                if let c = settings.action(for: .left).control {
                    zoneShape(c, edge: .left, width: zone, height: sideHeight)
                        .position(x: inset + zone / 2, y: sideTop + sideHeight / 2)
                    label(c).position(x: inset + zone + 30, y: sideTop + sideHeight / 2)
                }
                if let c = settings.action(for: .right).control {
                    zoneShape(c, edge: .right, width: zone, height: sideHeight)
                        .position(x: w - inset - zone / 2, y: sideTop + sideHeight / 2)
                    label(c).position(x: w - inset - zone - 30, y: sideTop + sideHeight / 2)
                }
                if let c = settings.action(for: .top).control {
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
