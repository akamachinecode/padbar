import AppKit
import PadCore
import SwiftUI

/// A text field that saves while it is typed.
struct DraftField: View {
    let title: String
    let text: String
    var lines = 1
    var isCode = false
    /// Without it, an empty field is only a pause while typing: the last text stays.
    var allowsEmpty = false
    let onChange: (String) -> Void
    @State private var draft = ""

    var body: some View {
        TextField(title, text: $draft, axis: lines > 1 ? .vertical : .horizontal)
            .lineLimit(1...max(lines, 1))
            .font(isCode ? .body.monospaced() : .body)
            .onChange(of: text, initial: true) { _, new in if draft != new { draft = new } }
            .onChange(of: draft) { _, new in if new != text, allowsEmpty || !new.isEmpty { onChange(new) } }
    }
}

/// Records a key combination by pressing it, even the ones macOS keeps for itself.
struct ShortcutRow: View {
    let combo: KeyCombo
    @ObservedObject var model: EditorModel
    let onChange: (KeyCombo) -> Void
    @State private var isListening = false

    var body: some View {
        LabeledContent(tr("Shortcut")) {
            Button(isListening ? tr("Press the shortcut…") : combo.symbols) {
                isListening.toggle()
                model.listenForShortcut?(isListening ? { isListening = false; onChange($0) } : nil)
            }
            .tint(isListening ? .accentColor : nil)
            .accessibilityLabel(tr("Shortcut \(combo.symbols). Press to record another"))
        }
        .onDisappear { if isListening { model.listenForShortcut?(nil) } }
    }
}

/// Picks an action: a ready-made one from the menu, or one of your own with its detail below.
struct ActionRows: View {
    let title: String
    let action: Action
    @ObservedObject var model: EditorModel
    /// The preset comes along when there is one, for its icon and its name.
    let onChange: (Action, ActionPreset?) -> Void
    @State private var shortcuts: [String] = []

    private var pages: [Page] { model.config.pages.filter { $0.name != model.pageName } }

    var body: some View {
        LabeledContent(title) {
            Menu(ActionPreset.matching(action)?.title ?? kind) {
                ForEach(ActionPreset.sections, id: \.title) { section in
                    Menu(section.title) {
                        ForEach(section.presets) { preset in
                            Button { onChange(preset.action, preset) } label: { Label(preset.title, systemImage: preset.icon) }
                        }
                    }
                }
                Divider()
                Button(tr("Keyboard shortcut")) { set(.keys(try! KeyCombo("cmd+k"))) }
                Button(tr("Open an app, file or website")) { set(.open("Notes")) }
                Button(tr("Type some text")) { set(.type(tr("Hello"))) }
                Button(tr("Run a command")) { set(.shell("open ~/Downloads")) }
                Button(tr("Shortcut from the Shortcuts app")) { loadShortcuts { set(.shortcut($0.first ?? "")) } }
                if !pages.isEmpty { Menu(tr("Go to another page")) { ForEach(pages) { page in Button(page.name) { set(.page(page.name)) } } } }
            }
            .fixedSize()
        }
        if ActionPreset.matching(action) == nil { detail }
    }

    private func set(_ action: Action) { onChange(action, nil) }

    private var kind: String {
        switch action {
        case .keys: tr("Keyboard shortcut")
        case .open: tr("Open")
        case .type: tr("Type some text")
        case .shell: tr("Command")
        case .shortcut: tr("Shortcuts app")
        case .page: tr("Go to another page")
        case .media, .toggle, .system: action.title
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch action {
        case .keys(let combo):
            ShortcutRow(combo: combo, model: model) { set(.keys($0)) }
        case .open(let target):
            DraftField(title: tr("App, file or website"), text: target) { set(.open($0)) }
            Button(tr("Choose…")) { chooseFile { set(.open($0)) } }
        case .type(let text):
            DraftField(title: tr("Text"), text: text, lines: 5) { set(.type($0)) }
        case .shell(let command):
            DraftField(title: tr("Command"), text: command, lines: 5, isCode: true) { set(.shell($0)) }
        case .shortcut(let name):
            Picker(tr("Shortcut"), selection: Binding(get: { name }, set: { set(.shortcut($0)) })) {
                ForEach(shortcuts.contains(name) ? shortcuts : [name] + shortcuts, id: \.self) { Text($0.isEmpty ? tr("None") : $0).tag($0) }
            }
            .onAppear { loadShortcuts { _ in } }
        case .page(let name):
            Picker(tr("Page"), selection: Binding(get: { name }, set: { set(.page($0)) })) {
                ForEach(pages) { Text($0.name).tag($0.name) }
            }
        case .media, .toggle, .system: EmptyView()
        }
    }

    private func loadShortcuts(then finish: @escaping ([String]) -> Void) {
        Shell.run("/usr/bin/shortcuts", ["list"]) { text in
            shortcuts = text.split(whereSeparator: \.isNewline).map(String.init)
            finish(shortcuts)
        }
    }

    private func chooseFile(_ finish: (String) -> Void) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Apps by name, so the config also works on another Mac.
        finish(url.pathExtension == "app" ? url.deletingPathExtension().lastPathComponent : (url.path as NSString).abbreviatingWithTildeInPath)
    }
}

