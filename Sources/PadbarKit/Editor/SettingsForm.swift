import AppKit
import PadCore
import SwiftUI

/// How the pad opens, feels and looks.
struct SettingsForm: View {
    @ObservedObject var model: EditorModel
    @State private var opensAtLogin = LoginItem.isOn

    private static let keys: [(String, String)] = [
        ("rightCmd", tr("Right ⌘")), ("leftCmd", tr("Left ⌘")), ("rightOption", tr("Right ⌥")), ("leftOption", tr("Left ⌥")),
        ("rightCtrl", tr("Right ⌃")), ("leftCtrl", tr("Left ⌃")), ("rightShift", tr("Right ⇧")), ("fn", "fn"),
        ("ctrl+option", "⌃ ⌥"), ("option+cmd", "⌥ ⌘"),
    ]

    static func title(_ hold: HoldKeys) -> String { keys.first { $0.0 == hold.text }?.1 ?? hold.text }

    private var config: Config { model.config }

    var body: some View {
        Form {
            Section {
                Picker(tr("Key"), selection: bind(config.hold.text) { config, text in if let keys = try? HoldKeys(text) { config.hold = keys } }) {
                    ForEach(Self.keys, id: \.0) { Text($0.1).tag($0.0) }
                    if !Self.keys.contains(where: { $0.0 == config.hold.text }) { Text(config.hold.text).tag(config.hold.text) }
                }
                slide(tr("Delay"), "\(String(format: "%.2f", config.holdDelay)) s", config.holdDelay, 0.05...0.6, step: 0.05, "delay") { $0.holdDelay = $1 }
                Toggle(isOn: bind(config.latch) { $0.latch = $1 }) {
                    Text(tr("Double-tap to keep it open"))
                    Text(tr("Another tap or Escape closes it."))
                }
            } header: {
                Text(tr("Open"))
            } footer: {
                footnote(tr("The delay keeps the panel away when all you wanted was a shortcut."))
            }

            Section {
                key("arrow.left.arrow.right", tr("Choose the control"), "← →")
                key("arrow.up.arrow.down", tr("Change it"), tr("↑ ↓ or the wheel"))
                key("computermouse", tr("Point, click and drag"), tr("The mouse"))
                key("return", tr("Accept"), tr("↩ or release the key"))
                key("escape", tr("Leave it as it was"), "Escape")
            } header: {
                Text(tr("With keyboard and mouse"))
            } footer: {
                footnote(tr("While holding the key, for when the laptop is closed. The wheel and ↑ ↓ move the last control you used straight away."))
            }

            Section(tr("On screen")) {
                Picker(tr("Show"), selection: bind(config.view) { $0.view = $1 }) {
                    Text(tr("The whole panel")).tag(Config.View.panel)
                    Text(tr("Only what you touch")).tag(Config.View.mini)
                }
                if config.view == .panel {
                    slide(tr("Size"), tr("\(Int(config.width)) points"), config.width, 360...900, step: 20, "width") { $0.width = $1 }
                }
            }

            Section("Trackpad") {
                slide(tr("Vibration"), config.haptics == 0 ? tr("Off") : "\(Int((config.haptics * 100).rounded())) %", config.haptics, 0...1, step: 0.1, "haptics") { $0.haptics = $1 }
                    .onChange(of: config.haptics) { _, new in model.feel(new) }
            }

            Section {
                Toggle(tr("Open at login"), isOn: Binding(get: { opensAtLogin }, set: { LoginItem.isOn = $0; opensAtLogin = LoginItem.isOn }))
                LabeledContent(tr("Config file")) {
                    Button(tr("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([model.file.url.resolvingSymlinksInPath()]) }
                }
                LabeledContent(tr("Version"), value: Padbar.version)
                LabeledContent(tr("Guides and new versions")) { Link("Padbar", destination: Padbar.site) }
            }
        }
        .formStyle(.grouped)
    }

    private func key(_ icon: String, _ title: String, _ keys: String) -> some View {
        LabeledContent { Text(keys) } label: { Label(title, systemImage: icon) }
    }

    private func bind<T: Equatable>(_ value: T, _ key: String? = nil, _ set: @escaping (inout Config, T) -> Void) -> Binding<T> {
        Binding(get: { value }, set: { new in model.change(merging: key) { set(&$0, new) } })
    }

    private func slide(
        _ title: String, _ text: String, _ value: Double, _ range: ClosedRange<Double>, step: Double, _ key: String,
        _ set: @escaping (inout Config, Double) -> Void
    ) -> some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                // Rounded here: a stepped slider draws a mark per step.
                Slider(value: bind(value, key) { set(&$0, ($1 / step).rounded() * step) }, in: range)
                    .frame(width: 180).accessibilityLabel(title)
                Text(text).monospacedDigit().foregroundStyle(.secondary).frame(width: 84, alignment: .trailing)
            }
        }
    }
}

