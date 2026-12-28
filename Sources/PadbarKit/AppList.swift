import AppKit
import PadCore

/// What an app has open, such as tabs, conversations or sessions, and how to go to each one.
struct AppList: @unchecked Sendable {
    struct Item {
        let id: AnyHashable
        let name: String
        /// What helps to tell it apart, such as its project.
        var detail = ""
        /// Only where the app itself gives pictures.
        var picture: (() -> NSImage?)?
        let open: () -> Void
    }

    struct App {
        let pid: pid_t
        let bundle: String
        let url: URL?

        init?(_ app: NSRunningApplication?) {
            guard let app, let bundle = app.bundleIdentifier else { return nil }
            pid = app.processIdentifier; self.bundle = bundle; url = app.bundleURL
        }

        var element: AXUIElement {
            let element = AXUIElementCreateApplication(pid)
            // A hung app must not hold the ones that come after.
            AXUIElementSetMessagingTimeout(element, 0.25)
            return element
        }
    }

    let items: [Item]
    /// The one on screen, if it is one of these.
    let selected: Int?

    /// Takes from some milliseconds to half a second. Nil when the app does not say.
    static func read(_ app: App) -> AppList? {
        switch app.bundle {
        case Ardia.bundle: return Ardia.read()
        case Portplane.bundle: return Portplane.read(app)
        default:
            let element = app.element
            return (places[app.bundle] ?? [.menu, .tabs, .rows()]).lazy.compactMap { $0.read(element) }.first
        }
    }

    // MARK: - By accessibility

    /// Where an app has its list.
    private enum Place {
        /// The menu of the menu bar with the tabs of a browser made from Chromium. It is there in full
        /// screen too, where the browser has no tabs on show.
        case menu
        /// The tabs of the window.
        case tabs
        /// The rows of the list at the left, or only some of them.
        case rows((AXUIElement) -> Bool = { _ in true })
        /// The links of the lists in the sidebar of a web app.
        case links
        /// The buttons or tabs of a web app with a class of their own.
        case marked(String)

        func read(_ app: AXUIElement) -> AppList? {
            guard let window: AXUIElement = app.read(kAXFocusedWindowAttribute) ?? app.read(kAXMainWindowAttribute) else { return nil }
            let entries: [AXUIElement]
            switch self {
            case .menu: entries = AppList.menu(app)
            case .tabs:
                // Safari has them in a group of its own.
                entries = window.first { [kAXTabGroupRole, "AXOpaqueProviderGroup"].contains($1) ? $0.all(depth: 5) { element, _ in element.read(kAXSubroleAttribute) == "AXTabButton" } : [] }
            case .rows(let isWanted):
                guard let frame = window.frame else { return nil }
                entries = window.first { element, role in
                    guard [kAXOutlineRole, kAXListRole, kAXTableRole].contains(role), let list = element.frame,
                          list.minX < frame.midX, list.width < frame.width * 0.6 else { return [] }
                    // The titles between the rows cannot be selected.
                    return element.rows.filter { ($0.button != nil || $0.canSelect) && isWanted($0) }
                }
            case .links:
                entries = window.first { element, role in
                    guard element.read(kAXSubroleAttribute) == "AXLandmarkNavigation" else { return [] }
                    return element.all(depth: 12) { $1 == kAXListRole }.flatMap { $0.all(depth: 10) { $1 == "AXLink" } }
                }
            case .marked(let name):
                entries = window.all(depth: 40) { [kAXButtonRole, kAXRadioButtonRole].contains($1) && ($0.read("AXDOMClassList") as [String]?)?.contains(name) == true }
            }
            // A row without a name is a title, or holds something else.
            let named = entries.map { (entry: $0, label: $0.label) }.filter { !$0.label.name.isEmpty }
            guard !named.isEmpty else { return nil }
            let names = named.map(\.label.name)
            let title: String = window.read(kAXTitleAttribute) ?? ""
            let selected: Int? = if case .menu = self {
                AppList.selected(names, window: title, marked: named.firstIndex { ($0.entry.read(kAXMenuItemMarkCharAttribute) as String?)?.isEmpty == false })
            } else {
                named.firstIndex { $0.entry.isCurrent } ?? AppList.selected(names, window: title, marked: nil)
            }
            return AppList(items: named.map { entry, label in
                Item(id: entry, name: label.name, detail: label.detail) { entry.open() }
            }, selected: selected)
        }
    }

    /// The ones that are not in the places where anyone would look.
    private static let places: [String: [Place]] = [
        "com.t3tools.t3code": [.marked("group/sidebar-row")],
        "com.anthropic.claudefordesktop": [.links],
        "com.superlogical.rex": [.rows()],
        "com.apple.reminders": [.rows()],
        "com.tinyspeck.slackmacgap": [.rows()],
        // "See more" and the like are rows too, but have no menu.
        "com.microsoft.teams2": [.rows { ($0.read("AXDOMIdentifier") as String?)?.hasPrefix("menu") == true }],
        // The accounts are at the top level, and choosing one only folds it.
        "com.microsoft.Outlook": [.rows { ($0.read(kAXDisclosureLevelAttribute) ?? 0) > 0 }],
        // Its search has tabs too.
        "notion.id": [.marked("notion-virtual-tab")],
        "app.zen-browser.zen": [.tabs],
        "com.apple.Safari": [.tabs],
    ]

