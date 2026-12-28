import AppKit
import CTrackpad
import PadCore

/// Reads every trackpad, the built-in one and a Magic Trackpad alike.
///
/// It listens all the time (the framework only calls back while something touches the surface), so
/// when the pad opens we already know which fingers were resting. Until then a touch costs almost
/// nothing: it is noted down on the framework's own thread and goes no further.
@MainActor
final class Trackpad {
    struct Frame {
        let device: UnsafeMutableRawPointer
        let pad: PadSize
        let touches: [Engine.Touch]
        /// Seconds since the Mac started, the same clock as `Trackpad.now`.
        let time: Double
    }

    nonisolated static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// Called on the main thread.
    var onFrame: ((Frame) -> Void)?
    /// Whether `onFrame` is called.
    var isActive = false { didSet { board.isActive = isActive } }
    nonisolated fileprivate let board = Board()
    private let motor = DispatchQueue(label: "padbar.haptics", qos: .userInteractive)

    /// The fingers that were already on each device at a given time and still are.
    func resting(since time: Double) -> [UnsafeMutableRawPointer: (pad: PadSize, fingers: Set<Int>)] {
        let down = board.down
        return sizes.reduce(into: [:]) { result, device in
            result[device.key] = (device.value, Set((down[device.key] ?? [:]).filter { $0.value < time }.keys))
        }
    }

    /// Whether what the pointer does comes from a trackpad and not from a mouse.
    var isTouched: Bool { Self.now - board.lastContact < 0.15 }

    /// There is one within reach: an external one, or the built-in one with the lid open.
    var isWithinReach: Bool {
        guard !sizes.keys.contains(where: { !PBDeviceIsBuiltIn($0) }) else { return true }
        return !sizes.isEmpty && !Self.isLidClosed
    }

    static var isLidClosed: Bool {
        let power = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard power != 0 else { return false }
        defer { IOObjectRelease(power) }
        return IORegistryEntryCreateCFProperty(power, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool == true
    }

    private var list: CFArray?
    private var sizes: [UnsafeMutableRawPointer: PadSize] = [:]
    private var actuators: [UnsafeMutableRawPointer: CFTypeRef] = [:]
    private var notifications: IONotificationPortRef?

    var isAvailable: Bool { PBTrackpadAvailable() }
    var devices: [(isBuiltIn: Bool, size: PadSize, haptics: Bool)] {
        sizes.map { (PBDeviceIsBuiltIn($0.key), $0.value, actuators[$0.key] != nil) }
    }
    var mainSize: PadSize {
        (sizes.first { PBDeviceIsBuiltIn($0.key) } ?? sizes.first)?.value ?? .fallback
    }

    var mainDevice: UnsafeMutableRawPointer? { (sizes.first { PBDeviceIsBuiltIn($0.key) } ?? sizes.first)?.key }

    func start() {
        connect()
        // The devices stop reporting after sleep.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reconnect(after: 1) } }
        watchForNewDevices()
    }

    /// `strength` from 0 (nothing) to 1.
    func tap(_ device: UnsafeMutableRawPointer?, _ feel: Feel, strength: Double) {
        guard strength > 0 else { return }
        // The motor takes from 0.3 to 1.45 times its normal click.
        let amplitude = switch feel {
        case .tick: 0.3 + 0.45 * strength
        case .press: 0.4 + 0.6 * strength
        case .stop: 0.6 + 0.85 * strength
        }
        guard let device, let actuator = actuators[device] else { return systemTap(feel) }
        motor.async {
            guard !PBActuatorTap(actuator, Float(amplitude)) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.systemTap(feel) } }
        }
    }

    enum Feel { case tick, press, stop }

    private func systemTap(_ feel: Feel) {
        NSHapticFeedbackManager.defaultPerformer.perform(feel == .stop ? .levelChange : .alignment, performanceTime: .now)
    }

    // MARK: - Devices

    private func connect() {
        let list = PBDeviceCreateList()
        let context = Unmanaged.passUnretained(self).toOpaque()
        for index in 0..<CFArrayGetCount(list) {
            guard let value = CFArrayGetValueAtIndex(list, index) else { continue }
            let device = UnsafeMutableRawPointer(mutating: value)
            var width: Int32 = 0, height: Int32 = 0
            sizes[device] = PBDeviceSize(device, &width, &height)
                ? PadSize(width: Double(width) / 100, height: Double(height) / 100) : .fallback
            actuators[device] = PBActuatorCreate(device)
            PBDeviceStart(device, frameCallback, context)
        }
        self.list = list
    }

    private func disconnect() {
        for device in sizes.keys { PBDeviceStop(device, frameCallback) }
        sizes = [:]; actuators = [:]; board.clear()
        // A last callback may still be running with this device.
        let old = list
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { _ = old }
        list = nil
    }

    private var pendingReconnect: DispatchWorkItem?
    private func reconnect(after delay: Double) {
        pendingReconnect?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.disconnect()
            self?.connect()
        }
        pendingReconnect = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func watchForNewDevices() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifications = port
        IONotificationPortSetDispatchQueue(port, .main)
        let context = Unmanaged.passUnretained(self).toOpaque()
        for event in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let callback: IOServiceMatchingCallback = { context, iterator in
                drain(iterator)
                let trackpad = Unmanaged<Trackpad>.fromOpaque(context!).takeUnretainedValue()
                MainActor.assumeIsolated { trackpad.reconnect(after: 1) }
            }
            let result = IOServiceAddMatchingNotification(
                port, event, IOServiceMatching("AppleMultitouchDevice"), callback, context, &iterator
            )
            // Emptying the iterator arms the notification; what is already there is connected.
            if result == KERN_SUCCESS { drain(iterator) }
        }
    }

    // MARK: - Frames

    fileprivate func received(_ touches: [Engine.Touch], from device: UnsafeMutableRawPointer, at time: Double) {
        guard isActive, let size = sizes[device] else { return }
        onFrame?(Frame(device: device, pad: size, touches: touches, time: time))
    }
}