/// Finds an SF Symbol among the ones this Mac has.
struct SymbolPicker: View {
    let current: String
    let onPick: (String) -> Void
    @State private var search = ""

    private static let favourites = """
        playpause.fill play.fill forward.fill backward.fill speaker.wave.2.fill speaker.slash.fill mic.fill music.note \
        sun.max.fill moon.fill light.max display camera.viewfinder doc.on.clipboard record.circle video.fill photo \
        plus xmark checkmark chevron.left chevron.right arrow.clockwise arrow.uturn.backward arrow.uturn.forward \
        magnifyingglass lock.fill house.fill star.fill heart.fill bookmark.fill folder.fill doc.text trash.fill \
        square.and.arrow.up square.and.arrow.down paperplane.fill envelope.fill message.fill phone.fill calendar \
        clock.fill bell.fill gearshape.fill terminal.fill globe link wifi bolt.fill flame.fill sparkles wand.and.stars \
        scissors pencil paintbrush.fill eyedropper cursorarrow keyboard command textformat.123 rectangle.split.2x1 \
        rectangle.on.rectangle macwindow square.stack.3d.up.fill arrow.triangle.branch hammer.fill ladybug.fill
        """.split(separator: " ").map(String.init)

    /// Every name, from the list macOS itself uses. Empty if it moves some day.
    private static let all: [String] = {
        let list = URL(fileURLWithPath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/symbol_order.plist")
        return (try? PropertyListDecoder().decode([String].self, from: Data(contentsOf: list))) ?? []
    }()

    private var results: [String] {
        let words = search.lowercased().split(separator: " ")
        guard !words.isEmpty else { return Self.favourites }
        let source = Self.all.isEmpty ? Self.favourites : Self.all
        return Array(source.lazy.filter { name in words.allSatisfy(name.contains) }.prefix(120))
    }

    var body: some View {
        VStack(spacing: 10) {
            TextField(tr("Search: music, arrow…"), text: $search).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 7), spacing: 6) {
                    ForEach([""] + results, id: \.self) { name in
                        Button { onPick(name) } label: {
                            Group {
                                if name.isEmpty { Symbol("nosign", 13) } else { Symbol(name, 15) }
                            }
                            .frame(width: 34, height: 30)
                            .background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(name == current ? 0.22 : 0.06)))
                        }
                        .buttonStyle(.plain)
                        .help(name)
                        .accessibilityLabel(name.isEmpty ? tr("No icon") : name)
                    }
                }
            }
            if results.isEmpty { Text(tr("Nothing with that name")).foregroundStyle(.secondary) }
        }
        .padding(12)
        .frame(width: 304, height: 300)
    }
}

/// A place to draw a new shape with the pointer.
struct ShapeCanvas: View {
    let others: [PadCore.Shape]
    let onDone: (PadCore.Shape?) -> Void
    @State private var name = ""
    @State private var stroke: [Point] = []
    @State private var samples: [[Point]] = []
    @State private var warning: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Draw your shape")).font(.headline)
            Text(tr("In a single stroke. Repeat it two or three times so that it is recognised better."))
                .font(.callout).foregroundStyle(.secondary)
            canvas
            HStack(spacing: 8) {
                ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                    Stroke(points: sample).stroke(.primary, lineWidth: 1.5).frame(width: 20, height: 20)
                }
                Text(warning ?? (samples.isEmpty ? tr("No strokes yet") : tr("\(samples.count) of 5")))
                    .font(.system(size: 11)).foregroundStyle(warning == nil ? Color.secondary : .orange)
            }
            .frame(height: 22)
            TextField(tr("Name"), text: $name).textFieldStyle(.roundedBorder)
            HStack {
                Button(tr("Start again")) { samples = []; warning = nil }.disabled(samples.isEmpty)
                Spacer()
                Button(tr("Cancel"), role: .cancel) { onDone(nil) }.keyboardShortcut(.cancelAction)
                Button(tr("Add")) {
                    let title = name.trimmingCharacters(in: .whitespaces)
                    onDone(Shape(.own(name: title.isEmpty ? tr("My shape") : title, samples: samples), action: .system(.missionControl)))
                }
                .keyboardShortcut(.defaultAction)
                .disabled(samples.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private var canvas: some View {
        RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.06))
            .overlay {
                Path { $0.addLines(stroke.map { CGPoint(x: $0.x, y: $0.y) }) }
                    .stroke(.tint, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 200)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { stroke.append(Point($0.location.x, $0.location.y)) }
                    .onEnded { _ in finish() }
            )
            .accessibilityLabel(tr("Canvas to draw the shape"))
    }

    private func finish() {
        defer { stroke = [] }
        guard samples.count < 5, let sample = ShapeMatcher.sample(from: stroke) else { return }
        if let index = ShapeMatcher(others).match(stroke) {
            warning = tr("It looks too much like “\(others[index].title)”")
            return
        }
        warning = nil
        samples.append(sample)
    }
}
