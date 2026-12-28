import AppKit
import CTrackpad

/// An external display that takes orders through its cable. Slow, so never on the main thread.
final class Monitor: @unchecked Sendable {
    private let line: CFTypeRef
    /// The cable carries one conversation at a time.
    private let lock = NSLock()
    private var highest: [Int: Double] = [:]
    private var last: [Int: Double] = [:]
    /// Orders it does not answer to, or answers and ignores: asking again would only make the pad wait.
    private var silent: Set<Int> = []
    /// Orders it has been seen to obey.
    private var obeyed: Set<Int> = []

    /// Maker, model, serial number and date, written as macOS does for the sound of the display.
    let identity: String?

    private init(_ line: CFTypeRef) {
        self.line = line
        var bytes = [UInt8](repeating: 0, count: 16)
        identity = PBMonitorIdentity(line, &bytes) ? NSUUID(uuidBytes: bytes).uuidString : nil
    }

    static let brightness = Int(PBMonitorBrightness), volume = Int(PBMonitorVolume)

    /// Each display is looked up once, until the displays change.
    private static let cache = Cache()
    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var known: [CGDirectDisplayID: Monitor?] = [:]
    }

    static func of(_ display: CGDirectDisplayID) -> Monitor? {
        cache.lock.withLock {
            if let known = cache.known[display] { return known }
            let new = PBMonitorCreate(display).map(Monitor.init)
            cache.known[display] = .some(new)
            return new
        }
    }

    /// The display that sounds, with its volume. macOS names its sound after what the display says
    /// of itself; when nothing matches, only a display that is alone can be the one.
    static func withVolume(sound: String?) -> (monitor: Monitor, volume: Double)? {
        let all = Brightness.displays.compactMap(of)
        guard let monitor = all.first(where: { $0.sounds(as: sound) }) ?? (all.count == 1 ? all[0] : nil) else { return nil }
        return monitor.read(volume).map { (monitor, $0) }
    }

    func sounds(as sound: String?) -> Bool { identity.map { Self.isSame($0, sound ?? "") } ?? false }

    /// Without the serial number, in the second and third groups: the sound often leaves it at zero.
    static func isSame(_ one: String, _ other: String) -> Bool {
        let one = one.uppercased().split(separator: "-"), other = other.uppercased().split(separator: "-")
        return one.count == 5 && other.count == 5 && one[0] == other[0] && one[3...] == other[3...]
    }


    static func forget() { cache.lock.withLock { cache.known = [:] } }

    /// 0...1, or nil when it does not answer.
    func read(_ code: Int) -> Double? {
        lock.withLock {
            var value: UInt16 = 0, max: UInt16 = 0
            guard !silent.contains(code) else { return nil }
            guard PBMonitorGet(line, UInt8(code), &value, &max) else {
                // One that has answered before is only busy, or waking up.
                if last[code] == nil { silent.insert(code) }
                return last[code]
            }
            highest[code] = Double(max)
            last[code] = min(Double(value) / Double(max), 1)
            return last[code]
        }
    }

    func write(_ code: Int, _ value: Double) {
        lock.withLock {
            if PBMonitorSet(line, UInt8(code), UInt16((value * (highest[code] ?? 100)).rounded())) { last[code] = value }
        }
    }

    /// Writes and, the first time, makes sure that it did something: displays without speakers say
    /// they have a volume, and it never moves. Returns false for those.
    func writeChecking(_ code: Int, _ value: Double) -> Bool {
        if lock.withLock({ obeyed.contains(code) }) { write(code, value); return true }
        guard let old = read(code) else { return false }
        write(code, value)
        guard abs(old - value) > 0.015 else { return true }
        for _ in 0..<3 {
            Thread.sleep(forTimeInterval: 0.2)
            if let now = read(code), abs(now - old) > 0.005 { return lock.withLock { obeyed.insert(code); return true } }
        }
        return lock.withLock { silent.insert(code); return false }
    }
}

/// The brightness of the screen under the pointer, by the best way it has.
enum Brightness: Equatable, Sendable {
    /// Apple's own screens.
    case native(CGDirectDisplayID)
    /// Any other display that answers to orders.
    case monitor(CGDirectDisplayID)
    /// The rest: the picture is darkened, and the backlight stays as it is.
    case picture(CGDirectDisplayID)

