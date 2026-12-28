import AppKit
import PadCore

/// Padbar as it runs all day: an icon in the menu bar, the pad, and the editor when it is asked for.
@MainActor
final class Agent: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let file: ConfigFile
    private let controller: Controller
    private let editor: EditorWindow
    private var item: NSStatusItem?

    init(file: ConfigFile) {
        self.file = file
        controller = Controller(file: file)
        editor = EditorWindow(file: file, controller: controller)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = mainMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.icon
        item.button?.setAccessibilityLabel("Padbar")
        item.menu = NSMenu()
        item.menu?.delegate = self
        self.item = item

        if !Permission.isGranted {
            log("the permission “\(Permission.name)” is missing; waiting for it")
            Permission.ask()
            editor.show()
        }
        startWhenAllowed()
    }

    /// There is no notification for this permission.
    private func startWhenAllowed() {
        if Permission.isGranted, controller.start() {
            log("running with \(file.url.path)")
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.startWhenAllowed() }
        }
        showState()
    }

    /// Opening the app while it runs, from Finder or Spotlight, opens the editor.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        editor.show()
        return false
    }

    // MARK: - Menu bar

    private func showState() {
        item?.button?.appearsDisabled = controller.isPaused || !controller.isRunning
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        file.reloadIfChanged()
        menu.removeAllItems()
        let state = if !controller.isRunning {
            tr("A permission is missing")
        } else if controller.isPaused {
            tr("Paused")
        } else if file.problem != nil {
            tr("The config has a mistake")
        } else {
            tr("Hold \(SettingsForm.title(file.config.hold)) and use the trackpad")
        }
        menu.addItem(withTitle: state, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        add(tr("Edit Controls…"), #selector(edit), to: menu)
        if controller.isRunning { add(controller.isPaused ? tr("Resume") : tr("Pause Padbar"), #selector(pause), to: menu) }
        add(tr("Padbar Help"), #selector(help), to: menu)
        menu.addItem(.separator())
        add(tr("Quit Padbar"), #selector(quit), to: menu)
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, _ key: String = "", to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func edit() { editor.show() }
    @objc private func pause() { controller.isPaused.toggle(); showState() }
    @objc private func help() { NSWorkspace.shared.open(Padbar.site.appendingPathComponent("docs/")) }
    @objc private func quit() { NSApp.terminate(nil) }

    /// The bar and the pad of the icon, which make a P. The edges fall on whole points to be sharp on
    /// a display that is not Retina.
    static let icon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
            NSColor.black.set()
            NSBezierPath(roundedRect: NSRect(x: 1, y: 1, width: 4, height: 14), xRadius: 2, yRadius: 2).fill()
            let pad = NSBezierPath(roundedRect: NSRect(x: 7.75, y: 6.75, width: 9.5, height: 7.5), xRadius: 2.5, yRadius: 2.5)
            pad.lineWidth = 1.5
            pad.stroke()
            NSBezierPath(ovalIn: NSRect(x: 11, y: 9, width: 3, height: 3)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    // MARK: - The editor's menus

    private func mainMenu() -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ fill: (NSMenu) -> Void) {
            let menu = NSMenu(title: title)
            fill(menu)
            main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
        }
        submenu("Padbar") { menu in
            menu.addItem(withTitle: tr("Hide Padbar"), action: #selector(NSApplication.hide), keyEquivalent: "h")
            menu.addItem(.separator())
            // ⌘Q puts the editor away; the pad goes on working.
            menu.addItem(withTitle: tr("Close the Editor"), action: #selector(NSWindow.performClose), keyEquivalent: "q")
            add(tr("Quit Padbar"), #selector(quit), to: menu)
        }
        submenu(tr("Edit")) { menu in
            add(tr("Undo"), #selector(undo), "z", to: menu)
            add(tr("Redo"), #selector(redo), "Z", to: menu)
            menu.addItem(.separator())
            menu.addItem(withTitle: tr("Cut"), action: #selector(NSText.cut), keyEquivalent: "x")
            menu.addItem(withTitle: tr("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
            menu.addItem(withTitle: tr("Paste"), action: #selector(NSText.paste), keyEquivalent: "v")
            menu.addItem(withTitle: tr("Select All"), action: #selector(NSText.selectAll), keyEquivalent: "a")
        }
        submenu(tr("Window")) { menu in
            menu.addItem(withTitle: tr("Minimize"), action: #selector(NSWindow.performMiniaturize), keyEquivalent: "m")
            menu.addItem(withTitle: tr("Close"), action: #selector(NSWindow.performClose), keyEquivalent: "w")
        }
        return main
    }

    @objc private func undo() { editor.model.undo() }
    @objc private func redo() { editor.model.redo() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo): editor.model.canUndo
        case #selector(redo): editor.model.canRedo
        default: true
        }
    }
}