/// What the framework's thread shares with the main one.
private final class Board: @unchecked Sendable {
    private let lock = NSLock()
    private var active = false
    private var contact = 0.0
    /// When each finger landed.
    private var fingers: [UnsafeMutableRawPointer: [Int: Double]] = [:]

    var isActive: Bool {
        get { lock.withLock { active } }
        set { lock.withLock { active = newValue } }
    }
    var lastContact: Double { lock.withLock { contact } }
    var down: [UnsafeMutableRawPointer: [Int: Double]] { lock.withLock { fingers } }
    func clear() { lock.withLock { fingers = [:] } }

    /// Returns whether the pad wants to know.
    func note(_ touches: [Engine.Touch], on device: UnsafeMutableRawPointer, at time: Double) -> Bool {
        lock.withLock {
            contact = time
            let old = fingers[device] ?? [:]
            fingers[device] = Dictionary(touches.map { ($0.id, old[$0.id] ?? time) }, uniquingKeysWith: { a, _ in a })
            return active
        }
    }
}

private func drain(_ iterator: io_iterator_t) {
    while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
}

/// Runs on the framework's own thread.
private let frameCallback: PBFrameCallback = { device, contacts, count, _, _, context in
    guard let device, let context else { return }
    var touches: [Engine.Touch] = []
    if let contacts {
        for contact in UnsafeBufferPointer(start: contacts, count: count) where contact.state == 3 || contact.state == 4 {
            let p = contact.normalized.position
            touches.append(.init(
                id: Int(contact.identifier),
                position: Point(Double(p.x), 1 - Double(p.y)),
                size: Double(contact.majorAxis)
            ))
        }
    }
    let time = Trackpad.now
    let trackpad = Unmanaged<Trackpad>.fromOpaque(context).takeUnretainedValue()
    guard trackpad.board.note(touches, on: device, at: time) else { return }
    DispatchQueue.main.async { trackpad.received(touches, from: device, at: time) }
}
