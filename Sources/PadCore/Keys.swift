/// Raw values match CGEventFlags, so the app can pass them straight through.
public struct KeyFlags: OptionSet, Hashable, Sendable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }

    public static let shift = KeyFlags(rawValue: 0x20000)
    public static let control = KeyFlags(rawValue: 0x40000)
    public static let option = KeyFlags(rawValue: 0x80000)
    public static let command = KeyFlags(rawValue: 0x100000)
    public static let numericPad = KeyFlags(rawValue: 0x200000)
    public static let fn = KeyFlags(rawValue: 0x800000)

    // Which side is pressed (IOLLEvent.h, NX_DEVICE*KEYMASK).
    static let leftControl = KeyFlags(rawValue: 0x1)
    static let leftShift = KeyFlags(rawValue: 0x2)
    static let rightShift = KeyFlags(rawValue: 0x4)
    static let leftCommand = KeyFlags(rawValue: 0x8)
    static let rightCommand = KeyFlags(rawValue: 0x10)
    static let leftOption = KeyFlags(rawValue: 0x20)
    static let rightOption = KeyFlags(rawValue: 0x40)
    static let rightControl = KeyFlags(rawValue: 0x2000)

    static let families: KeyFlags = [.shift, .control, .option, .command, .fn]
}

/// The modifiers that open the pad while they are held, such as "fn", "rightCmd" or "ctrl+option".
public struct HoldKeys: Equatable, Sendable {
    let families: KeyFlags
    let sides: KeyFlags
    /// As it is written in the config.
    public let text: String

    /// The flags to take off the events that go through while it is held.
    public var flags: KeyFlags { families.union(sides) }

    public init(_ text: String) throws {
        var families: KeyFlags = []
        var sides: KeyFlags = []
        for part in text.split(separator: "+") {
            let name = part.trimmed.lowercased()
            guard let (family, side) = Self.names[name] else {
                throw ConfigError(tr("hold: unknown key “\(part.trimmed)”. Use fn, cmd, ctrl, option or shift, or one side: rightCmd, leftOption…"))
            }
            families.formUnion(family)
            sides.formUnion(side)
        }
        guard !families.isEmpty else { throw ConfigError(tr("hold: the key is missing")) }
        self.families = families
        self.sides = sides
        self.text = text
    }

    /// True when exactly these modifiers are down: an extra one means the user is typing a shortcut.
    public func matches(_ flags: KeyFlags) -> Bool {
        flags.intersection(.families) == families && flags.isSuperset(of: sides)
    }

    /// Same, without telling left from right.
    public func matchesEitherSide(_ flags: KeyFlags) -> Bool { flags.intersection(.families) == families }

    private static let names: [String: (KeyFlags, KeyFlags)] = {
        var names: [String: (KeyFlags, KeyFlags)] = ["fn": (.fn, []), "globe": (.fn, [])]
        let modifiers: [([String], KeyFlags, KeyFlags, KeyFlags)] = [
            (["cmd", "command"], .command, .leftCommand, .rightCommand),
            (["ctrl", "control"], .control, .leftControl, .rightControl),
            (["alt", "option", "opt"], .option, .leftOption, .rightOption),
            (["shift"], .shift, .leftShift, .rightShift),
        ]
        for (aliases, family, left, right) in modifiers {
            for alias in aliases {
                names[alias] = (family, [])
                names["left" + alias] = (family, left)
                names["right" + alias] = (family, right)
            }
        }
        return names
    }()
}

/// A shortcut to send, such as "cmd+shift+4". Key codes are positions on the keyboard (US names).
public struct KeyCombo: Equatable, Sendable {
    public let keyCode: UInt16
    public let flags: KeyFlags

