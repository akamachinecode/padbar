import AppKit
import PadCore
import SwiftUI

/// The editor's window. While it is open Padbar is a normal app, with its icon and its menus.
@MainActor
final class EditorWindow: NSObject, NSWindowDelegate {
    let model: EditorModel
    private weak var controller: Controller?
    private var window: NSWindow?
    private var keys: Any?
    private var permissionCheck: Timer?

    init(file: ConfigFile, controller: Controller) {
        model = EditorModel(file: file)
        self.controller = controller
        super.init()
        model.isKeyWindow = { [weak self] in self?.window?.isKeyWindow == true && NSApp.isActive }
        model.feel = { [weak controller] strength in
            controller?.trackpad.tap(controller?.trackpad.mainDevice, .tick, strength: strength)
        }
        model.listenForShortcut = { [weak self] finish in self?.listen(finish) }
        controller.stage = model
    }

    func show() {
        model.reload()
        model.refreshPermission()
        if let size = controller?.trackpad.mainSize { model.pad = size }
        NSApp.setActivationPolicy(.regular)
        if window == nil {
            window = makeWindow()
            window?.setFrameAutosaveName("editor")
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        watch()
    }

    func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: .zero,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false
        )
        window.title = "Padbar"
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        let content = NSHostingController(rootView: EditorView(model: model))
        // What is inside only sets the smallest size of the window, its title and its toolbar.
        content.sizingOptions = .minSize
        content.sceneBridgingOptions = [.title, .toolbars]
        window.contentViewController = content
        window.setContentSize(NSSize(width: 1120, height: 740))
        window.delegate = self
        window.center()
        return window
    }

    private func watch() {
        // Keys that act on the pad, unless a text field is taking them.
        keys = keys ?? NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === window, !(window?.firstResponder is NSText) else { return event }
            return MainActor.assumeIsolated { self.handle(event) } ? nil : event
        }
        // There is no notification for this permission.
        permissionCheck = permissionCheck ?? .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.refreshPermission() }
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags.isEmpty || flags == .shift, !model.showsSettings else { return false }
        let resizing = flags == .shift
        switch event.keyCode {
        case 51, 117: model.removeSelected()
        case 53: model.selection = nil
        case 48: model.selectNext(resizing ? -1 : 1)
        case 123: model.nudge(-1, 0, resizing: resizing)
        case 124: model.nudge(1, 0, resizing: resizing)
        case 125: model.nudge(0, 1, resizing: resizing)
        case 126: model.nudge(0, -1, resizing: resizing)
        default: return false
        }
        return true
    }

    private var recorder: Any?

    /// Through the event tap when there is permission, so that macOS does not run ⇧⌘4 or ⌘Space
    /// while they are being recorded; otherwise, whatever reaches the window.
    private func listen(_ finish: ((KeyCombo) -> Void)?) {
        if let recorder { NSEvent.removeMonitor(recorder) }
        recorder = nil
        controller?.onShortcut = nil
        guard let finish else { return }
        if controller?.isRunning == true {
            controller?.onShortcut = finish
        } else {
            recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let combo = KeyCombo(keyCode: event.keyCode, flags: KeyFlags(rawValue: UInt64(event.modifierFlags.rawValue))) else { return event }
                MainActor.assumeIsolated { self?.listen(nil) }
                finish(combo)
                return nil
            }
        }
    }

    // MARK: - Window

    func windowDidBecomeKey(_ notification: Notification) { model.reload() }

    func windowDidResignKey(_ notification: Notification) { listen(nil) }

    func windowWillClose(_ notification: Notification) {
        listen(nil)
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
        permissionCheck?.invalidate()
        permissionCheck = nil
        NSApp.setActivationPolicy(.accessory)
    }
}
