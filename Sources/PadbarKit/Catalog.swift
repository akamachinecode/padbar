import PadCore

/// The ready-made actions of the editor, and how every action is called on screen.
struct ActionPreset: Identifiable {
    let title: String
    let icon: String
    let action: Action
    /// Only makes sense with the pad out of the way.
    var closes = false
    var id: String { title }

    static let sections: [(title: String, presets: [ActionPreset])] = [
        (tr("Music and sound"), [
            .init(title: tr("Pause"), icon: "playpause.fill", action: .media(.playPause)),
            .init(title: tr("Next"), icon: "forward.fill", action: .media(.next)),
            .init(title: tr("Previous"), icon: "backward.fill", action: .media(.previous)),
            .init(title: tr("Mute"), icon: "speaker.slash.fill", action: .toggle(.mute)),
            .init(title: tr("Mic"), icon: "mic.fill", action: .toggle(.micMute)),
        ]),
        (tr("Screenshots"), [
            keys(tr("Screenshot"), "camera.viewfinder", "cmd+shift+4", closes: true),
            keys(tr("Copy area"), "doc.on.clipboard", "cmd+shift+ctrl+4", closes: true),
            keys(tr("Whole screen"), "macwindow", "cmd+shift+3", closes: true),
            keys(tr("Record"), "record.circle", "cmd+shift+5", closes: true),
        ]),
        ("Mac", [
            .init(title: "Mission Control", icon: "rectangle.3.group", action: .system(.missionControl), closes: true),
            .init(title: tr("App windows"), icon: "macwindow.on.rectangle", action: .system(.appWindows), closes: true),
            .init(title: tr("Desktop"), icon: "menubar.dock.rectangle", action: .system(.desktop), closes: true),
            keys("Spotlight", "magnifyingglass", "cmd+space", closes: true),
            .init(title: tr("Lock"), icon: "lock.fill", action: .system(.lock), closes: true),
            .init(title: tr("Display off"), icon: "moon.fill", action: .system(.sleepDisplay), closes: true),
        ]),
        (tr("Edit"), [
            keys(tr("Copy"), "doc.on.doc", "cmd+c"), keys(tr("Paste"), "doc.on.clipboard.fill", "cmd+v"),
            keys(tr("Cut"), "scissors", "cmd+x"), keys(tr("Undo"), "arrow.uturn.backward", "cmd+z"),
            keys(tr("Redo"), "arrow.uturn.forward", "cmd+shift+z"), keys(tr("Select All"), "character.cursor.ibeam", "cmd+a"),
            keys(tr("Save"), "square.and.arrow.down", "cmd+s"), keys(tr("Find"), "text.magnifyingglass", "cmd+f"),
        ]),
        (tr("Windows and tabs"), [
            keys(tr("New tab"), "plus", "cmd+t"), keys(tr("Close tab"), "xmark", "cmd+w"),
            keys(tr("Reopen tab"), "arrow.uturn.backward.square", "cmd+shift+t"),
            keys(tr("Next tab"), "arrow.right.square", "ctrl+tab"),
            keys(tr("Previous tab"), "arrow.left.square", "ctrl+shift+tab"),
            keys(tr("Back"), "chevron.left", "cmd+leftbracket"), keys(tr("Forward"), "chevron.right", "cmd+rightbracket"),
            keys(tr("Reload"), "arrow.clockwise", "cmd+r"), keys(tr("Minimize"), "minus", "cmd+m"),
            keys(tr("Full screen"), "arrow.up.left.and.arrow.down.right", "ctrl+cmd+f"),
        ]),
    ]

    private static func keys(_ title: String, _ icon: String, _ combo: String, closes: Bool = false) -> ActionPreset {
        .init(title: title, icon: icon, action: .keys(try! KeyCombo(combo)), closes: closes)
    }

    static func matching(_ action: Action) -> ActionPreset? {
        sections.lazy.flatMap(\.presets).first { $0.action == action }
    }
}

extension Action {
    /// What it does, in a few words.
    var title: String {
        if let preset = ActionPreset.matching(self) { return preset.title }
        switch self {
        case .keys(let combo): return combo.symbols
        case .open(let target): return target.split(separator: "/").last.map(String.init) ?? target
        case .shell(let command): return command
        case .type(let text): return text.split(whereSeparator: \.isNewline).first.map(String.init) ?? tr("Return")
        case .shortcut(let name), .page(let name): return name
        case .media, .toggle, .system: return "—"
        }
    }
}

/// What can be put on the pad. First what a keyboard does badly or not at all.
struct GalleryItem: Identifiable {
    let title: String
    let detail: String
    let control: Control
    /// Columns and rows it takes when there is room.
    let size: (width: Int, height: Int)
    var id: String { title }