    public init(_ text: String) throws {
        var flags: KeyFlags = []
        var key: UInt16?
        for part in text.split(separator: "+") {
            let name = part.trimmed.lowercased()
            if let modifier = Self.modifiers[name] {
                flags.formUnion(modifier)
            } else if let code = Self.codes[name], key == nil {
                key = code
                // Real arrow and function keys carry these flags, and system shortcuts check them.
                if Self.arrows.contains(name) { flags.formUnion([.fn, .numericPad]) }
                if name.count > 1, name.hasPrefix("f"), Int(name.dropFirst()) != nil { flags.insert(.fn) }
            } else {
                throw ConfigError(tr("keys: cannot read “\(part.trimmed)” in “\(text)”"))
            }
        }
        guard let key else { throw ConfigError(tr("keys: the key is missing in “\(text)”")) }
        self.keyCode = key
        self.flags = flags
    }

    /// A combination just pressed. Nil when it is a key the config has no name for.
    public init?(keyCode: UInt16, flags: KeyFlags) {
        guard let name = Self.names[keyCode] else { return nil }
        let modifiers = Self.order.filter { flags.contains($0.flag) }.map(\.name)
        try? self.init((modifiers + [name]).joined(separator: "+"))
    }

    /// As it is written in the config, such as "cmd+shift+4".
    public var text: String { (Self.order.filter { flags.contains($0.flag) }.map(\.name) + [name]).joined(separator: "+") }

    /// As macOS menus show it, such as "⇧⌘4".
    public var symbols: String {
        Self.order.reversed().filter { flags.contains($0.flag) }.map(\.symbol).joined()
            + (Self.keySymbols[name] ?? (name.count == 1 ? name.uppercased() : name.prefix(1).uppercased() + name.dropFirst()))
    }

    private var name: String { Self.names[keyCode] ?? "?" }

    /// `fn` is left out: the arrows and the function keys carry it on their own.
    private static let order: [(flag: KeyFlags, name: String, symbol: String)] = [
        (.command, "cmd", "⌘"), (.shift, "shift", "⇧"), (.option, "option", "⌥"), (.control, "ctrl", "⌃"),
    ]
    private static let keySymbols: [String: String] = [
        "left": "←", "right": "→", "up": "↑", "down": "↓", "return": "↩", "tab": "⇥", "space": tr("Space"),
        "delete": "⌫", "forwarddelete": "⌦", "escape": "⎋", "home": "↖", "end": "↘", "pageup": "⇞", "pagedown": "⇟",
        "equal": "=", "minus": "-", "leftbracket": "[", "rightbracket": "]", "quote": "'", "semicolon": ";",
        "backslash": "\\", "comma": ",", "slash": "/", "period": ".", "grave": "`",
    ]
    /// Some keys have two names; this picks the one to write.
    private static let names: [UInt16: String] = Dictionary(
        codes.filter { !["enter", "backspace", "esc"].contains($0.key) }.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a }
    )

    private static let modifiers: [String: KeyFlags] = [
        "cmd": .command, "command": .command, "ctrl": .control, "control": .control,
        "alt": .option, "option": .option, "opt": .option, "shift": .shift, "fn": .fn,
    ]
    private static let arrows: Set<String> = ["left", "right", "up", "down"]
    private static let codes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
        "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21,
        "6": 22, "5": 23, "equal": 24, "9": 25, "7": 26, "minus": 27, "8": 28, "0": 29,
        "rightbracket": 30, "o": 31, "u": 32, "leftbracket": 33, "i": 34, "p": 35, "return": 36,
        "enter": 36, "l": 37, "j": 38, "quote": 39, "k": 40, "semicolon": 41, "backslash": 42,
        "comma": 43, "slash": 44, "n": 45, "m": 46, "period": 47, "tab": 48, "space": 49,
        "grave": 50, "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "f9": 101, "f10": 109, "f11": 103, "f12": 111, "f13": 105, "f14": 107, "f15": 113,
        "f16": 106, "f17": 64, "f18": 79, "f19": 80, "f20": 90,
        "home": 115, "pageup": 116, "forwarddelete": 117, "end": 119, "pagedown": 121,
        "left": 123, "right": 124, "down": 125, "up": 126,
    ]
}

extension Substring {
    var trimmed: String {
        var s = self
        while s.first == " " { s.removeFirst() }
        while s.last == " " { s.removeLast() }
        return String(s)
    }
}
