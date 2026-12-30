import AppKit
import ColorSync
import IOKit
import MTBridge

/// Brightness for any display.
///
/// - Built-in and Apple displays: DisplayServices, like the brightness keys.
/// - Other monitors: DDC, the same protocol as the monitor's own buttons.
/// - Monitors that don't answer DDC (common over HDMI and on portable
///   screens): the picture is dimmed in software instead.
enum Displays {
    enum Method: Equatable {
        case native, ddc, dimming
    }

    private static var methods: [CGDirectDisplayID: Method] = [:]
    /// Last level read from or set over DDC, since reading it back is slow.
    private static var ddcLevels: [CGDirectDisplayID: Double] = [:]
    /// When each monitor's level was last read or set over DDC.
    private static var ddcTouched: [CGDirectDisplayID: Date] = [:]
    /// Goes up on every `refresh`, so answers from an older one are dropped.
    private static var generation = 0
    /// A monitor that is still waking up may not answer DDC at first.
    private static let retryDelays: [TimeInterval] = [3, 10]

    // MARK: Which display

    /// The display at a point, in global display coordinates.
    static func at(_ point: CGPoint) -> CGDirectDisplayID {
        var id: CGDirectDisplayID = 0
        var count: UInt32 = 0
        if CGGetDisplaysWithPoint(point, 1, &id, &count) == .success, count > 0 { return id }
        return builtIn
    }

    /// The built-in panel, falling back to the main display.
    static var builtIn: CGDirectDisplayID {
        online.first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    static var online: [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    static func isBuiltIn(_ id: CGDirectDisplayID) -> Bool { CGDisplayIsBuiltin(id) != 0 }

    static func name(of id: CGDirectDisplayID) -> String {
        NSScreen.screens.first { $0.displayID == id }?.localizedName ?? "Tela"
    }

    /// How a display's brightness is set, or nil while that is being found out.
    static func method(for id: CGDirectDisplayID) -> Method? {
        if let m = methods[id] { return m }
        var value: Float = 0
        guard ESBrightnessGet(id, &value) else { return nil }
        methods[id] = .native
        return .native
    }

    /// Works out each display's method again: at launch, after wake and when a
    /// monitor is plugged in or out. Monitors are asked in the background;
    /// meanwhile each one keeps the method it had.
    static func refresh() {
        generation += 1
        let online = self.online
        methods = methods.filter { online.contains($0.key) && $0.value != .native }
        ddcLevels = ddcLevels.filter { online.contains($0.key) }
        ddcTouched = ddcTouched.filter { online.contains($0.key) }
        Dimmer.reapplyAll()
        DDC.forgetConnections()
        probe(online.filter { method(for: $0) != .native }, attempt: 0)
    }

    private static func probe(_ ids: [CGDirectDisplayID], attempt: Int) {
        guard !ids.isEmpty else { return }
        let generation = self.generation, asked = Date()
        DDC.readLevels(of: ids) { settle(ids, levels: $0, asked: asked, attempt: attempt, generation: generation) }
    }

    private static func settle(_ ids: [CGDirectDisplayID], levels: [CGDirectDisplayID: Double],
                               asked: Date, attempt: Int, generation: Int) {
        guard generation == self.generation else { return }
        // Don't switch methods under a moving finger.
        guard !TouchEngine.shared.isSliding else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                settle(ids, levels: levels, asked: asked, attempt: attempt, generation: generation)
            }
            return
        }
        let lastAttempt = attempt == retryDelays.count
        for id in ids {
            let old = methods[id]
            if let level = levels[id] {
                // Unless the user has changed it since.
                if ddcTouched[id] ?? .distantPast < asked { ddcLevels[id] = level }
                methods[id] = .ddc
            } else if old == nil || lastAttempt {
                methods[id] = .dimming
            }
            if methods[id] != old, let method = methods[id] {
                NSLog("Eslaide: brightness on \(name(of: id)) via \(method)")
            }
        }
        Dimmer.reapplyAll()

        let silent = ids.filter { levels[$0] == nil }
        guard !silent.isEmpty, !lastAttempt else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + retryDelays[attempt]) {
            guard generation == self.generation else { return }
            probe(silent, attempt: attempt + 1)
        }
    }

    // MARK: Brightness

    static func brightness(of id: CGDirectDisplayID) -> Double? {
        switch method(for: id) {
        case .native:
            var value: Float = 0
            return ESBrightnessGet(id, &value) ? Double(value) : nil
        case .ddc:
            return ddcLevels[id] ?? 0.5
        case .dimming:
            return Dimmer.level(of: id)
        case nil:
            return nil
        }
    }

    /// Reads a monitor's level again in the background, since its own buttons may
    /// have changed it.
    static func rereadLevel(of id: CGDirectDisplayID) {
        guard methods[id] == .ddc, Date().timeIntervalSince(ddcTouched[id] ?? .distantPast) > 5 else { return }
        let asked = Date()
        ddcTouched[id] = asked
        DDC.readLevels(of: [id]) { levels in
            // Too late if a slide has started from the old level or set a new one.
            guard let level = levels[id], ddcTouched[id] == asked, !TouchEngine.shared.isSliding else { return }
            ddcLevels[id] = level
        }
    }

    static func setBrightness(_ level: Double, of id: CGDirectDisplayID) {
        let v = max(0, min(1, level))
        switch method(for: id) {
        case .native:
            ESBrightnessSet(id, Float(v))
        case .ddc:
            ddcLevels[id] = v
            ddcTouched[id] = Date()
            DDC.write(v, to: id)
        case .dimming:
            Dimmer.set(v, on: id)
        case nil:
            break
        }
    }
}