    static let sections: [(title: String, items: [GalleryItem])] = [
        (tr("Slide to adjust"), [
            slider(tr("Brightness"), tr("All your displays at once"), "sun.max.fill", "yellow", .screens),
            slider(tr("Brightness of one display"), tr("The one with the pointer"), "display", "yellow", .brightness),
            slider(tr("Volume"), tr("Your Mac's"), "speaker.wave.2.fill", "blue", .volume),
            slider(tr("Music"), tr("Only Spotify or Music, leaving the rest alone"), "music.note", "pink", .music),
            slider(tr("Warmth"), tr("Night Shift, from none to a lot"), "sun.horizon.fill", "orange", .warmth),
            slider(tr("Now playing"), tr("Pause, next, and jump to any point"), "waveform", "", .track, size: (4, 1)),
            slider(tr("Microphone"), tr("How loud you sound"), "mic.fill", "red", .mic),
            slider(tr("Keyboard light"), tr("The one on this Mac"), "light.max", "", .keyboard),
            .init(
                title: tr("Your commands"), detail: tr("One reads the value, another changes it"),
                control: Control(kind: .slider(.shell(get: "echo 50", set: "echo $VALUE")), label: tr("My value"), icon: "terminal.fill"), size: (1, 3)
            ),
        ]),
        (tr("Slide to choose"), [
            choose(tr("Output"), tr("Speakers, headphones or display"), "hifispeaker.fill", .output),
            choose(tr("Input"), tr("Which microphone is used"), "mic.fill", .input),
            choose("Apps", tr("The open ones, most recent first"), "square.stack.3d.up.fill", .apps),
            choose(tr("Tabs"), tr("Your browser's, as thumbnails"), "rectangle.on.rectangle", .tabs, size: (4, 2)),
            choose(tr("In this app"), tr("Its chats, sessions or lists"), "list.bullet", .list, size: (4, 2)),
        ]),
        (tr("Place"), [
            .init(
                title: tr("Window"), detail: tr("Draw where on the screen it goes"),
                control: Control(kind: .window, label: tr("Window"), icon: "macwindow"), size: (4, 2)
            ),
        ]),
        (tr("An action every few millimetres"), [
            steps(tr("Spaces"), "rectangle.split.3x1", 25, "ctrl+left", "ctrl+right"),
            steps(tr("Dates"), "calendar", 12, "cmd+left", "cmd+right"),
            steps(tr("Undo and redo"), "clock.arrow.circlepath", 8, "cmd+z", "cmd+shift+z"),
            steps("Zoom", "plus.magnifyingglass", 8, "cmd+minus", "cmd+equal"),
            steps("Cursor", "arrow.left.and.right.text.vertical", 4, "left", "right"),
        ]),
        (tr("Tap or draw"), [
            .init(title: tr("Mic"), detail: tr("Mute it in every app"), control: Control(kind: .button(.toggle(.micMute)), label: tr("Mic"), icon: "mic.fill"), size: (1, 1)),
            .init(title: tr("Pause"), detail: tr("Whatever is playing"), control: Control(kind: .button(.media(.playPause)), label: tr("Pause"), icon: "playpause.fill"), size: (1, 1)),
            .init(title: tr("Button"), detail: tr("A shortcut, an app, a command…"), control: Control(kind: .button(.system(.missionControl)), label: "Mission Control", icon: "rectangle.3.group", closes: true), size: (1, 1)),
            .init(
                title: tr("Drawing"), detail: tr("Each stroke does something"),
                control: Control(kind: .draw([Shape(.known(.circle), action: .system(.missionControl))]), label: tr("Draw"), icon: "scribble.variable"), size: (3, 2)
            ),
        ]),
    ]

    static let all = sections.flatMap(\.items)

    private static func slider(
        _ title: String, _ detail: String, _ icon: String, _ color: String, _ target: SliderTarget, size: (Int, Int) = (1, 3)
    ) -> GalleryItem {
        .init(title: title, detail: detail, control: Control(kind: .slider(target), label: title, icon: icon, color: color), size: size)
    }
    private static func choose(_ title: String, _ detail: String, _ icon: String, _ choice: Choice, size: (Int, Int) = (3, 1)) -> GalleryItem {
        .init(title: title, detail: detail, control: Control(kind: .choose(choice), label: title, icon: icon, every: 12), size: size)
    }
    private static func steps(_ title: String, _ icon: String, _ every: Double, _ back: String, _ forward: String) -> GalleryItem {
        let back = try! KeyCombo(back), forward = try! KeyCombo(forward)
        return .init(
            title: title, detail: tr("\(back.symbols)  and  \(forward.symbols)"),
            control: Control(kind: .steps(back: .keys(back), forward: .keys(forward)), label: title, icon: icon, every: every), size: (3, 1)
        )
    }
}

extension Shape.Known {
    var title: String {
        switch self {
        case .circle: tr("Circle")
        case .triangle: tr("Triangle")
        case .check: tr("Check")
        case .caret: tr("Caret")
        case .z: "Z"
        case .l: "L"
        case .up: tr("Up")
        case .down: tr("Down")
        case .left: tr("Left")
        case .right: tr("Right")
        }
    }
}

extension Shape {
    var title: String {
        switch form {
        case .known(let known): known.title
        case .own(let name, _): name
        }
    }
}
