import AudioToolbox
import Foundation

/// A sound device, seen as an output or as an input.
struct AudioDevice: Equatable, Sendable {
    let id: AudioObjectID
    let scope: AudioObjectPropertyScope

    static var output: AudioDevice? { current(kAudioDevicePropertyScopeOutput) }
    static var input: AudioDevice? { current(kAudioDevicePropertyScopeInput) }

    private static let system = AudioDevice(id: AudioObjectID(kAudioObjectSystemObject), scope: kAudioObjectPropertyScopeGlobal)
    private static func selector(_ scope: AudioObjectPropertyScope) -> AudioObjectPropertySelector {
        scope == kAudioDevicePropertyScopeInput ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice
    }

    private static func current(_ scope: AudioObjectPropertyScope) -> AudioDevice? {
        system.read(selector(scope), AudioObjectID(kAudioObjectUnknown))
            .flatMap { $0 == kAudioObjectUnknown ? nil : AudioDevice(id: $0, scope: scope) }
    }

    /// The ones macOS offers in Settings, in its order.
    static func all(_ scope: AudioObjectPropertyScope) -> [AudioDevice] {
        var address = system.address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system.id, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system.id, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.map { AudioDevice(id: $0, scope: scope) }.filter { device in
            device.read(kAudioDevicePropertyDeviceCanBeDefaultDevice, UInt32(0)) == 1 && device.read(kAudioDevicePropertyIsHidden, UInt32(0)) != 1
        }
    }

    /// Makes it the one in use.
    func select() { _ = Self.system.write(Self.selector(scope), id) }

    var name: String { text(kAudioObjectPropertyName) ?? "?" }
    /// The same after unplugging it. For a display, what it says of itself: see `Monitor.identity`.
    var uid: String? { text(kAudioDevicePropertyDeviceUID) }

    private func text(_ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var text: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &text) == noErr else { return nil }
        return text?.takeRetainedValue() as String?
    }

    /// Sound that goes out through the cable of a display.
    var isDisplay: Bool { [kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort].contains(transport) }
    private var transport: UInt32 { read(kAudioDevicePropertyTransportType, UInt32(0)) ?? 0 }

    /// An SF Symbol that looks like it.
    var icon: String { Self.icon(name: name, transport: transport, isInput: scope == kAudioDevicePropertyScopeInput) }

    static func icon(name: String, transport: UInt32, isInput: Bool) -> String {
        let name = name.lowercased()
        if name.contains("airpods max") { return "airpods.max" }
        if name.contains("airpods pro") { return "airpods.pro" }
        if name.contains("airpods") { return "airpods.gen3" }
        if name.contains("iphone") { return "iphone" }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "macbook"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        case kAudioDeviceTransportTypeAirPlay: return "airplay.audio"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return ["jbl", "speaker", "boom", "altavoz", "soundlink"].contains(where: name.contains) ? "hifispeaker.fill" : "headphones"
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: return "waveform"
        default: return isInput ? "mic.fill" : "hifispeaker.fill"
        }
    }

    /// 0...1, or nil when the device has no volume of its own (many displays).
    var volume: Double? {
        get { read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)).map(Double.init) }
        nonmutating set { newValue.map { _ = write(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32($0)) } }
    }

    var isMuted: Bool? {
        get { read(kAudioDevicePropertyMute, UInt32(0)).map { $0 != 0 } }
        nonmutating set { newValue.map { _ = write(kAudioDevicePropertyMute, UInt32($0 ? 1 : 0)) } }
    }

    private func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func read<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ initial: T) -> T? {
        var address = address(selector), value = initial, size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(id, &address) else { return nil }
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private func write<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ value: T) -> Bool {
        var address = address(selector), value = value, settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(id, &address, &settable) == noErr, settable.boolValue else { return false }
        return AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }
}
