import AppKit
import IOKit
import MTBridge

/// Live state shown in the menu bar panel.
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var volume: Double = 0
    @Published var muted = false
    /// Brightness of `brightnessDisplay` (or the display being slid right now).
    @Published var brightness: Double = 0
    /// The display the panel is open on.
    @Published var panelDisplay: CGDirectDisplayID?
    @Published var keyboard: Double = 0
    @Published var trackpadCount = 0
    /// The edge being slid right now, and where the finger is (0…1, origin bottom-left).
    @Published var activeEdge: Edge?
    @Published var finger = CGPoint(x: 0.5, y: 0.5)
    /// Accessibility permission: needed for the system HUD and to hold the pointer still.
    @Published var accessibilityGranted = MediaKeys.trusted

    /// Set by the README image generator so demo levels aren't overwritten.
    var frozen = false

    /// The display the panel shows and changes the brightness of.
    var brightnessDisplay: CGDirectDisplayID {
        if let panelDisplay, Displays.online.contains(panelDisplay) { return panelDisplay }
        return Displays.builtIn
    }

    func refresh() {
        guard !frozen else { return }
        if let v = SystemVolume.current() {
            volume = Double(v.level)
            muted = v.muted
        }
        if let b = Displays.brightness(of: brightnessDisplay) {
            brightness = b
        }
        if let k = KeyboardBacklight.level() {
            keyboard = k
        }
    }

    /// The level shown for a control, with volume reading 0 while muted.
    func value(of control: Control) -> Double {
        switch control {
        case .volume: return muted ? 0 : volume
        case .brightness: return brightness
        case .keyboard: return keyboard
        }
    }

    /// Sets a level directly (no HUD). With `applyToSystem: false` only the
    /// displayed value changes, for when the system keys already did the work.
    func set(_ control: Control, to value: Double, display: CGDirectDisplayID? = nil,
             applyToSystem: Bool = true, feedback: Bool = false) {
        let v = max(0, min(1, value))
        switch control {
        case .volume:
            volume = v
            muted = v <= 0.001
            if applyToSystem { SystemVolume.set(Float(v), feedback: feedback) }
        case .brightness:
            brightness = v
            if applyToSystem { Displays.setBrightness(v, of: display ?? brightnessDisplay) }
        case .keyboard:
            keyboard = v
            if applyToSystem { KeyboardBacklight.set(v) }
        }
    }
}

private extension Finger {
    init(_ t: ESTouch) {
        self.init(id: t.identifier, x: t.normalized.position.x, y: t.normalized.position.y,
                  size: t.size, major: t.majorAxis, minor: t.minorAxis)
    }
}

/// Turns raw trackpad frames into edge slides.
///
/// A slide only starts when a single finger lands inside an edge and then moves
/// along it: up/down on the side edges, left/right on the top edge. Dragging the
/// pointer onto an edge, moving across it, or using two fingers never changes
/// anything. Once a slide has started it follows that finger anywhere on the
/// trackpad until it lifts, and the pointer stays put.
final class TouchEngine {
    static let shared = TouchEngine()

    /// Steps across the full range, like the keyboard keys.
    private let steps = 16.0

    private struct Slide {
        let id: Int32
        let edge: Edge
        let control: Control
        /// Trackpad the slide is on, for haptics.
        let device: Int32
        var anchor: Float
        var anchorValue: Double
        var lastStep: Int
        /// Press the system keys (system HUD) instead of setting levels directly.
        let usesKeys: Bool
        /// Show Eslaide's own level: macOS has none for external monitors.
        let showsHUD: Bool
        let display: CGDirectDisplayID
    }

    private enum Phase {
        case idle
        /// Fingers are down but this touch sequence can never become a slide.
        case ignored
        /// A finger on an edge, and where the pointer was when it landed.
        case candidate(SlideCandidate, cursor: CGPoint)
        case sliding(Slide)
    }

    private var phase: Phase = .idle
    /// The trackpad the current touch sequence is on; frames from others are ignored.
    private var activeDevice: Int32?
    private var lastFrame = Date()
    private var restartWork: DispatchWorkItem?
    private var notifyPort: IONotificationPortRef?
    private var watchdog: Timer?

    /// Used from the trackpads' threads, under the lock.
    private static var gate = newGate()
    private static let gateLock = NSLock()
    private static func newGate() -> FrameGate { FrameGate(width: Float(Settings.edgeWidthRange.upperBound)) }