// MARK: - DDC

/// Talks to an external monitor over DDC/CI (Apple Silicon).
///
/// Monitors take tens of milliseconds to answer, so all of it happens on one
/// background queue; the main thread only asks for reads and writes.
final class DDC {
    private typealias CreateFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias IOFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> Int32

    private static let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
    private static let create = dlsym(iokit, "IOAVServiceCreateWithService").map { unsafeBitCast($0, to: CreateFn.self) }
    private static let writeI2C = dlsym(iokit, "IOAVServiceWriteI2C").map { unsafeBitCast($0, to: IOFn.self) }
    private static let readI2C = dlsym(iokit, "IOAVServiceReadI2C").map { unsafeBitCast($0, to: IOFn.self) }

    private static let queue = DispatchQueue(label: "eslaide.ddc", qos: .userInitiated)
    // Only touched on `queue`.
    private static var connections: [CGDirectDisplayID: DDC] = [:]
    private static var failedWrites: [CGDirectDisplayID: Int] = [:]
    /// Levels waiting to be written. Only the latest one per monitor matters.
    private static var pending: [CGDirectDisplayID: Double] = [:]
    private static let lock = NSLock()

    private let service: CFTypeRef
    private var maxValue = 100

    private init(service: CFTypeRef) { self.service = service }

    // MARK: From the main thread

    /// Reads the brightness of each monitor and hands back, on the main thread,
    /// those that answered.
    static func readLevels(of ids: [CGDirectDisplayID], completion: @escaping ([CGDirectDisplayID: Double]) -> Void) {
        queue.async {
            var levels: [CGDirectDisplayID: Double] = [:]
            for id in ids {
                if let level = connection(to: id)?.readBrightness() {
                    levels[id] = level
                } else {
                    connections[id] = nil
                }
            }
            DispatchQueue.main.async { completion(levels) }
        }
    }

    static func write(_ level: Double, to id: CGDirectDisplayID) {
        lock.lock()
        let queued = pending.updateValue(level, forKey: id) != nil
        lock.unlock()
        guard !queued else { return }
        queue.async {
            lock.lock()
            let value = pending.removeValue(forKey: id)
            lock.unlock()
            guard let value else { return }
            if connection(to: id)?.writeBrightness(value) == true {
                failedWrites[id] = 0
                return
            }
            // The monitor stopped listening: find out again how to reach it.
            failedWrites[id, default: 0] += 1
            if failedWrites[id] == 3 {
                failedWrites[id] = 0
                DispatchQueue.main.async { Displays.refresh() }
            }
        }
    }

    /// A connection stops working once its monitor is unplugged.
    static func forgetConnections() {
        queue.async { connections.removeAll() }
    }

