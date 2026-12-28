/// One face of the pad: the general one, the one of an app, or one opened from a button.
public struct Page: Equatable, Sendable, Identifiable {
    public var name: String
    /// Bundle identifiers of the apps that bring it up.
    public var apps: [String]
    public var grid: Grid
    /// The controls of its own. Any other name in the grid is the general page's control.
    public var controls: [String: Control]

    public var id: String { name }
    /// As it is called on screen.
    public var title: String { name == Config.generalName ? Config.generalTitle : name }

    public init(name: String, apps: [String] = [], grid: Grid, controls: [String: Control] = [:]) {
        self.name = name; self.apps = apps; self.grid = grid; self.controls = controls
    }
}

public struct Config: Equatable, Sendable {
    /// What shows on screen while the pad is open.
    public enum View: String, CaseIterable, Sendable { case panel, mini }

    /// What the general page is called inside the file, in any language.
    public static let generalName = "All apps"
    public static var generalTitle: String { tr("All apps") }
    public static let holdDelayLimits = 0.0...2.0
    public static let widthLimits = 320.0...1200.0

    public var hold: HoldKeys
    public var holdDelay = 0.15
    /// Tapping the key twice keeps the pad open.
    public var latch = true
    /// Strength of the vibration, 0 to 1.
    public var haptics = 0.6
    public var view = View.panel
    /// Width of the panel on screen, in points.
    public var width = 560.0
    /// The first one is the general page; it is always there.
    public private(set) var pages: [Page]

    public init(hold: HoldKeys, general: Page) {
        self.hold = hold
        pages = [general]
    }

    public subscript(page name: String) -> Page? {
        get { pages.first { $0.name == name } }
        set {
            guard let index = pages.firstIndex(where: { $0.name == name }) else {
                if let newValue { pages.append(newValue) }
                return
            }
            if let newValue { pages[index] = newValue } else if index > 0 { pages.remove(at: index) }
        }
    }

    public var general: Page { pages[0] }

    public func page(forApp bundle: String?) -> Page {
        guard let bundle else { return general }
        return pages.dropFirst().first { $0.apps.contains(bundle) } ?? general
    }

    /// The control a page uses under a name: its own, or the general one.
    public func control(_ id: String, in page: Page) -> Control? { page.controls[id] ?? general.controls[id] }

    public func layout(of page: Page) throws -> Layout {
        try Layout(grid: page.grid, controls: general.controls.merging(page.controls) { $1 })
    }

    /// Checks what the types cannot: every name in a grid exists, and pages do not clash.
    public func validate() throws {
        var names: Set<String> = [], apps: [String: String] = [:]
        for page in pages {
            guard !page.name.isEmpty, names.insert(page.name).inserted else {
                throw ConfigError(tr("pages: two pages are called “\(page.name)”"))
            }
            for app in page.apps {
                if let other = apps.updateValue(page.name, forKey: app) {
                    throw ConfigError(tr("pages: “\(app)” is in both “\(other)” and “\(page.name)”"))
                }
            }
            do { _ = try layout(of: page) } catch let error as ConfigError {
                throw ConfigError(page.name == Self.generalName ? error.description : "\(page.name): \(error)")
            }
        }
        for page in pages {
            for (id, control) in page.controls {
                for action in control.actions {
                    if case .page(let target) = action, !names.contains(target) {
                        throw ConfigError(tr("\(id): there is no page called “\(target)”"))
                    }
                }
            }
        }
    }
}

extension Control {
    /// Every action it can run.
    public var actions: [Action] {
        switch kind {
        case .button(let action): [action]
        case .steps(let back, let forward): [back, forward]
        case .draw(let shapes): shapes.map(\.action)
        case .slider, .choose, .window: []
        }
    }
}

extension Config {
    /// Everything but the pages.
    public mutating func copySettings(from other: Config) {
        hold = other.hold; holdDelay = other.holdDelay; latch = other.latch; haptics = other.haptics
        view = other.view; width = other.width
    }
}
