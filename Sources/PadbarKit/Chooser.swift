import AppKit
import CoreAudio
import PadCore

/// Things to choose from by sliding: the open apps, the sound devices or what the app in front has open.
struct Chooser: Equatable {
    struct Item: Equatable, Identifiable {
        enum Picture: Equatable {
            case app(NSImage), symbol(String)
            /// Nil while the tab has not been on screen.
            case page(NSImage?)
        }
        let id: Int
        let name: String
        /// Lists only: what helps to tell it apart.
        var detail = ""
        let picture: Picture
    }

    let choice: Choice
    private(set) var items: [Item]
    /// -1 until something is chosen, when none is in use.
    private(set) var index: Int
    /// The one in use when it opened.
    let start: Int

    var isMoved: Bool { index != start }
    var chosen: Item? { items.indices.contains(index) ? items[index] : nil }

    init(_ choice: Choice, items: [Item], index: Int? = 0) {
        self.choice = choice; self.items = items; self.index = index ?? -1; start = self.index
    }

    @MainActor
    static func open(_ choice: Choice) -> Chooser {
        switch choice {
        case .apps: return Chooser(.apps, items: apps())
        case .output, .input:
            let now = choice == .output ? AudioDevice.output : AudioDevice.input
            let devices = AudioDevice.all(choice == .output ? kAudioDevicePropertyScopeOutput : kAudioDevicePropertyScopeInput)
            let items = devices.map { Item(id: Int($0.id), name: $0.name, picture: .symbol($0.icon)) }
            return Chooser(choice, items: items, index: devices.firstIndex { $0.id == now?.id } ?? 0)
        // `AppLists` reads them, and takes its time.
        case .tabs, .list: return Chooser(choice, items: [])
        }
    }

    /// The last used first, as ⌘ Tab shows them. Windows come from front to back, and knowing who
    /// owns them needs no permission.
    @MainActor
    private static func apps() -> [Item] {
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != getpid()
        }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        var order: [pid_t] = [NSWorkspace.shared.frontmostApplication?.processIdentifier].compactMap { $0 }
        for window in windows where window[kCGWindowLayer] as? Int == 0 {
            if let owner = window[kCGWindowOwnerPID] as? pid_t, !order.contains(owner) { order.append(owner) }
        }
        let place = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let sorted = running.enumerated().sorted {
            (place[$0.element.processIdentifier] ?? .max, $0.offset) < (place[$1.element.processIdentifier] ?? .max, $1.offset)
        }
        return sorted.map { _, app in
            Item(id: Int(app.processIdentifier), name: app.localizedName ?? "?", picture: .app(app.icon ?? NSImage()))
        }
    }

    /// The same things read again, without losing the one that is being chosen.
    func updated(to new: Chooser) -> Chooser {
        guard isMoved else { return new }
        var chooser = self
        if items.map(\.id) == new.items.map(\.id) { chooser.items = new.items }
        return chooser
    }

    /// Returns false at the ends, where there is nothing more to choose.
    mutating func move(by step: Int) -> Bool {
        let next = min(max(index + step, 0), max(items.count - 1, 0))
        guard next != index else { return false }
        index = next
        return true
    }

    /// Changes to the chosen one, if it is another.
    @MainActor
    func activate() {
        guard isMoved, let chosen else { return }
        switch choice {
        case .tabs, .list: break
        case .output: AudioDevice(id: AudioObjectID(chosen.id), scope: kAudioDevicePropertyScopeOutput).select()
        case .input: AudioDevice(id: AudioObjectID(chosen.id), scope: kAudioDevicePropertyScopeInput).select()
        case .apps:
            // Opening an app that already runs brings it to the front, hidden or not. The direct
            // way is refused to apps that are not in front themselves.
            guard let app = NSRunningApplication(processIdentifier: pid_t(chosen.id)) else { return }
            guard let url = app.bundleURL else { app.activate(); return }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if let error { log("open \(chosen.name): \(error.localizedDescription)") }
            }
        }
    }
}
