import AppKit
import ApplicationServices

/// Presses the Mac's own volume and brightness keys, so the system changes the
/// level and shows its standard on-screen HUD — exactly like the keyboard.
/// Needs Accessibility permission.
enum MediaKeys {
    // NX_KEYTYPE_* from IOKit/hidsystem/ev_keymap.h
    private static let soundUp: Int32 = 0
    private static let soundDown: Int32 = 1
    private static let brightnessUp: Int32 = 2
    private static let brightnessDown: Int32 = 3

    static var trusted: Bool { AXIsProcessTrusted() }

    static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func press(_ control: Control, up: Bool, times: Int) {
        let key: Int32
        switch control {
        case .volume: key = up ? soundUp : soundDown
        case .brightness: key = up ? brightnessUp : brightnessDown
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

/// Swallows pointer movement while a slide is in progress, wherever the finger
/// wanders on the trackpad, so nothing under the hidden pointer reacts.
/// Needs Accessibility permission.
enum PointerBlocker {
    private static var tap: CFMachPort?

    static var isInstalled: Bool { tap != nil }

    static func installIfPossible() {
        guard tap == nil, MediaKeys.trusted else { return }
        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }

        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, _ in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    PointerBlocker.reenable()
                    return Unmanaged.passUnretained(event)
                }
                guard CursorLock.isLocked else { return Unmanaged.passUnretained(event) }
                // Swallow the move so apps don't react, and put the pointer back.
                CursorLock.hold()
                return nil
            },
            userInfo: nil)
        else { return }

        tap = port
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    private static func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }
}