    static var display: CGDirectDisplayID {
        var under = CGDirectDisplayID(), count: UInt32 = 0
        if let location = CGEvent(source: nil)?.location, CGGetDisplaysWithPoint(location, 1, &under, &count) == .success, count > 0 { return under }
        return CGMainDisplayID()
    }

    static var displays: [CGDirectDisplayID] {
        var all = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        return CGGetActiveDisplayList(16, &all, &count) == .success ? Array(all.prefix(Int(count))) : []
    }

    /// Asks the display, so not on the main thread. Nil only when a native screen fails to answer.
    static func read(_ display: CGDirectDisplayID) -> (way: Brightness, value: Double)? {
        if PBBrightnessAvailable(display) {
            var value: Float = 0
            return PBBrightnessGet(display, &value) ? (.native(display), Double(value)) : nil
        }
        if let value = Monitor.of(display)?.read(Monitor.brightness) { return (.monitor(display), value) }
        return (.picture(display), Picture.level(of: display))
    }

    /// Several at the same time: each one takes its own cable and up to a tenth of a second.
    static func read(_ displays: [CGDirectDisplayID]) async -> [(way: Brightness, value: Double)] {
        await withTaskGroup(of: (Int, (way: Brightness, value: Double)?).self) { group in
            for (index, display) in displays.enumerated() { group.addTask { (index, read(display)) } }
            var found: [Int: (way: Brightness, value: Double)] = [:]
            for await (index, answer) in group { found[index] = answer }
            return displays.indices.compactMap { found[$0] }
        }
    }

    func write(_ value: Double) {
        switch self {
        case .native(let display): _ = PBBrightnessSet(display, Float(value))
        case .monitor(let display): Monitor.of(display)?.write(Monitor.brightness, value)
        case .picture(let display): Picture.set(value, on: display)
        }
    }

    var title: String {
        switch self {
        case .native: "Apple's own way"
        case .monitor: "over the cable (DDC)"
        case .picture: "by dimming the picture"
        }
    }
}

/// Darkens what a display shows by scaling its colour tables. macOS puts them back when Padbar quits.
private enum Picture {
    private struct Table { let red, green, blue: [CGGammaValue] }
    private final class Store: @unchecked Sendable {
        let lock = NSLock()
        var levels: [CGDirectDisplayID: Double] = [:]
        var originals: [CGDirectDisplayID: Table] = [:]
    }
    private static let store = Store()
    /// Black would leave nothing to see the way back with.
    private static let darkest = 0.15

    static func level(of display: CGDirectDisplayID) -> Double { store.lock.withLock { store.levels[display] ?? 1 } }

    static func set(_ level: Double, on display: CGDirectDisplayID) {
        store.lock.withLock {
            guard let table = store.originals[display] ?? read(display) else { return }
            store.originals[display] = table
            store.levels[display] = level
            let scale = CGGammaValue(darkest + (1 - darkest) * level)
            let red = table.red.map { $0 * scale }, green = table.green.map { $0 * scale }, blue = table.blue.map { $0 * scale }
            CGSetDisplayTransferByTable(display, UInt32(red.count), red, green, blue)
        }
    }

    private static func read(_ display: CGDirectDisplayID) -> Table? {
        let size = CGDisplayGammaTableCapacity(display)
        var red = [CGGammaValue](repeating: 0, count: Int(size)), green = red, blue = red, count: UInt32 = 0
        guard CGGetDisplayTransferByTable(display, size, &red, &green, &blue, &count) == .success, count > 0 else { return nil }
        let used = Int(count)
        return Table(red: Array(red.prefix(used)), green: Array(green.prefix(used)), blue: Array(blue.prefix(used)))
    }
}

/// The light under the keys, 0...1, or nil when it cannot be changed now.
enum KeyboardLight {
    static var value: Double? {
        get {
            var value: Float = 0
            return PBKeyboardLightGet(&value) ? Double(value) : nil
        }
        set { if let newValue { _ = PBKeyboardLightSet(Float(newValue)) } }
    }
}

/// Night Shift, from 0 (off) to 1.
enum Warmth {
    static var value: Double? {
        get {
            var value: Float = 0
            return PBWarmthGet(&value) ? Double(value) : nil
        }
        set { if let newValue { _ = PBWarmthSet(Float(newValue)) } }
    }
}