    // MARK: On the queue

    /// The DDC channel for a display, or nil if there is none or it isn't certain
    /// which of the video outputs it is on.
    private static func connection(to id: CGDirectDisplayID) -> DDC? {
        if let d = connections[id] { return d }
        guard create != nil, CGDisplayIsBuiltin(id) == 0 else { return nil }
        let displays = Displays.online.filter { CGDisplayIsBuiltin($0) == 0 }.map { (id: $0, location: location(of: $0)) }
        let outputs = externalOutputs()
        guard let index = DisplayMatcher.match(displays: displays, outputs: outputs.map(\.location))[id] else { return nil }
        let ddc = DDC(service: outputs[index].service)
        connections[id] = ddc
        return ddc
    }

    private typealias InfoFn = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
    private static let displayInfo = dlsym(
        dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_NOW),
        "CoreDisplay_DisplayCreateInfoDictionary").map { unsafeBitCast($0, to: InfoFn.self) }

    /// Device tree path of the framebuffer that drives a display.
    private static func location(of id: CGDirectDisplayID) -> String? {
        (displayInfo?(id)?.takeRetainedValue() as? [String: Any])?["IODisplayLocation"] as? String
    }

    /// The external video outputs and the framebuffer each one belongs to. In the
    /// device tree, an output comes right after its framebuffer.
    private static func externalOutputs() -> [(location: String?, service: CFTypeRef)] {
        var iterator: io_iterator_t = 0
        guard let create, IORegistryEntryCreateIterator(IORegistryGetRootEntry(kIOMainPortDefault), kIOServicePlane,
                                                        IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var framebuffer: String?
        var outputs: [(location: String?, service: CFTypeRef)] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            if IOObjectConformsTo(entry, "AppleCLCD2") != 0 || IOObjectConformsTo(entry, "IOMobileFramebufferShim") != 0 {
                framebuffer = IORegistryEntryCopyPath(entry, kIOServicePlane)?.takeRetainedValue() as String?
            } else if IOObjectConformsTo(entry, "DCPAVServiceProxy") != 0 {
                let side = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? String
                if side == "External", let service = create(kCFAllocatorDefault, entry)?.takeRetainedValue() {
                    outputs.append((framebuffer, service))
                }
            }
        }
        return outputs
    }

    /// Reads VCP 0x10 (luminance). Returns nil if the monitor doesn't answer.
    private func readBrightness() -> Double? {
        guard let write = DDC.writeI2C, let read = DDC.readI2C else { return nil }
        var request: [UInt8] = [0x82, 0x01, 0x10, 0]
        request[3] = DDC.checksum(request.dropLast())
        for _ in 0..<3 {
            guard write(service, 0x37, 0x51, &request, UInt32(request.count)) == 0 else {
                usleep(30_000); continue
            }
            usleep(50_000)
            var reply = [UInt8](repeating: 0, count: 11)
            guard read(service, 0x37, 0x51, &reply, UInt32(reply.count)) == 0,
                  reply[2] == 0x02, reply[3] == 0x00, reply[4] == 0x10 else {
                usleep(30_000); continue
            }
            let maximum = Int(reply[6]) << 8 | Int(reply[7])
            let current = Int(reply[8]) << 8 | Int(reply[9])
            guard maximum > 0 else { return nil }
            maxValue = maximum
            return Double(current) / Double(maximum)
        }
        return nil
    }

    /// Returns false if the monitor didn't take it.
    private func writeBrightness(_ level: Double) -> Bool {
        guard let write = DDC.writeI2C else { return false }
        let raw = Int((level * Double(maxValue)).rounded())
        var packet: [UInt8] = [0x84, 0x03, 0x10, UInt8(raw >> 8), UInt8(raw & 0xFF), 0]
        packet[5] = DDC.checksum(packet.dropLast())
        for _ in 0..<2 {
            let ok = write(service, 0x37, 0x51, &packet, UInt32(packet.count)) == 0
            usleep(20_000)
            if ok { return true }
        }
        return false
    }

    private static func checksum<C: Collection>(_ bytes: C) -> UInt8 where C.Element == UInt8 {
        bytes.reduce(0x6E ^ 0x51) { $0 ^ $1 }
    }
}

