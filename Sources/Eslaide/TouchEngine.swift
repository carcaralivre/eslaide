import AppKit
import IOKit
import MTBridge

/// Live state shown in the menu bar panel.
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var volume: Double = 0
    @Published var muted = false
    /// Built-in display brightness (or the display being slid right now).
    @Published var brightness: Double = 0
    @Published var keyboard: Double = 0
    @Published var trackpadCount = 0
    /// The edge being slid right now, and where the finger is (0…1, origin bottom-left).
    @Published var activeEdge: Edge?
    @Published var finger = CGPoint(x: 0.5, y: 0.5)
    /// Accessibility permission: needed for the system HUD and to hold the pointer still.
    @Published var accessibilityGranted = MediaKeys.trusted

    /// Set by the README image generator so demo levels aren't overwritten.
    var frozen = false

    func refresh() {
        guard !frozen else { return }
        if let v = SystemVolume.current() {
            volume = Double(v.level)
            muted = v.muted
        }
        if let b = Displays.brightness(of: Displays.builtIn) {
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
            if applyToSystem { Displays.setBrightness(v, of: display ?? Displays.builtIn) }
        case .keyboard:
            keyboard = v
            if applyToSystem { KeyboardBacklight.set(v) }
        }
    }
}

/// A finger sample copied out of the MultitouchSupport callback.
struct Finger {
    let id: Int32
    let x: Float
    let y: Float
    /// Contact size as the trackpad reports it: total pressure area and the
    /// ellipse axes. A palm is much bigger than a fingertip.
    var size: Float = 0
    var major: Float = 0
    var minor: Float = 0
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
    /// The trackpad is wider than tall: the top edge gets a taller band so it
    /// feels as wide as the side edges under the finger.
    private let topBandScale: Float = 1.6
    /// Movement along the edge needed before a slide engages.
    private let engageDistance: Float = 0.018
    /// Movement across the edge that rules a touch out.
    private let rejectDistance: Float = 0.05

    private struct Candidate {
        let id: Int32
        let edges: [Edge]
        let startX: Float
        let startY: Float
        let cursor: CGPoint
        /// Biggest contact seen so far, for palm rejection.
        var maxMajor: Float = 0
        var maxSize: Float = 0
    }

    // Palm rejection, calibrated on a MacBook trackpad: fingertips measured
    // major axis 8.9–12.4 and size 0.4–1.2 when a slide starts; palms resting
    // on the edge measured major 18.6–25.2 and size 1.8–5.2. A touch this big
    // before the slide engages is a palm, not a finger.
    private let palmMajorAxis: Float = 15.5
    private let palmSize: Float = 2.5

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
        let display: CGDirectDisplayID
    }

    private enum Phase {
        case idle
        /// Fingers are down but this touch sequence can never become a slide.
        case ignored
        case candidate(Candidate)
        case sliding(Slide)
    }

    private var phase: Phase = .idle
    /// The trackpad the current touch sequence is on; frames from others are ignored.
    private var activeDevice: Int32?
    private var lastFrame = Date()
    private var restartWork: DispatchWorkItem?
    private var notifyPort: IONotificationPortRef?
    private var watchdog: Timer?

    private let state = AppState.shared
    private let settings = Settings.shared

    // MARK: Lifecycle

    func start() {
        phase = .idle
        activeDevice = nil
        CursorLock.prepare()
        let count = ESMultitouchStart { device, touches, count, _ in
            var fingers: [Finger] = []
            if let touches {
                fingers.reserveCapacity(Int(count))
                for i in 0..<Int(count) {
                    let t = touches[i]
                    // 3 = make touch, 4 = touching. Hover and lift-off are ignored.
                    guard t.state == 3 || t.state == 4 else { continue }
                    fingers.append(Finger(id: t.identifier, x: t.normalized.position.x, y: t.normalized.position.y,
                                          size: t.size, major: t.majorAxis, minor: t.minorAxis))
                }
            }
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
            let edges = self.edges(atX: f.x, y: f.y)
            guard !edges.isEmpty else {
                phase = .ignored
                return
            }
            if TypingGuard.isTyping {
                DebugLog.write("edge touch ignored: typing \(Self.describe(f))")
                phase = .ignored
                return
            }
            DebugLog.write("edge touch \(edges.map(\.rawValue).joined(separator: "+")) \(Self.describe(f))")
            phase = .candidate(Candidate(id: f.id, edges: edges, startX: f.x, startY: f.y, cursor: CursorLock.position))

        case .ignored:
            return

        case var .candidate(c):
            guard fingers.count == 1, let f = fingers.first, f.id == c.id else {
                phase = .ignored
                return
            }
            c.maxMajor = max(c.maxMajor, f.major)
            c.maxSize = max(c.maxSize, f.size)
            if c.maxMajor >= palmMajorAxis || c.maxSize >= palmSize {
                DebugLog.write(String(format: "palm rejected: major=%.2f size=%.2f", c.maxMajor, c.maxSize))
                phase = .ignored
                return
            }
            phase = .candidate(c)
            let dx = abs(f.x - c.startX)
            let dy = abs(f.y - c.startY)
            let side = c.edges.first { $0.isVertical }
            let top = c.edges.contains(.top) ? Edge.top : nil

            if dy >= engageDistance && dy >= dx {
                if let side { beginSlide(edge: side, finger: f, cursor: c.cursor) }
                else if dy >= rejectDistance { phase = .ignored }
            } else if dx >= engageDistance && dx > dy {
                if let top { beginSlide(edge: top, finger: f, cursor: c.cursor) }
                else if dx >= rejectDistance { phase = .ignored }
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

    /// Edges whose band contains this point and that have an action assigned.
    private func edges(atX x: Float, y: Float) -> [Edge] {
        let width = Float(settings.edgeWidth)
        var result: [Edge] = []
        if x <= width, settings.leftAction != .none { result.append(.left) }
        if x >= 1 - width, settings.rightAction != .none { result.append(.right) }
        if y >= 1 - width * topBandScale, settings.topAction != .none { result.append(.top) }
        return result
    }

    // MARK: Sliding

    private func beginSlide(edge: Edge, finger: Finger, cursor: CGPoint) {
        guard let control = settings.action(for: edge).control else {
            phase = .ignored
            return
        }

        state.refresh()
        state.accessibilityGranted = MediaKeys.trusted

        let display = control == .brightness ? Self.display(at: cursor) : Displays.builtIn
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
                               usesKeys: usesKeys, display: display))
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

    private static func display(at point: CGPoint) -> CGDirectDisplayID {
        var id: CGDirectDisplayID = 0
        var count: UInt32 = 0
        if CGGetDisplaysWithPoint(point, 1, &id, &count) == .success, count > 0 { return id }
        return Displays.builtIn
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
