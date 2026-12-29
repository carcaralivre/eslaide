import AppKit
import ApplicationServices

/// Presses the Mac's own volume, brightness and keyboard-light keys, so the system changes the
/// level and shows its standard on-screen HUD — exactly like the keyboard.
/// Needs Accessibility permission.
enum MediaKeys {
    // NX_KEYTYPE_* from IOKit/hidsystem/ev_keymap.h
    private static let soundUp: Int32 = 0
    private static let soundDown: Int32 = 1
    private static let brightnessUp: Int32 = 2
    private static let brightnessDown: Int32 = 3
    private static let illuminationUp: Int32 = 21
    private static let illuminationDown: Int32 = 22

    static var trusted: Bool { AXIsProcessTrusted() }

    /// The first time, macOS shows its own request, with a button to its settings.
    /// After that, go straight to the settings.
    static func askForPermission() {
        let asked = "askedForAccessibility"
        if UserDefaults.standard.bool(forKey: asked) {
            openAccessibilitySettings()
        } else {
            UserDefaults.standard.set(true, forKey: asked)
            requestPermission()
        }
    }

    static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    private static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func press(_ control: Control, up: Bool, times: Int) {
        let key: Int32
        switch control {
        case .volume: key = up ? soundUp : soundDown
        case .brightness: key = up ? brightnessUp : brightnessDown
        case .keyboard: key = up ? illuminationUp : illuminationDown
        }
        for _ in 0..<times {
            post(key, down: true)
            post(key, down: false)
        }
    }

    private static func post(_ key: Int32, down: Bool) {
        let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
        let data1 = Int((key << 16) | ((down ? 0xA : 0xB) << 8))
        let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                       timestamp: 0, windowNumber: 0, context: nil,
                                       subtype: 8, data1: data1, data2: -1)
        event?.cgEvent?.post(tap: .cghidEventTap)
    }
}

/// Palm rejection: while you type, a palm resting on the trackpad edge must not
/// start a slide. Edge touches that begin shortly after a key press are ignored.
enum TypingGuard {
    /// How long after a key press new edge touches are ignored.
    static let window: TimeInterval = 0.6

    /// Asks macOS how long ago a key was pressed; Eslaide never receives the keys.
    static var isTyping: Bool {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) < window
    }
}

/// Swallows pointer movement and clicks while a slide is in progress, wherever
/// the finger wanders on the trackpad, so nothing under the hidden pointer reacts.
/// Needs Accessibility permission.
///
/// Every mouse event on the Mac waits for this while it is installed, and losing
/// the permission with it in place can freeze the mouse. So it only exists from
/// the start of a slide until the first pointer movement after it.
enum PointerBlocker {
    private static var tap: CFMachPort?
    private static var source: CFRunLoopSource?
    private static var watch: Timer?
    private static var clicks = ClickFilter()
    private static var lastHold = Date.distantPast
    /// Longest it stays after a slide waiting for the pointer to move.
    private static let patience: TimeInterval = 10

    /// Called when a slide starts.
    static func install() {
        lastHold = Date()
        guard tap == nil, MediaKeys.trusted else { return }
        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                    .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                    .otherMouseDown, .otherMouseUp, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, _ in
                PointerBlocker.handle(type, event) ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: nil)
        else { return }

        tap = port
        clicks = ClickFilter()
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        let timer = Timer(timeInterval: 0.5, repeats: true) { _ in removeIfDone() }
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    static func remove() {
        watch?.invalidate()
        watch = nil
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
        CursorLock.jumpChecksLeft = 0
    }

    private static func removeIfDone() {
        if CursorLock.isHolding { lastHold = Date() }
        let waiting = CursorLock.isHolding || CursorLock.jumpChecksLeft > 0 || clicks.isWaitingForRelease
        if !MediaKeys.trusted || !waiting || Date().timeIntervalSince(lastHold) > patience { remove() }
    }

    /// Returns true to swallow the event.
    private static func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap, MediaKeys.trusted { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            return clicks.swallowsPress(of: event.getIntegerValueField(.mouseEventButtonNumber),
                                        sliding: CursorLock.isLocked)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            return clicks.swallowsRelease(of: event.getIntegerValueField(.mouseEventButtonNumber))
        case .scrollWheel:
            return CursorLock.isLocked
        default:
            return swallowsMovement(event)
        }
    }

    private static func swallowsMovement(_ event: CGEvent) -> Bool {
        if !CursorLock.isHolding && CursorLock.jumpChecksLeft > 0 {
            // First movement after a slide: it must continue from where the
            // pointer is. If it lands far away, the system is still tracking
            // the finger's hidden travel — drop it and reset the tracking.
            let target = event.location
            let current = CursorLock.position
            let dx = abs(event.getDoubleValueField(.mouseEventDeltaX))
            let dy = abs(event.getDoubleValueField(.mouseEventDeltaY))
            let jump = max(abs(target.x - current.x) - dx, abs(target.y - current.y) - dy)
            if jump > 24 {
                CursorLock.jumpChecksLeft -= 1
                DebugLog.write("jump caught: \(Int(target.x - current.x)),\(Int(target.y - current.y)) — corrected")
                CursorLock.resync(to: current)
                return true
            }
            CursorLock.jumpChecksLeft = 0
            DebugLog.write("first move after slide ok: \(Int(target.x - current.x)),\(Int(target.y - current.y))")
        }
        guard CursorLock.isHolding else { return false }
        // Swallow the move so apps don't react, and put the pointer back.
        CursorLock.hold()
        return true
    }
}
