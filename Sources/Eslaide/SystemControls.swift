import AppKit
import AudioToolbox
import CoreAudio
import MTBridge

/// The levels Eslaide can control.
enum Control: String, CaseIterable, Identifiable {
    case volume, brightness, keyboard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .volume: return "Volume"
        case .brightness: return "Brilho"
        case .keyboard: return "Luz do teclado"
        }
    }
}

// MARK: - Volume

enum SystemVolume {
    /// Volume writes go through one serial queue so slow outputs (USB speakers,
    /// audio interfaces) never stall the slide. Only the latest value is applied.
    private static let queue = DispatchQueue(label: "eslaide.volume", qos: .userInteractive)
    private static let lock = NSLock()
    private static var pending: Float?
    private static var feedbackPending = false

    static func current() -> (level: Float, muted: Bool)? {
        guard let device = defaultOutputDevice() else { return nil }
        guard let level = getFloat(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            ?? getFloat(device, kAudioDevicePropertyVolumeScalar) else { return nil }
        let muted = (getUInt32(device, kAudioDevicePropertyMute) ?? 0) != 0
        return (level, muted)
    }

    /// - Parameter feedback: play the volume "pop" once the new level is applied.
    static func set(_ level: Float, feedback: Bool = false) {
        lock.lock()
        let alreadyQueued = pending != nil
        pending = level
        if feedback { feedbackPending = true }
        lock.unlock()
        guard !alreadyQueued else { return }

        queue.async {
            lock.lock()
            let value = pending
            let playFeedback = feedbackPending
            pending = nil
            feedbackPending = false
            lock.unlock()
            guard let value, let device = defaultOutputDevice() else { return }
            if !setFloat(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, value) {
                setFloat(device, kAudioDevicePropertyVolumeScalar, value)
            }
            setUInt32(device, kAudioDevicePropertyMute, value <= 0.001 ? 1 : 0)
            if playFeedback && value > 0.001 {
                DispatchQueue.main.async { VolumeFeedback.play() }
            }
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

/// The same "pop" macOS plays when you press a volume key.
enum VolumeFeedback {
    private static let sound = NSSound(
        contentsOfFile: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff",
        byReference: true)
    private static var lastPlayed = Date.distantPast

    static func play() {
        // Fast slides cross several steps in a blink; keep it to a tidy click rate.
        guard Date().timeIntervalSince(lastPlayed) > 0.08, let sound else { return }
        lastPlayed = Date()
        sound.stop()
        sound.play()
    }
}

// MARK: - Haptics

/// Taptic feedback on the trackpad the finger is on.
enum Haptics {
    static func tick(on device: Int32) {
        let settings = Settings.shared
        guard settings.hapticsEnabled else { return }
        fire(settings.hapticStrength.tickID, on: device, fallback: .alignment)
    }

    static func limit(on device: Int32) {
        guard Settings.shared.hapticsEnabled else { return }
        fire(Settings.shared.hapticStrength.limitID, on: device, fallback: .levelChange)
    }

    private static func fire(_ id: Int32, on device: Int32, fallback: NSHapticFeedbackManager.FeedbackPattern) {
        if !ESHapticActuate(device, id) {
            NSHapticFeedbackManager.defaultPerformer.perform(fallback, performanceTime: .now)
        }
    }
}

// MARK: - Cursor

/// Keeps the pointer hidden and still while a finger slides along an edge.
///
/// During a slide the pointer is detached from the trackpad, so it stays put.
/// But macOS keeps adding up the finger's movement behind the scenes, and the
/// next pointer movement after the slide would jump to that added-up spot.
/// `resync` resets that tracking when the slide ends, and `PointerBlocker`
/// double-checks the first movement afterwards.
enum CursorLock {
    private(set) static var isLocked = false
    private static var pinned: CGPoint = .zero
    private static var settleUntil = Date.distantPast
    private static var timer: Timer?
    /// How long the pointer stays pinned after the finger lifts, to absorb the
    /// last few movements the trackpad still has queued.
    private static let settleTime: TimeInterval = 0.15
    /// How many more times the first movement after a slide may be corrected.
    static var jumpChecksLeft = 0

    /// True while pointer movement should be undone: during a slide and just after.
    static var isHolding: Bool { isLocked || Date() < settleUntil }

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
        PointerBlocker.install()
        pinned = CGPoint(x: point.x.rounded(), y: point.y.rounded())
        CGWarpMouseCursorPosition(pinned)
        CGAssociateMouseAndMouseCursorPosition(0)
        CGDisplayHideCursor(CGMainDisplayID())
        startTimer()
    }

    /// Undoes any movement the finger caused.
    static func hold() {
        guard isHolding else { return }
        let current = position
        if abs(current.x - pinned.x) > 0.5 || abs(current.y - pinned.y) > 0.5 {
            CGWarpMouseCursorPosition(pinned)
        }
    }

    static func unlock() {
        guard isLocked else { return }
        isLocked = false
        settleUntil = Date().addingTimeInterval(settleTime)
        resync(to: pinned)
        CGDisplayShowCursor(CGMainDisplayID())
        jumpChecksLeft = 3
        DebugLog.write("slide end at \(Int(pinned.x)),\(Int(pinned.y))")
    }

    /// Puts the pointer on `point` and makes the system's movement tracking
    /// start again from there.
    ///
    /// Moving the pointer to the spot it is already on is ignored by macOS and
    /// leaves the stale tracking in place, so this goes through the pixel next
    /// door first to make it a real move.
    static func resync(to point: CGPoint) {
        let neighbour = CGPoint(x: point.x >= 1 ? point.x - 1 : point.x + 1, y: point.y)
        CGWarpMouseCursorPosition(neighbour)
        CGWarpMouseCursorPosition(point)
        // Re-attaching right after a warp also avoids the short freeze a warp causes.
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    private static func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { timer in
            if isHolding {
                hold()
            } else {
                timer.invalidate()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}

/// A small log at ~/Library/Logs/Eslaide.log, for chasing problems that only
/// show up with a real finger on the trackpad. Off unless asked for:
///
///   defaults write app.eslaide.Eslaide debugLog -bool YES
enum DebugLog {
    private static let enabled = UserDefaults.standard.bool(forKey: "debugLog")
    private static let queue = DispatchQueue(label: "eslaide.log", qos: .utility)
    private static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Eslaide.log")
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    static func write(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        let text = message(), date = Date()
        queue.async { append("\(formatter.string(from: date)) \(text)\n") }
    }

    private static func append(_ line: String) {
        let data = Data(line.utf8)
        let fm = FileManager.default
        if let size = try? fm.attributesOfItem(atPath: url.path)[.size] as? Int, size > 512_000 {
            try? fm.removeItem(at: url)
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }
}