/// The smaller print under a section.
func footnote(_ text: String) -> some View {
    Text(text).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
}

/// The page itself, when no control is selected: its name, its apps and its grid.
struct PageForm: View {
    @ObservedObject var model: EditorModel
    @State private var name = ""

    private var grid: PadCore.Grid { model.page.grid }

    var body: some View {
        Form {
            if model.isGeneral {
                Section { footnote(tr("It shows in any app without a page of its own, and the other pages inherit its controls.")) }
            } else {
                Section(tr("Page")) {
                    TextField(tr("Name"), text: $name)
                        .onSubmit { model.renamePage(to: name); name = model.page.name }
                        .onChange(of: model.pageName, initial: true) { _, new in name = new }
                }
                Section {
                    ForEach(model.page.apps, id: \.self) { bundle in
                        LabeledContent {
                            Button(tr("Remove \(AppIcon.name(bundle))"), systemImage: "minus.circle") { model.setApps(model.page.apps.filter { $0 != bundle }) }
                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                        } label: {
                            Label { Text(AppIcon.name(bundle)) } icon: { AppIcon(bundle: bundle, size: 18) }
                        }
                    }
                    Menu(tr("Add an app")) {
                        AppMenu(taken: Set(model.config.pages.flatMap(\.apps))) { bundle, _ in model.setApps(model.page.apps + [bundle]) }
                    }
                } header: {
                    Text(tr("Shows with these apps"))
                } footer: {
                    if model.page.apps.isEmpty { footnote(tr("Without apps, it opens from a button on another page.")) }
                }
            }
            Section {
                Stepper(value: size(grid.columns, grid.canRemoveColumn, grid.canAddColumn, { $0.addColumn() }, { $0.removeColumn() })) {
                    LabeledContent(tr("Columns"), value: "\(grid.columns)")
                }
                Stepper(value: size(grid.rows, grid.canRemoveRow, grid.canAddRow, { $0.addRow() }, { $0.removeRow() })) {
                    LabeledContent(tr("Rows"), value: "\(grid.rows)")
                }
            } header: {
                Text(tr("Grid"))
            } footer: {
                footnote(tr("To remove a row or a column, empty the last one."))
            }
            if !model.isGeneral {
                Section { Button(tr("Remove the page"), role: .destructive) { model.removePage() } }
            }
        }
        .formStyle(.grouped)
    }

    private func size(
        _ now: Int, _ canLess: Bool, _ canMore: Bool, _ more: @escaping (inout PadCore.Grid) -> Void, _ less: @escaping (inout PadCore.Grid) -> Void
    ) -> Binding<Int> {
        Binding(get: { now }, set: { new in
            guard new > now ? canMore : canLess else { return NSSound.beep() }
            var grid = model.page.grid
            if new > now { more(&grid) } else { less(&grid) }
            model.setGrid(grid)
        })
    }
}

struct AppIcon: View {
    let bundle: String
    let size: Double

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: size, height: size)
        } else {
            Symbol("app.dashed", size * 0.8).frame(width: size, height: size)
        }
    }

    static func name(_ bundle: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return bundle }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

/// The open apps, and any other from disk.
struct AppMenu: View {
    let taken: Set<String>
    let onPick: (_ bundle: String, _ name: String) -> Void

    var body: some View {
        ForEach(apps, id: \.bundle) { app in Button(app.name) { onPick(app.bundle, app.name) } }
        Divider()
        Button(tr("Another app…")) {
            let panel = NSOpenPanel()
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.allowedContentTypes = [.application]
            guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url)?.bundleIdentifier, !taken.contains(bundle) else { return }
            onPick(bundle, url.deletingPathExtension().lastPathComponent)
        }
    }

    private var apps: [(bundle: String, name: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in app.bundleIdentifier.map { ($0, app.localizedName ?? $0) } }
            .filter { !taken.contains($0.0) && $0.0 != Bundle.main.bundleIdentifier }
            .sorted { $0.1.localizedCompare($1.1) == .orderedAscending }
    }
}
