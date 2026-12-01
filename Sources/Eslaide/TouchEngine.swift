import AppKit
import MTBridge

/// Live state shown in the menu bar panel.
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var volume: Double = 0
    @Published var muted = false
    @Published var brightness: Double = 0
    @Published var trackpadCount = 0
    /// The edge being slid right now, and where the finger is (0 bottom … 1 top).
    @Published var activeControl: Control?
    @Published var fingerY: Double = 0
    /// Accessibility permission: needed for the system HUD and to hold the pointer still.
    @Published var accessibilityGranted = MediaKeys.trusted

    func refresh() {
        if let v = SystemVolume.current() {
            volume = Double(v.level)
            muted = v.muted
        }
        if let b = SystemBrightness.current() {
            brightness = Double(b)
        }
    }

    func value(of control: Control) -> Double {
        control == .volume ? (muted ? 0 : volume) : brightness
    }

    /// Sets a level directly (no HUD). With `applyToSystem: false` only the
    /// displayed value changes, for when the system keys already did the work.
    func set(_ control: Control, to value: Double, applyToSystem: Bool = true, feedback: Bool = false) {
        let v = max(0, min(1, value))
        switch control {
        case .volume:
            volume = v
            muted = v <= 0.001
            if applyToSystem { SystemVolume.set(Float(v), feedback: feedback) }
        case .brightness:
            brightness = v
            if applyToSystem { SystemBrightness.set(Float(v)) }
        }
    }
}

/// A finger sample copied out of the MultitouchSupport callback.
struct Finger {
    let id: Int32
    let x: Float
    let y: Float
}

/// Turns raw trackpad frames into edge slides.
///
/// A slide only starts when a single finger lands inside an edge and then moves
/// mostly up or down. Dragging the pointer onto an edge, swiping sideways, or
/// using two fingers never changes anything. Once a slide has started it follows
/// that finger anywhere on the trackpad until it lifts, and the pointer stays put.
final class TouchEngine {
    static let shared = TouchEngine()

    /// Steps across the full range, like the keyboard keys.
    private let steps = 16.0
    /// Fraction of the trackpad height that covers 0 → 100 %.
    private let travel: Float = 0.6
    /// Vertical movement needed before a slide engages.
    private let engageDistance: Float = 0.018
    /// Sideways movement that rules a touch out, if it beats the vertical movement.
    private let rejectDistance: Float = 0.05

    private enum Phase {
        case idle
        /// Fingers are down but this touch sequence can never become a slide.
        case ignored
        case candidate(id: Int32, control: Control, startX: Float, startY: Float, cursor: CGPoint)
        case sliding(id: Int32, control: Control, anchorY: Float, anchorValue: Double, lastStep: Int)
    }

    private var phase: Phase = .idle
    /// Decided when a slide starts: press system keys, or set levels directly.
    private var slideUsesKeys = false
    private var lastFrame = Date()
    private var watchdog: Timer?

    private let state = AppState.shared
    private let settings = Settings.shared

    // MARK: Lifecycle

    func start() {
        CursorLock.prepare()
        let count = ESMultitouchStart { touches, count, _ in
            guard let touches else { return }
            var fingers: [Finger] = []
            fingers.reserveCapacity(Int(count))
            for i in 0..<Int(count) {
                let t = touches[i]
                // 3 = make touch, 4 = touching. Hover and lift-off are ignored.
                guard t.state == 3 || t.state == 4 else { continue }
                fingers.append(Finger(id: t.identifier, x: t.normalized.position.x, y: t.normalized.position.y))
            }
            DispatchQueue.main.async { TouchEngine.shared.handle(fingers) }
        }
        state.trackpadCount = Int(count)
        NSLog("Eslaide: listening to \(count) built-in trackpad(s)")
    }

    func restart() {
        finishSlide()
        phase = .idle
        start()
    }

    func stop() {
        finishSlide()
        ESMultitouchStop()
    }

    // MARK: Frames