    private let state = AppState.shared
    private let settings = Settings.shared

    // MARK: Lifecycle

    func start() {
        phase = .idle
        activeDevice = nil
        CursorLock.prepare()
        Self.gateLock.lock()
        Self.gate = Self.newGate()
        Self.gateLock.unlock()
        let count = ESMultitouchStart { device, touches, count, _ in
            // 3 = make touch, 4 = touching. Hover and lift-off are ignored.
            let down = UnsafeBufferPointer(start: touches, count: touches == nil ? 0 : Int(count))
                .lazy.filter { $0.state == 3 || $0.state == 4 }
            TouchEngine.gateLock.lock()
            let passes = TouchEngine.gate.lets(down.first.map(Finger.init), count: down.count, from: device)
            TouchEngine.gateLock.unlock()
            guard passes else { return }
            let fingers = down.map(Finger.init) as [Finger]
            DispatchQueue.main.async { TouchEngine.shared.handle(device: device, fingers) }
        }
        state.trackpadCount = Int(count)
        let external = (0..<count).filter { !ESMultitouchIsBuiltIn($0) }.count
        DebugLog.write("listening to \(count) trackpad(s), \(external) external")
        watchForTrackpads()
    }

    /// Finds the trackpads again. Does nothing while paused.
    func restart() {
        guard settings.enabled else { return }
        finishSlide()
        start()
    }

