import AppKit
import AudioToolbox
import CoreAudio
import MTBridge

/// The two things Eslaide controls.
enum Control: String {
    case brightness, volume

    var title: String { self == .brightness ? "Brilho" : "Volume" }
}

// MARK: - Volume

enum SystemVolume {
    /// Volume writes go through one serial queue so slow outputs (USB speakers,
    /// audio interfaces) never stall the slide. Only the latest value is applied.
    private static let queue = DispatchQueue(label: "eslaide.volume", qos: .userInteractive)
    private static let lock = NSLock()
    private static var pending: Float?

    static func current() -> (level: Float, muted: Bool)? {
        guard let device = defaultOutputDevice() else { return nil }
        guard let level = getFloat(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            ?? getFloat(device, kAudioDevicePropertyVolumeScalar) else { return nil }
        let muted = (getUInt32(device, kAudioDevicePropertyMute) ?? 0) != 0
        return (level, muted)
    }

    static func set(_ level: Float) {
        lock.lock()
        let alreadyQueued = pending != nil
        pending = level
        lock.unlock()
        guard !alreadyQueued else { return }

        queue.async {
            lock.lock()
            let value = pending
            pending = nil
            lock.unlock()
            guard let value, let device = defaultOutputDevice() else { return }
            if !setFloat(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, value) {
                setFloat(device, kAudioDevicePropertyVolumeScalar, value)
            }
            setUInt32(device, kAudioDevicePropertyMute, value <= 0.001 ? 1 : 0)
        }
    }

    // MARK: CoreAudio plumbing

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != 0 ? device : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static func getFloat(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> Float? {
        var addr = address(selector)
        guard AudioObjectHasProperty(device, &addr) else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value) == noErr ? value : nil
    }

    @discardableResult
    private static func setFloat(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ value: Float) -> Bool {
        var addr = address(selector)
        guard AudioObjectHasProperty(device, &addr) else { return false }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(device, &addr, &settable) == noErr, settable.boolValue else { return false }
        var v = Float32(value)
        return AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr
    }

    private static func getUInt32(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var addr = address(selector)
        guard AudioObjectHasProperty(device, &addr) else { return nil }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func setUInt32(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ value: UInt32) {
        var addr = address(selector)
        guard AudioObjectHasProperty(device, &addr) else { return }
        var v = value
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
    }
}

// MARK: - Brightness

enum SystemBrightness {
    /// The built-in panel, falling back to the main display.
    static var display: CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        if CGGetOnlineDisplayList(16, &ids, &count) == .success {
            for id in ids.prefix(Int(count)) where CGDisplayIsBuiltin(id) != 0 {
                return id
            }
        }
        return CGMainDisplayID()
    }

    static func current() -> Float? {
        var value: Float = 0
        return ESBrightnessGet(display, &value) ? value : nil
    }

    static func set(_ level: Float) {
        ESBrightnessSet(display, max(0, min(1, level)))
    }
}

// MARK: - Haptics

enum Haptics {
    static func tick() {
        let settings = Settings.shared
        guard settings.hapticsEnabled else { return }
        fire(settings.hapticStrength.tickID, fallback: .alignment)
    }

    static func limit() {
        guard Settings.shared.hapticsEnabled else { return }
        fire(Settings.shared.hapticStrength.limitID, fallback: .levelChange)
    }

    private static func fire(_ id: Int32, fallback: NSHapticFeedbackManager.FeedbackPattern) {
        if !ESHapticActuate(id) {
            NSHapticFeedbackManager.defaultPerformer.perform(fallback, performanceTime: .now)
        }
    }
}

// MARK: - Cursor

/// Keeps the pointer hidden and still while a finger slides along an edge.
enum CursorLock {
    private(set) static var isLocked = false

    static func prepare() {
        ESCursorAllowBackgroundHide()
    }

    /// Current pointer position in global display coordinates (top-left origin).
    static var position: CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    static func lock(at point: CGPoint) {
        guard !isLocked else { return }
        isLocked = true
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(0)
        CGDisplayHideCursor(CGMainDisplayID())
    }

    static func unlock() {
        guard isLocked else { return }
        isLocked = false
        CGAssociateMouseAndMouseCursorPosition(1)
        CGDisplayShowCursor(CGMainDisplayID())
    }
}