    private func handle(_ fingers: [Finger]) {
        lastFrame = Date()

        if fingers.isEmpty {
            finishSlide()
            phase = .idle
            return
        }

        switch phase {
        case .idle:
            guard settings.enabled, fingers.count == 1, let f = fingers.first, let control = edge(at: f.x) else {
                phase = .ignored
                return
            }
            phase = .candidate(id: f.id, control: control, startX: f.x, startY: f.y, cursor: CursorLock.position)

        case .ignored:
            return

        case let .candidate(id, control, startX, startY, cursor):
            guard fingers.count == 1, let f = fingers.first, f.id == id else {
                phase = .ignored
                return
            }
            let dx = abs(f.x - startX)
            let dy = abs(f.y - startY)
            if dy >= engageDistance && dy >= dx {
                beginSlide(control: control, finger: f, cursor: cursor)
            } else if dx >= rejectDistance && dx > dy {
                phase = .ignored
            }

        case let .sliding(id, control, anchorY, anchorValue, lastStep):
            // Other fingers are ignored, and so is where this one goes sideways.
            guard let f = fingers.first(where: { $0.id == id }) else {
                finishSlide()
                phase = .ignored
                return
            }
            slide(control: control, finger: f, id: id, anchorY: anchorY, anchorValue: anchorValue, lastStep: lastStep)
        }
    }

    private func edge(at x: Float) -> Control? {
        let width = Float(settings.edgeWidth)
        if x <= width { return .brightness }
        if x >= 1 - width { return .volume }
        return nil
    }

    // MARK: Sliding

    private func beginSlide(control: Control, finger: Finger, cursor: CGPoint) {
        state.refresh()
        state.accessibilityGranted = MediaKeys.trusted
        slideUsesKeys = state.accessibilityGranted && settings.usesSystemKeys
        // The keys unmute at the stored level, so start from there in key mode.
        let value = slideUsesKeys && control == .volume ? state.volume : state.value(of: control)
        CursorLock.lock(at: cursor)
        phase = .sliding(id: finger.id, control: control, anchorY: finger.y, anchorValue: value,
                         lastStep: Int((value * steps).rounded()))
        state.activeControl = control
        state.fingerY = Double(finger.y)
        startWatchdog()
    }

    private func slide(control: Control, finger: Finger, id: Int32, anchorY: Float, anchorValue: Double, lastStep: Int) {
        var anchorY = anchorY
        var anchorValue = anchorValue
        var raw = anchorValue + Double((finger.y - anchorY) / travel)

        // Pushing past either end re-anchors, so reversing responds at once.
        if raw > 1 || raw < 0 {
            raw = max(0, min(1, raw))
            anchorY = finger.y
            anchorValue = raw
        }

        let step = Int((raw * steps).rounded())
        if step != lastStep {
            let value = Double(step) / steps
            if slideUsesKeys {
                // The system moves the level one step per key and shows its own HUD.
                MediaKeys.press(control, up: step > lastStep, times: abs(step - lastStep))
                state.set(control, to: value, applyToSystem: false)
            } else {
                state.set(control, to: value, feedback: settings.volumeSound)
            }
            if step == 0 || step == Int(steps) {
                Haptics.limit()
            } else {
                Haptics.tick()
            }
        }

        CursorLock.hold()
        state.fingerY = Double(finger.y)
        phase = .sliding(id: id, control: control, anchorY: anchorY, anchorValue: anchorValue, lastStep: step)
    }

    private func finishSlide() {
        guard case .sliding = phase else { return }
        CursorLock.unlock()
        watchdog?.invalidate()
        watchdog = nil
        state.activeControl = nil
    }

    /// If the trackpad goes quiet mid-slide (sleep, disconnect), give the pointer back.
    private func startWatchdog() {
        watchdog?.invalidate()
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            if Date().timeIntervalSince(self.lastFrame) > 0.6 {
                self.finishSlide()
                self.phase = .idle
            }
        }
    }
}
