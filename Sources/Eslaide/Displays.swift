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
    /// Last level set over DDC, since reading it back is slow.
    private static var ddcLevels: [CGDirectDisplayID: Double] = [:]

    // MARK: Which display

    /// The display the pointer is on.
    static func underPointer() -> CGDirectDisplayID {
        var id: CGDirectDisplayID = 0
        var count: UInt32 = 0
        if CGGetDisplaysWithPoint(CursorLock.position, 1, &id, &count) == .success, count > 0 {
            return id
        }
        return CGMainDisplayID()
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
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }
        return screen?.localizedName ?? "Tela"
    }

    static func method(for id: CGDirectDisplayID) -> Method {
        if let m = methods[id] { return m }
        let m: Method
        var value: Float = 0
        if ESBrightnessGet(id, &value) {
            m = .native
        } else if let level = DDC.forDisplay(id)?.readBrightness() {
            ddcLevels[id] = level
            m = .ddc
        } else {
            m = .dimming
        }
        methods[id] = m
        NSLog("Eslaide: brightness on \(name(of: id)) via \(m)")
        return m
    }

    /// Forget cached methods, e.g. after a monitor is plugged in or out.
    static func reset() {
        methods.removeAll()
        ddcLevels.removeAll()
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
        }
    }

    static func setBrightness(_ level: Double, of id: CGDirectDisplayID) {
        let v = max(0, min(1, level))
        switch method(for: id) {
        case .native:
            ESBrightnessSet(id, Float(v))
        case .ddc:
            ddcLevels[id] = v
            DDC.forDisplay(id)?.writeBrightness(v)
        case .dimming:
            Dimmer.set(v, on: id)
        }
    }
}

// MARK: - DDC

/// Talks to an external monitor over DDC/CI (Apple Silicon).
final class DDC {
    private typealias CreateFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias IOFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> Int32

    private static let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
    private static let create = dlsym(iokit, "IOAVServiceCreateWithService").map { unsafeBitCast($0, to: CreateFn.self) }
    private static let writeI2C = dlsym(iokit, "IOAVServiceWriteI2C").map { unsafeBitCast($0, to: IOFn.self) }
    private static let readI2C = dlsym(iokit, "IOAVServiceReadI2C").map { unsafeBitCast($0, to: IOFn.self) }

    private static let queue = DispatchQueue(label: "eslaide.ddc", qos: .userInitiated)
    private static var cache: [CGDirectDisplayID: DDC] = [:]

    private let service: CFTypeRef
    private var maxValue = 100
    private let lock = NSLock()
    private var pending: Double?

    private init(service: CFTypeRef) { self.service = service }

    /// The DDC channel for a display. External displays are matched to the
    /// system's external video outputs in order, which is exact with one monitor.
    static func forDisplay(_ id: CGDirectDisplayID) -> DDC? {
        if let d = cache[id] { return d }
        guard let create, CGDisplayIsBuiltin(id) == 0 else { return nil }
        let externals = Displays.online.filter { CGDisplayIsBuiltin($0) == 0 }
        guard let index = externals.firstIndex(of: id) else { return nil }

        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var services: [CFTypeRef] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            if location == "External", let av = create(kCFAllocatorDefault, entry)?.takeRetainedValue() {
                services.append(av)
            }
        }
        guard index < services.count else { return nil }
        let ddc = DDC(service: services[index])
        cache[id] = ddc
        return ddc
    }

    /// Reads VCP 0x10 (luminance). Returns nil if the monitor doesn't answer.
    func readBrightness() -> Double? {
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

    /// Writes are coalesced on a background queue: monitors are slow to answer.
    func writeBrightness(_ level: Double) {
        lock.lock()
        let queued = pending != nil
        pending = level
        lock.unlock()
        guard !queued else { return }
        DDC.queue.async { [self] in
            lock.lock()
            let value = pending
            pending = nil
            lock.unlock()
            guard let value, let write = DDC.writeI2C else { return }
            let raw = Int((value * Double(maxValue)).rounded())
            var packet: [UInt8] = [0x84, 0x03, 0x10, UInt8(raw >> 8), UInt8(raw & 0xFF), 0]
            packet[5] = DDC.checksum(packet.dropLast())
            for _ in 0..<2 {
                if write(service, 0x37, 0x51, &packet, UInt32(packet.count)) == 0 { break }
                usleep(20_000)
            }
            usleep(20_000)
        }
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
        let dimmed = Displays.online.filter { Displays.method(for: $0) == .dimming && level(of: $0) < 0.999 }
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
        guard let client, let id = keyboardID, let imp = client.method(for: sel) else { return nil }
        return Double(unsafeBitCast(imp, to: GetFn.self)(client, sel, id))
    }

    static func set(_ level: Double) {
        let sel = NSSelectorFromString("setBrightness:forKeyboard:")
        guard let client, let id = keyboardID, let imp = client.method(for: sel) else { return }
        _ = unsafeBitCast(imp, to: SetFn.self)(client, sel, Float(max(0, min(1, level))), id)
    }
}