// MARK: - Software dimming

/// Dims a monitor by scaling its colour lookup table. Used when the monitor
/// can't be told to change its own backlight. The level is remembered per
/// monitor and restored when Eslaide starts.
enum Dimmer {
    private static var dimming = GammaDimming()

    /// Unique per monitor and port, so two identical monitors keep their own levels.
    private static func key(_ id: CGDirectDisplayID) -> String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return legacyKey(id) }
        return "dim-\(CFUUIDCreateString(nil, uuid) as String)"
    }

    /// Used up to 1.4.1; still read so remembered levels aren't lost.
    private static func legacyKey(_ id: CGDirectDisplayID) -> String {
        "dim-\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
    }

    static func level(of id: CGDirectDisplayID) -> Double {
        let defaults = UserDefaults.standard
        return (defaults.object(forKey: key(id)) ?? defaults.object(forKey: legacyKey(id))) as? Double ?? 1
    }

    static func set(_ level: Double, on id: CGDirectDisplayID) {
        UserDefaults.standard.set(level, forKey: key(id))
        apply(level, on: id)
    }

    /// Re-applies remembered levels (at launch, after wake, after display changes).
    static func reapplyAll() {
        let online = Displays.online
        // A monitor that started answering DDC gets its normal picture back.
        for (id, table) in dimming.originals where online.contains(id) && Displays.method(for: id) != .dimming {
            write(table, to: id)
        }
        let dimmed = online.filter { Displays.method(for: $0) == .dimming && level(of: $0) < 0.999 }
        dimming.keepOnly(Set(dimmed))
        for id in dimmed { apply(level(of: id), on: id) }
    }

    /// Puts the dimmed displays back to their normal colours (on quit). Others
    /// are left alone: apps like f.lux may have adjusted them.
    static func restoreAll() {
        for (id, table) in dimming.originals { write(table, to: id) }
        dimming.keepOnly([])
    }

    private static func apply(_ level: Double, on id: CGDirectDisplayID) {
        if let table = dimming.table(for: id, level: level, current: { read(id) }) { write(table, to: id) }
    }

    private static func read(_ id: CGDirectDisplayID) -> GammaTable? {
        var r = [CGGammaValue](repeating: 0, count: 256), g = r, b = r
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, 256, &r, &g, &b, &count) == .success, count > 0 else { return nil }
        let n = Int(count)
        return GammaTable(red: Array(r.prefix(n)), green: Array(g.prefix(n)), blue: Array(b.prefix(n)))
    }

    private static func write(_ table: GammaTable, to id: CGDirectDisplayID) {
        CGSetDisplayTransferByTable(id, UInt32(table.red.count), table.red, table.green, table.blue)
    }
}

// MARK: - Keyboard backlight

/// Built-in keyboard backlight, through CoreBrightness (Apple Silicon has no keys for it).
enum KeyboardBacklight {
    private typealias GetFn = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias SetFn = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool

    private static let client: NSObject? = {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        guard let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        return cls.init()
    }()

    private static let keyboardID: UInt64? = {
        guard let client,
              client.responds(to: NSSelectorFromString("copyKeyboardBacklightIDs")),
              let ids = client.perform(NSSelectorFromString("copyKeyboardBacklightIDs"))?
                .takeRetainedValue() as? [NSNumber] else { return nil }
        return ids.first?.uint64Value
    }()

    static var isAvailable: Bool { keyboardID != nil }

    static func level() -> Double? {
        let sel = NSSelectorFromString("brightnessForKeyboard:")
        guard let client, let id = keyboardID, client.responds(to: sel), let imp = client.method(for: sel) else { return nil }
        return Double(unsafeBitCast(imp, to: GetFn.self)(client, sel, id))
    }

    static func set(_ level: Double) {
        let sel = NSSelectorFromString("setBrightness:forKeyboard:")
        guard let client, let id = keyboardID, client.responds(to: sel), let imp = client.method(for: sel) else { return }
        _ = unsafeBitCast(imp, to: SetFn.self)(client, sel, Float(max(0, min(1, level))), id)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