    /// Web apps say nothing until someone asks for their accessibility, and then need two seconds to
    /// have it ready. It stays on until they quit.
    static func wake(_ app: App) {
        let isGecko = ["app.zen-browser.zen", "org.mozilla.firefox"].contains(app.bundle)
        AXUIElementSetAttributeValue(app.element, (isGecko ? "AXEnhancedUserInterface" : "AXManualAccessibility") as CFString, kCFBooleanTrue)
    }

    /// Known by what they do, which is the same in every language. They are the last of their menu.
    private static func menu(_ app: AXUIElement) -> [AXUIElement] {
        func isTab(_ entry: AXUIElement) -> Bool { entry.read(kAXIdentifierAttribute) == "activateTab:" }
        guard let bar: AXUIElement = app.read(kAXMenuBarAttribute) else { return [] }
        for menu in bar.children {
            guard let entries = menu.children.first?.children, let last = entries.last, isTab(last) else { continue }
            return entries.filter(isTab)
        }
        return []
    }

    /// The window is called "Page - Browser", or "Chat | Name" in Teams. The mark in the menu takes a
    /// second to follow a change of tab, so it only tells apart the ones with the same title.
    static func selected(_ titles: [String], window: String, marked: Int?) -> Int? {
        func match(_ title: String, _ window: Substring) -> Int {
            guard !title.isEmpty else { return 0 }
            // Long titles come cut.
            if title.last == "…" { return window.hasPrefix(title.dropLast()) ? title.count : 0 }
            guard window.hasPrefix(title) else { return 0 }
            let rest = window.dropFirst(title.count)
            // Slack says what kind of conversation it is: "Name (Channel) - Team - Slack".
            return rest.isEmpty || [" - ", " — ", " (", " | "].contains(where: rest.hasPrefix) ? title.count : 0
        }
        for window in [window[...], window.range(of: " | ").map { window[$0.upperBound...] } ?? ""] {
            let best = titles.map { match($0, window) }.max() ?? 0
            guard best > 0 else { continue }
            if let marked, match(titles[marked], window) == best { return marked }
            return titles.firstIndex { match($0, window) == best }
        }
        return marked
    }
}

private extension AXUIElement {
    var children: [AXUIElement] { read(kAXChildrenAttribute) ?? [] }

    /// Goes through everything inside, in reading order and without entering what the app shows in
    /// the middle, which can be huge. `visit` says whether to go on inside.
    private func walk(depth: Int, _ left: inout Int, _ visit: (AXUIElement, String) -> Bool) {
        guard depth > 0 else { return }
        for child in children {
            guard left > 0 else { return }
            left -= 1
            guard child.read(kAXSubroleAttribute) != "AXLandmarkMain" else { continue }
            if visit(child, child.read(kAXRoleAttribute) ?? "") { child.walk(depth: depth - 1, &left, visit) }
        }
    }

    /// The ones that match, without looking inside them.
    func all(depth: Int, _ isMatch: (AXUIElement, String) -> Bool) -> [AXUIElement] {
        var found: [AXUIElement] = [], left = 3000
        walk(depth: depth, &left) { element, role in
            guard isMatch(element, role) else { return true }
            found.append(element)
            return false
        }
        return found
    }

    /// What the first element that has something gives.
    func first(_ get: (AXUIElement, String) -> [AXUIElement]) -> [AXUIElement] {
        var found: [AXUIElement] = [], left = 3000
        walk(depth: 40, &left) { element, role in
            guard found.isEmpty else { return false }
            found = get(element, role)
            return found.isEmpty
        }
        return found
    }

    /// Without the sections, which are rows with others inside.
    var rows: [AXUIElement] {
        all(depth: 6) { $1 == kAXRowRole }.flatMap { row in
            let inside = row.rows
            return inside.isEmpty ? [row] : inside
        }
    }

    var texts: [String] {
        all(depth: 8) { [kAXStaticTextRole, kAXTextFieldRole].contains($1) }.compactMap { $0.read(kAXValueAttribute) ?? $0.read(kAXDescriptionAttribute) }.filter { !$0.isEmpty }
    }

