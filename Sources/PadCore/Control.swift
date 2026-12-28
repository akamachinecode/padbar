public struct ConfigError: Error, CustomStringConvertible, Equatable {
    public let description: String
    public init(_ description: String) { self.description = description }
}

public enum Action: Equatable, Sendable {
    case keys(KeyCombo)
    case media(MediaKey)
    case toggle(Toggle)
    case system(SystemAction)
    /// An app by name, a file or a URL.
    case open(String)
    case shell(String)
    case type(String)
    /// A shortcut from the Shortcuts app, by name.
    case shortcut(String)
    /// Changes the pad to another page while it stays open.
    case page(String)

    public enum MediaKey: String, CaseIterable, Sendable { case playPause, next, previous }
    public enum Toggle: String, CaseIterable, Sendable { case mute, micMute }
    public enum SystemAction: String, CaseIterable, Sendable { case missionControl, appWindows, desktop, lock, sleepDisplay }
}

public enum SliderTarget: Equatable, Sendable {
    case volume
    /// The screen under the pointer.
    case brightness
    /// Every screen, each keeping its difference with the rest.
    case screens
    case mic
    /// The light under the keys.
    case keyboard
    /// The position in what is playing.
    case track
    /// The volume of the music app alone.
    case music
    /// How warm Night Shift makes the screen; none turns it off.
    case warmth
    /// `get` prints 0–100; `set` receives the new value in $VALUE.
    case shell(get: String, set: String)

    static let names: [(String, SliderTarget)] = [
        ("volume", .volume), ("brightness", .brightness), ("screens", .screens), ("mic", .mic), ("keyboard", .keyboard), ("track", .track),
        ("music", .music), ("warmth", .warmth),
    ]
}

/// What a control lets you choose from by sliding. It changes on lift.
public enum Choice: String, CaseIterable, Sendable {
    case apps
    /// Where the sound comes out, and which microphone is in use.
    case output, input
    /// The tabs of the browser in front, as pages in small.
    case tabs
    /// What the app in front has open: conversations, sessions, tabs… One name below the other.
    case list
}

public struct Control: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case slider(SliderTarget)
        case button(Action)
        case steps(back: Action, forward: Action)
        case choose(Choice)
        /// The screen in small: what the finger covers is where the window in front goes.
        case window
        /// A free area where each shape runs an action.
        case draw([Shape])
    }

    public var kind: Kind
    public var label: String
    /// An SF Symbol, or empty.
    public var icon: String
    /// One of `colours`, or empty.
    public var color: String
    /// Button only: close the pad first, so the trackpad is free (and out of the picture) for the action.
    public var closes: Bool
    /// Steps and choices only: millimetres of travel per step.
    public var every: Double

    public static let everyLimits = 2.0...60.0
    public static let defaultEvery = 10.0
    /// The system colours, so each one adapts to light and dark on its own.
    public static let colours = [
        "red", "orange", "yellow", "green", "mint", "teal", "cyan", "blue", "indigo", "purple", "pink", "brown", "gray",
    ]

    public init(
        kind: Kind, label: String, icon: String = "", color: String = "", closes: Bool = false, every: Double = defaultEvery
    ) {
        self.kind = kind; self.label = label; self.icon = icon; self.color = color; self.closes = closes; self.every = every
    }
}