    /// Restarts listening when a trackpad (like a Magic Trackpad) connects or
    /// disconnects. Debounced: a Bluetooth trackpad can appear in several steps.
    private func scheduleRestart() {
        restartWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isSliding else { self?.scheduleRestart(); return }
            self.restart()
        }
        restartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func watchForTrackpads() {
        guard notifyPort == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        IONotificationPortSetDispatchQueue(port, .main)

        let callback: IOServiceMatchingCallback = { _, iterator in
            TouchEngine.drain(iterator)
            TouchEngine.shared.scheduleRestart()
        }
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            if IOServiceAddMatchingNotification(port, type, IOServiceMatching("AppleMultitouchDevice"),
                                                callback, nil, &iterator) == KERN_SUCCESS {
                // Arms the notification; the devices already present are skipped.
                TouchEngine.drain(iterator)
            }
        }
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            IOObjectRelease(entry)
        }
    }

    func stop() {
        finishSlide()
        phase = .idle
        ESMultitouchStop()
    }

    var isSliding: Bool {
        if case .sliding = phase { return true }
        return false
    }

    // MARK: Frames

    private func handle(device: Int32, _ fingers: [Finger]) {
        // One trackpad at a time: while a touch is in progress on one, the
        // others (and their empty frames) don't count.
        if let activeDevice, activeDevice != device { return }
        lastFrame = Date()

        if fingers.isEmpty {
            finishSlide()
            phase = .idle
            activeDevice = nil
            return
        }

        switch phase {
        case .idle:
            activeDevice = device
            guard settings.enabled, fingers.count == 1, let f = fingers.first else {
                phase = .ignored
                return
            }
            let edges = Edge.containing(x: f.x, y: f.y, width: Float(settings.edgeWidth))
                .filter { settings.action(for: $0) != .none }
            guard !edges.isEmpty else {
                phase = .ignored
                return
            }
            if TypingGuard.isTyping {
                DebugLog.write("edge touch ignored: typing \(Self.describe(f))")
                phase = .ignored
                return
            }
            if edges.contains(where: { settings.action(for: $0) == .brightness }) {
                Displays.rereadLevel(of: Displays.at(CursorLock.position))
            }
            DebugLog.write("edge touch \(edges.map(\.rawValue).joined(separator: "+")) \(Self.describe(f))")
            phase = .candidate(SlideCandidate(start: f, edges: edges), cursor: CursorLock.position)

        case .ignored:
            return

        case let .candidate(candidate, cursor):
            switch candidate.verdict(for: fingers) {
            case .waiting:
                return
            case .rejected:
                phase = .ignored
            case .palm:
                if let f = fingers.first { DebugLog.write("palm rejected: \(Self.describe(f))") }
                phase = .ignored
            case .slide(let edge):
                // A button held down means a click-drag (selecting text, moving a window).
                if let f = fingers.first, !Self.isButtonDown {
                    beginSlide(edge: edge, finger: f, cursor: cursor)
                } else {
                    phase = .ignored
                }
            }

        case let .sliding(slide):
            // Other fingers are ignored, and so is where this one wanders.
            guard let f = fingers.first(where: { $0.id == slide.id }) else {
                finishSlide()
                phase = .ignored
                return
            }
            update(slide, finger: f)
        }
    }

    private static var isButtonDown: Bool {
        [CGMouseButton.left, .right, .center].contains {
            CGEventSource.buttonState(.combinedSessionState, button: $0)
        }
    }

    // MARK: Sliding

    private func beginSlide(edge: Edge, finger: Finger, cursor: CGPoint) {
        guard let control = settings.action(for: edge).control else {
            phase = .ignored
            return
        }

        state.refresh()
        state.accessibilityGranted = MediaKeys.trusted

        let display = control == .brightness ? Displays.at(cursor) : Displays.builtIn
        // A monitor plugged in just now: not known yet how to reach it.
        if control == .brightness, Displays.method(for: display) == nil {
            phase = .ignored
            return
        }
        let systemHandles = control != .brightness || Displays.isBuiltIn(display)
        let usesKeys = state.accessibilityGranted && settings.usesSystemKeys && systemHandles

        let value: Double
        switch control {
        case .volume:
            // The keys unmute at the stored level, so start from there in key mode.
            value = usesKeys ? state.volume : state.value(of: .volume)
        case .brightness:
            value = Displays.brightness(of: display) ?? 0.5
            state.brightness = value
        case .keyboard:
            value = state.keyboard
        }

        DebugLog.write("slide \(edge.rawValue) starts \(Self.describe(finger))")
        CursorLock.lock(at: cursor)
        let coordinate = edge.isVertical ? finger.y : finger.x
        phase = .sliding(Slide(id: finger.id, edge: edge, control: control, device: activeDevice ?? 0,
                               anchor: coordinate,
                               anchorValue: value, lastStep: Int((value * steps).rounded()),
                               usesKeys: usesKeys,
                               showsHUD: !systemHandles && settings.usesSystemKeys, display: display))
        state.activeEdge = edge
        state.finger = CGPoint(x: Double(finger.x), y: Double(finger.y))
        startWatchdog()
    }

    private func update(_ slide: Slide, finger: Finger) {
        var slide = slide
        let coordinate = slide.edge.isVertical ? finger.y : finger.x
        // Fraction of the trackpad that covers 0 → 100 %, from the sensitivity setting.
        let travel = slide.edge.isVertical ? settings.verticalTravel : settings.horizontalTravel
        var raw = slide.anchorValue + Double((coordinate - slide.anchor) / travel)

        // Pushing past either end re-anchors, so reversing responds at once.
        if raw > 1 || raw < 0 {
            raw = max(0, min(1, raw))
            slide.anchor = coordinate
            slide.anchorValue = raw
        }

        let step = Int((raw * steps).rounded())
        if step != slide.lastStep {
            let value = Double(step) / steps
            if slide.usesKeys {
                // The system moves the level one step per key and shows its own HUD.
                MediaKeys.press(slide.control, up: step > slide.lastStep, times: abs(step - slide.lastStep))
                state.set(slide.control, to: value, applyToSystem: false)
            } else {
                state.set(slide.control, to: value, display: slide.display,
                          feedback: slide.control == .volume && settings.volumeSound)
                if slide.showsHUD { LevelHUD.show(slide.control, level: value, on: slide.display) }
            }
            if step == 0 || step == Int(steps) {
                Haptics.limit(on: slide.device)
            } else {
                Haptics.tick(on: slide.device)
            }
            slide.lastStep = step
        }

        CursorLock.hold()
        state.finger = CGPoint(x: Double(finger.x), y: Double(finger.y))
        phase = .sliding(slide)
    }

    private func finishSlide() {
        guard case .sliding = phase else { return }
        CursorLock.unlock()
        watchdog?.invalidate()
        watchdog = nil
        state.activeEdge = nil
    }

    /// Contact size for the log, to calibrate palm rejection.
    private static func describe(_ f: Finger) -> String {
        String(format: "size=%.2f major=%.2f minor=%.2f", f.size, f.major, f.minor)
    }

    /// If the trackpad goes quiet mid-slide (sleep, disconnect), give the pointer back.
    private func startWatchdog() {
        watchdog?.invalidate()
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            if Date().timeIntervalSince(self.lastFrame) > 0.6 {
                self.finishSlide()
                self.phase = .idle
                self.activeDevice = nil
            }
        }
    }
}