    var label: (name: String, detail: String) {
        let own = [kAXTitleAttribute, kAXDescriptionAttribute].lazy.compactMap { self.read($0) as String? }.first { !$0.isEmpty }
        guard let own else {
            // Outlook writes the address under the name, and its cell says "Inbox; 12 unread messages".
            let name = texts.first.map { String($0.prefix { !$0.isNewline }) } ?? ""
            let cell: String = children.first?.read(kAXDescriptionAttribute) ?? ""
            return (name, cell.hasPrefix(name + ";") ? cell.dropFirst(name.count).filter(\.isNumber) : "")
        }
        // Some say everything about it in one go, and write only what matters.
        switch read(kAXRoleAttribute) as String? {
        case kAXButtonRole:
            // T3 Code: the project, the state or the time, and the title.
            let texts = texts
            if texts.count > 2, own.hasPrefix(texts[2]) { return (texts[2], "\(texts[1]) · \(texts[0])") }
        case kAXRowRole:
            // Teams says "Meeting chat Name".
            if let text = texts.first, own.contains(text) { return (text, "") }
        // Notion says which ones are pinned.
        case kAXRadioButtonRole where own.hasSuffix(", pinned"): return (String(own.dropLast(8)), "")
        default: break
        }
        return (own, "")
    }

    var isCurrent: Bool {
        if let current: String = read("AXARIACurrent"), !current.isEmpty, current != "false" { return true }
        return read(kAXSelectedAttribute) == true || read(kAXRoleAttribute) == kAXRadioButtonRole && read(kAXValueAttribute) == 1
    }

    private var canPress: Bool {
        var names: CFArray?
        return AXUIElementCopyActionNames(self, &names) == .success && (names as? [String])?.contains(kAXPressAction) == true
    }

    var canSelect: Bool {
        var can = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(self, kAXSelectedAttribute as CFString, &can) == .success && can.boolValue
    }

    /// What to press to open it: itself, or what fills it if it is a row.
    var button: AXUIElement? { canPress ? self : children.first { $0.read(kAXRoleAttribute) == kAXRadioButtonRole && $0.canPress } }

    func open() {
        if let button { AXUIElementPerformAction(button, kAXPressAction as CFString) } else { AXUIElementSetAttributeValue(self, kAXSelectedAttribute as CFString, kCFBooleanTrue) }
    }
}

// MARK: - By their own commands

/// The tabs of the space on show, as in its sidebar. Private windows are never told.
enum Ardia {
    static let bundle = "com.ardia.browser"

    struct Tree: Decodable { let windows: [Window] }
    struct Window: Decodable { let focused: Bool, spaces: [Space] }
    struct Space: Decodable { let shown: Bool, activeTab: String?, topApps: [Node], pinned: [Node], tabs: [Node] }
    /// A tab, or a group with some.
    struct Node: Decodable {
        let id: String, title: String?, customTitle: String?, asleep: Bool?, items: [Node]?
        var all: [Node] { items?.flatMap(\.all) ?? [self] }
    }

    static func read() -> AppList? { Shell.output("ardia", ["tabs", "--json"]).flatMap(list) }

    static func list(_ data: Data) -> AppList? {
        guard let tree = try? JSONDecoder().decode(Tree.self, from: data), let space = tree.windows.first(where: \.focused)?.spaces.first(where: \.shown) else { return nil }
        let tabs = (space.topApps + space.pinned + space.tabs).flatMap(\.all)
        guard !tabs.isEmpty else { return nil }
        return AppList(items: tabs.map { tab in
            AppList.Item(
                id: tab.id, name: [tab.customTitle, tab.title].lazy.compactMap { $0 }.first { !$0.isEmpty } ?? tr("New tab"),
                // A sleeping one has no page to look at, and it is not worth waking it.
                picture: tab.asleep == true ? nil : { picture(tab.id) }
            ) { _ = Shell.output("ardia", ["tabs", "activate", tab.id]) }
        }, selected: tabs.firstIndex { $0.id == space.activeTab })
    }

    private struct Shot: Decodable { let data: Data }

    private static func picture(_ id: String) -> NSImage? {
        Shell.output("ardia", ["call", "tabs.screenshot", "--json", "-p", "tab=\(id)", "-p", "maxEdge:=360"])
            .flatMap { try? JSONDecoder().decode(Shot.self, from: $0) }.flatMap { NSImage(data: $0.data) }
    }
}

/// The servers that are running; choosing one opens it in the browser.
enum Portplane {
    static let bundle = "dev.portplane.app"

    struct Machine: Decodable { let apps: [Server] }
    struct Server: Decodable { let id: String, label: String, project: String, state: String, url: String? }

    static func read(_ app: AppList.App) -> AppList? {
        guard let program = app.url?.appendingPathComponent("Contents/MacOS/portplane").path else { return nil }
        return Shell.output(program, ["ls", "--json"]).flatMap(list)
    }

    static func list(_ data: Data) -> AppList? {
        guard let machine = try? JSONDecoder().decode(Machine.self, from: data) else { return nil }
        let items = machine.apps.compactMap { server -> AppList.Item? in
            guard server.state == "on", let url = server.url.flatMap(URL.init), url.scheme?.hasPrefix("http") == true else { return nil }
            return .init(id: server.id, name: server.project, detail: server.label) { NSWorkspace.shared.open(url) }
        }
        return items.isEmpty ? nil : AppList(items: items, selected: nil)
    }
}
