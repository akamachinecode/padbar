import AppKit
import CoreAudio
import PadCore
import SwiftUI

/// What the `padbar` command does.
@MainActor
public enum Padbar {
    private static let usage = """
        Padbar: hold a key and the trackpad turns into controls.

          padbar                         start (opening the app does the same)
          padbar check                   check the config, the trackpad, the displays and the permission
          padbar run <control> [value]   try a control: 0-100 for a slider, back or forward for steps
          padbar touches                 show what the trackpad reports for 10 seconds
          padbar login <on|off>          open Padbar at login, or stop doing it
          padbar render <png> [page]     draw the panel of a page into a file
          padbar editor <png>            draw the editor into a file
          padbar version
        """

    /// An update starts the new one while the old one is still closing, so that one gets a moment to go.
    private static func isAnotherRunning() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        let limit = Date(timeIntervalSinceNow: 3)
        repeat {
            // The list still names, for a while, the ones that are gone.
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).map(\.processIdentifier)
            if !others.contains(where: { $0 > 0 && $0 != getpid() && kill($0, 0) == 0 }) { return false }
            usleep(100_000)
        } while Date() < limit
        return true
    }

    public static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let file: ConfigFile
        do { file = try ConfigFile() } catch { fail("\(error)") }

        switch arguments.first {
        case nil:
            logToFile()
            // Two of them would do everything twice.
            if isAnotherRunning() {
                log("Padbar is already running")
                exit(0)
            }
            let agent = Agent(file: file)
            app.delegate = agent
            // The application does not keep its delegate.
            withExtendedLifetime(agent) { app.run() }
        case "check": check(file)
        case "version": print("padbar \(version)")
        case "login" where ["on", "off"].contains(arguments.dropFirst().first): LoginItem.isOn = arguments[1] == "on"
        case "run" where arguments.count >= 2: run(arguments[1], value: arguments.dropFirst(2).first, file.config)
        case "touches": printTouches()
        case "editor" where arguments.count >= 2: photographEditor(to: arguments[1], file)
        case "render" where arguments.count >= 2: render(to: arguments[1], page: arguments.dropFirst(2).first, file.config)
        default: print(usage)
        }
    }

    /// Opened as an app, what it writes goes nowhere.
    private static func logToFile() {
        guard isatty(STDERR_FILENO) == 0 else { return }
        let path = NSHomeDirectory() + "/Library/Logs/padbar.log"
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        freopen(path, size > 1_000_000 ? "w" : "a", stderr)
    }

    static let site = URL(string: "https://akamachinecode.github.io/padbar/")!

    /// Tests and builds without a bundle have none.
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development" }

    private static func fail(_ message: String) -> Never {
        log(message)
        exit(1)
    }

    private static func check(_ file: ConfigFile) {
        print("config:     \(file.problem ?? "fine") (\(file.url.path))")
        for page in file.config.pages {
            print("            \(page.name): \(page.grid.items.map(\.id).joined(separator: ", "))")
        }
        let trackpad = Trackpad()
        trackpad.start()
        let devices = trackpad.devices.map {
            "\($0.isBuiltIn ? "built-in" : "external") \(Int($0.size.width))×\(Int($0.size.height)) mm, vibration \($0.haptics ? "yes" : "no")"
        }
        print("trackpad:   \(trackpad.isAvailable ? devices.joined(separator: "; ") : "MultitouchSupport not found")")
        func percent(_ value: Double?) -> String { value.map { "\(Int(($0 * 100).rounded())) %" } ?? "not available" }
        print("volume:     \(percent(AudioDevice.output?.volume))")
        print("microphone: \(percent(AudioDevice.input?.volume))")
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            let found = Brightness.read(id)
            let sound = AudioDevice.all(kAudioDevicePropertyScopeOutput).compactMap(\.uid)
            let volume = Monitor.of(id).flatMap { monitor in sound.contains(where: monitor.sounds) ? monitor.read(Monitor.volume) : nil }
            print("brightness: \(percent(found?.value)) on \(screen.localizedName)\(found.map { ", \($0.way.title)" } ?? "")\(volume.map { "; its volume, \(percent($0))" } ?? "")")
        }
        print("warmth:     \(percent(Warmth.value))")
        print("music:      \(MusicVolume.player?.name ?? "neither Spotify nor Music is open")")
        for (title, scope) in [("outputs:   ", kAudioDevicePropertyScopeOutput), ("inputs:    ", kAudioDevicePropertyScopeInput)] {
            print("\(title) \(AudioDevice.all(scope).map(\.name).joined(separator: ", "))")
        }
        print("keyboard:   \(percent(KeyboardLight.value))")
        for page in file.config.pages where page.controls.values.contains(where: { [.choose(.tabs), .choose(.list)].contains($0.kind) }) {
            for bundle in page.apps { print("list:       \(page.name): \(list(bundle))") }
        }
        // Run from a terminal, this is the terminal's permission, not Padbar's.
        print("permission: \(Permission.isGranted ? "yes" : "no") (of whatever runs this command)")
        exit(file.problem == nil ? 0 : 1)
    }

    /// How much an app says, without its names.
    private static func list(_ bundle: String) -> String {
        guard let app = AppList.App(NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first) else { return "\(bundle) is closed" }
        AppList.wake(app)
        for _ in 0..<12 {
            let start = Date()
            if let list = AppList.read(app) {
                let pictures = list.items.count { $0.picture != nil }
                return "\(list.items.count) in \(Int(Date().timeIntervalSince(start) * 1000)) ms, in use \(list.selected.map { "#\($0 + 1)" } ?? "none"), unnamed \(list.items.count { $0.name.isEmpty })\(pictures > 0 ? ", with picture \(pictures)" : "") (\(bundle))"
            }
            usleep(300_000)
        }
        return "\(bundle) does not say"
    }

    private static func run(_ id: String, value: String?, _ config: Config) {
        guard let control = config.pages.lazy.compactMap({ config.control(id, in: $0) }).first else { fail("there is no control “\(id)”") }
        switch control.kind {
        case .button(let action): action.perform()
        case .steps(let back, let forward): (value == "back" ? back : forward).perform()
        case .slider(let target):
            guard let number = value.flatMap(Double.init) else { fail("the value is missing, from 0 to 100") }
            let slider = SliderModel(target: target)
            slider.refresh {}
            // Some are read with a command.
            RunLoop.main.run(until: .now + 0.4)
            _ = slider.move(by: number / 100 - (slider.value ?? 0))
            slider.commit()
        case .choose, .window, .draw: fail("“\(id)” can only be tried with the panel open")
        }
        // Let the events and commands go out.
        RunLoop.main.run(until: .now + 0.5)
    }

    private static func printTouches() {
        let trackpad = Trackpad()
        trackpad.isActive = true
        trackpad.onFrame = { frame in
            for touch in frame.touches {
                print(String(format: "finger %2d   x %.3f   y %.3f   %.1f mm", touch.id, touch.position.x, touch.position.y, touch.size))
            }
        }
        trackpad.start()
        print("touch the trackpad: x grows to the right, y downwards")
        RunLoop.main.run(until: .now + 10)
    }

    private static func photographEditor(to path: String, _ file: ConfigFile) {
        let editor = EditorWindow(file: file, controller: Controller(file: file, showsPanel: false, perform: { _ in }))
        let window = editor.makeWindow()
        editor.model.selection = file.config.general.grid.items.last?.id
        Snapshot.show(window)
        RunLoop.main.run(until: .now + 1)
        guard Snapshot.take(window, to: path) else { fail(noCamera) }
    }

    private static let noCamera = "could not take the picture: the terminal needs the screen recording permission"

    private static func render(to path: String, page name: String?, _ config: Config) {
        guard let page = config[page: name ?? Config.generalName] else { fail("there is no page called “\(name ?? "")”") }
        guard let layout = try? config.layout(of: page) else { fail("could not draw it") }
        let model = HUDModel.sample(config, layout)
        let content = Group { if config.view == .panel { PanelView(model: model) } else { MiniView(model: model) } }
        guard Snapshot.take(content.padding(48).background(Backdrop()), to: path) else {
            fail(noCamera)
        }
    }
}

