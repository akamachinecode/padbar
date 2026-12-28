import AppKit
import PadCore

extension Action {
    /// `.page` is not here: only an open pad can change its page.
    @MainActor
    func perform() {
        switch self {
        case .keys(let combo): Self.send(combo)
        case .media(let key): Self.send(key)
        case .shell(let command): Shell.run(command)
        case .open(let target): Self.launch(target)
        case .type(let text): Self.write(text)
        case .shortcut(let name): Shell.run("/usr/bin/shortcuts", ["run", name])
        case .system(let action): Self.run(action)
        case .toggle(let toggle):
            let device = toggle == .mute ? AudioDevice.output : AudioDevice.input
            if let muted = device?.isMuted { device?.isMuted = !muted }
        case .page: break
        }
    }

    /// A private source with explicit flags, so the key held to open the pad is not added.
    private static func post(key: CGKeyCode, flags: CGEventFlags, text: [UniChar]? = nil) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = flags
            if let text { event?.keyboardSetUnicodeString(stringLength: text.count, unicodeString: text) }
            event?.setIntegerValueField(.eventSourceUserData, value: ownEventMark)
            event?.post(tap: .cghidEventTap)
        }
    }

    private static func send(_ combo: KeyCombo) {
        post(key: combo.keyCode, flags: CGEventFlags(rawValue: combo.flags.rawValue))
    }

    /// One character per event, whatever the keyboard layout. New lines and tabs are real keys.
    private static func write(_ text: String) {
        for character in text {
            switch character {
            case "\n", "\r\n", "\r": post(key: 36, flags: [])
            case "\t": post(key: 48, flags: [])
            default: post(key: 0, flags: [], text: Array(String(character).utf16))
            }
        }
    }

    private static func send(_ key: MediaKey) {
        let code: Int = switch key { case .playPause: 16; case .next: 17; case .previous: 18 } // NX_KEYTYPE_*
        for state in [0xa, 0xb] { // key down, key up
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)), timestamp: 0,
                windowNumber: 0, context: nil, subtype: 8, data1: code << 16 | state << 8, data2: -1
            )?.cgEvent
            event?.setIntegerValueField(.eventSourceUserData, value: ownEventMark)
            event?.post(tap: .cghidEventTap)
        }
    }

    @MainActor
    private static func run(_ action: SystemAction) {
        let missionControl = "/System/Applications/Mission Control.app"
        switch action {
        case .missionControl: Shell.run("/usr/bin/open", [missionControl])
        case .desktop: Shell.run("/usr/bin/open", [missionControl, "--args", "1"])
        case .appWindows: Shell.run("/usr/bin/open", [missionControl, "--args", "2"])
        case .lock: if let combo = try? KeyCombo("ctrl+cmd+q") { send(combo) }
        case .sleepDisplay: Shell.run("/usr/bin/pmset", ["displaysleepnow"])
        }
    }

    private static func launch(_ target: String) {
        if target.contains("://"), let url = URL(string: target) {
            NSWorkspace.shared.open(url)
        } else if target.hasPrefix("/") || target.hasPrefix("~") {
            NSWorkspace.shared.open(URL(fileURLWithPath: (target as NSString).expandingTildeInPath))
        } else {
            Shell.run("/usr/bin/open", ["-a", target])
        }
    }
}