/// Photographs a view in a window of its own. Glass only exists on the screen, so drawing it into a
/// file would leave it out.
@MainActor
enum Snapshot {
    static func take(_ view: some View, to path: String) -> Bool {
        let host = NSHostingView(rootView: view.fixedSize())
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        show(window)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: .now + 0.5)
        return take(window, to: path)
    }

    /// On the sharpest screen there is.
    static func show(_ window: NSWindow) {
        if let area = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor })?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
        }
        window.orderFrontRegardless()
    }

    static func take(_ window: NSWindow, to path: String) -> Bool {
        let camera = Process()
        camera.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        camera.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", path]
        guard (try? camera.run()) != nil else { return false }
        camera.waitUntilExit()
        return camera.terminationStatus == 0 && FileManager.default.fileExists(atPath: path)
    }
}

extension HUDModel {
    /// The panel as it looks in use: a finger on the last slider.
    static func sample(_ config: Config, _ layout: PadCore.Layout) -> HUDModel {
        let model = HUDModel(config: config, layout: layout, pad: .fallback)
        for cell in layout.cells { model.states[cell.id] = .sample(cell.control) }
        model.window = WindowPlace(desk: WindowPlacer.desk, screen: 0, frame: Slot(column: 0, width: 3).frame)
        var engine = Engine(layout: layout, pad: model.pad)
        if let cell = layout.cells.last(where: { if case .slider = $0.control.kind { true } else { false } }) {
            _ = engine.update([.init(id: 0, position: cell.frame.center)], at: 1)
        }
        model.fingers = engine.fingers
        return model
    }
}
