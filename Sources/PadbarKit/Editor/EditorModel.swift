import AppKit
import PadCore

/// Everything the editor can do. Each change is saved at once and can be undone.
@MainActor
final class EditorModel: ObservableObject {
    let file: ConfigFile
    @Published private(set) var config: Config
    /// The settings of the app instead of a page.
    @Published var showsSettings = false
    @Published var pageName: String { didSet { if pageName != oldValue { selection = nil } } }
    /// The control being edited. With none, the page itself.
    @Published var selection: String?
    @Published private(set) var fingers: [Point] = []
    @Published private(set) var problem: String?
    @Published private(set) var hasPermission = true
    @Published var pad = PadSize.fallback

    /// Set by the window.
    var isKeyWindow: () -> Bool = { false }
    var run: (Action) -> Void = { $0.perform() }
    var feel: (Double) -> Void = { _ in }
    /// Waits for the next combination pressed, or stops waiting with nil.
    var listenForShortcut: ((((KeyCombo) -> Void)?) -> Void)?

    private var undoStack: [Config] = []
    private var redoStack: [Config] = []
    private var lastEdit: (key: String, time: Date)?

    init(file: ConfigFile) {
        self.file = file
        config = file.config
        problem = file.problem
        pageName = file.config.general.name
    }

    var page: Page { config[page: pageName] ?? config.general }
    var isGeneral: Bool { page.name == Config.generalName }
    var layout: PadCore.Layout? { try? config.layout(of: page) }
    var selected: Control? { selection.flatMap { config.control($0, in: page) } }

    // MARK: - Changing and undoing

    /// `merging`: edits with the same key close in time, such as the letters of a name, undo together.
    /// Returns false when the result would not be valid; nothing changes then.
    @discardableResult
    func change(merging key: String? = nil, _ edit: (inout Config) -> Void) -> Bool {
        guard problem == nil else { NSSound.beep(); return false }
        var new = config
        edit(&new)
        guard new != config else { return true }
        // What cannot be read back must not reach the file.
        guard (try? Config(json: Data(new.json.utf8))) != nil else { NSSound.beep(); return false }

        let isSameEdit = key != nil && lastEdit?.key == key && Date().timeIntervalSince(lastEdit!.time) < 1.5
        if !isSameEdit { undoStack.append(config) }
        lastEdit = key.map { ($0, Date()) }
        redoStack = []
        apply(new)
        return true
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func undo() {
        guard let last = undoStack.popLast() else { return NSSound.beep() }
        redoStack.append(config)
        lastEdit = nil
        apply(last)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return NSSound.beep() }
        undoStack.append(config)
        lastEdit = nil
        apply(next)
    }

    private func apply(_ new: Config) {
        config = new
        if config[page: pageName] == nil { pageName = Config.generalName }
        if let selection, page.grid[selection] == nil { self.selection = nil }
        do { try file.save(new) } catch { problem = tr("Could not save: \(error.localizedDescription)") }
    }

    /// Picks up what was changed by hand while the window was in the background.
    func reload() {
        // Not its result: opening the pad may have read it already.
        file.reloadIfChanged()
        problem = file.problem
        if problem == nil, config != file.config {
            undoStack.append(config)
            redoStack = []
            config = file.config
            if config[page: pageName] == nil { pageName = Config.generalName }
            if let selection, page.grid[selection] == nil { self.selection = nil }
        }
    }

    /// Gives up on a file with mistakes and goes back to the last good one.
    func discardFile() {
        problem = nil
        apply(config)
    }

    func refreshPermission() {
        // Setting it to the same value would redraw the whole editor.
        if hasPermission != Permission.isGranted { hasPermission.toggle() }
    }

    // MARK: - Controls

    private func editPage(merging key: String? = nil, _ edit: (inout Page) -> Void) {
        let name = page.name
        change(merging: key) { config in
            guard var page = config[page: name] else { return }
            edit(&page)
            config[page: name] = page
        }
    }

    /// A name that is free on every page, made from the label.
    private func newID(_ label: String) -> String {
        let letters = label.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        let base = String(letters).split(separator: "-").joined(separator: "-")
        let taken = Set(config.pages.flatMap { Array($0.controls.keys) + $0.grid.items.map(\.id) })
        let start = base.isEmpty ? "control" : base
        return taken.contains(start) ? (2...).lazy.map { "\(start)-\($0)" }.first { !taken.contains($0) }! : start
    }

    /// Puts a new control on an empty cell, or with none, on the first one there is or on a new row.
    /// It takes as much of its size as fits.
    @discardableResult
    func add(_ item: GalleryItem, at cell: (column: Int, row: Int)? = nil) -> Bool {
        let id = newID(item.control.label)
        editPage { page in
            var place = cell ?? page.grid.emptyCells.first.map { ($0.column, $0.row) }
            if place == nil, page.grid.canAddRow {
                page.grid.addRow()
                place = (0, page.grid.rows - 1)
            }
            guard let place else { return }
            if page.grid.insert(id, column: place.column, row: place.row, width: item.size.width, height: item.size.height) {
                page.controls[id] = item.control
            }
        }
        guard page.grid[id] != nil else { NSSound.beep(); return false }
        selection = id
        return true
    }

    func removeSelected() {
        guard let id = selection else { return }
        let isShared = isGeneral && config.pages.dropFirst().contains { $0.grid[id] != nil && $0.controls[id] == nil }
        editPage { page in
            page.grid.remove(id)
            if !isShared { page.controls[id] = nil }
        }
        selection = nil
    }

    /// Changes a control. On the page of an app, a control inherited from the general page becomes
    /// its own first, so the general one stays as it is.
    func update(_ id: String, merging key: String? = nil, _ edit: (inout Control) -> Void) {
        guard var control = config.control(id, in: page) else { return }
        edit(&control)
        editPage(merging: key.map { "\(id).\($0)" }) { $0.controls[id] = control }
    }

    func isInherited(_ id: String) -> Bool { !isGeneral && page.controls[id] == nil }
    func hasOwnVersion(_ id: String) -> Bool { !isGeneral && page.controls[id] != nil && config.general.controls[id] != nil }
    func backToGeneral(_ id: String) { editPage { $0.controls[id] = nil } }

    func setGrid(_ grid: Grid) { editPage { $0.grid = grid } }

    /// Moves the selected control a cell with the keyboard, or makes it bigger or smaller.
    func nudge(_ dx: Int, _ dy: Int, resizing: Bool) {
        guard let id = selection, var area = page.grid[id] else { return selectNext(dx + dy) }
        var grid = page.grid
        if resizing {
            area.width += dx; area.height += dy
            guard area.width > 0, area.height > 0, grid.resize(id, to: area) else { return NSSound.beep() }
        } else {
            // From its far side when it moves that way, so it changes places with the neighbour.
            let grab = (dx > 0 ? area.width - 1 : 0, dy > 0 ? area.height - 1 : 0)
            let target = (area.column + grab.0 + dx, area.row + grab.1 + dy)
            guard grid.move(id, grabbedAt: grab, to: target) else { return NSSound.beep() }
        }
        setGrid(grid)
    }

    func selectNext(_ step: Int) {
        let ids = page.grid.items.sorted { ($0.area.row, $0.area.column) < ($1.area.row, $1.area.column) }.map(\.id)
        guard !ids.isEmpty else { return }
        let now = selection.flatMap(ids.firstIndex(of:))
        selection = ids[now.map { ($0 + step + ids.count) % ids.count } ?? (step > 0 ? 0 : ids.count - 1)]
    }

    // MARK: - Pages

    /// The page of an app: a template if there is one, or a copy of the general grid to start from.
    func addPage(app bundle: String, name: String) {
        if let existing = config.pages.first(where: { $0.apps.contains(bundle) }) { return pageName = existing.name }
        addPage(named: name, apps: [bundle])
    }

    func addPage(named wanted: String, apps: [String] = []) {
        let names = Set(config.pages.map(\.name))
        let name = names.contains(wanted) ? (2...).lazy.map { "\(wanted) \($0)" }.first { !names.contains($0) }! : wanted
        let page = Page(name: name, apps: apps, grid: config.general.grid)
        if change({ $0[page: name] = page }) { pageName = name }
    }

    /// What led to it goes too, on every page: it would lead nowhere.
    func removePage() {
        guard !isGeneral else { return }
        let gone = Action.page(page.name), name = page.name
        change { config in
            config[page: name] = nil
            for var page in config.pages {
                page.controls = page.controls.compactMapValues { control in
                    guard control.actions.contains(gone) else { return control }
                    guard case .draw(let shapes) = control.kind else { return nil }
                    var control = control
                    control.kind = .draw(shapes.filter { $0.action != gone })
                    return control
                }
                config[page: page.name] = page
            }
            for var page in config.pages {
                for item in page.grid.items where config.control(item.id, in: page) == nil { page.grid.remove(item.id) }
                config[page: page.name] = page
            }
        }
    }

    func renamePage(to name: String) {
        let old = page.name, name = name.trimmingCharacters(in: .whitespaces)
        guard !isGeneral, !name.isEmpty, name != old, config[page: name] == nil else { return }
        let done = change { config in
            var pages = config.pages
            for index in pages.indices {
                if pages[index].name == old { pages[index].name = name }
                for (id, control) in pages[index].controls { pages[index].controls[id] = control.renamingPage(old, to: name) }
            }
            var new = Config(hold: config.hold, general: pages[0])
            for page in pages.dropFirst() { new[page: page.name] = page }
            new.copySettings(from: config)
            config = new
        }
        if done { pageName = name }
    }

    func setApps(_ apps: [String]) { editPage { $0.apps = apps } }
}

extension EditorModel: PadStage {
    var isInFront: Bool { isKeyWindow() && !showsSettings }
    var stageLayout: PadCore.Layout? { layout }
    func fingersMoved(to points: [Point]) { fingers = points }
    func pick(_ id: String) { selection = id }
}

extension Control {
    fileprivate func renamingPage(_ old: String, to new: String) -> Control {
        func renamed(_ action: Action) -> Action { action == .page(old) ? .page(new) : action }
        var copy = self
        switch kind {
        case .button(let action): copy.kind = .button(renamed(action))
        case .steps(let back, let forward): copy.kind = .steps(back: renamed(back), forward: renamed(forward))
        case .draw(let shapes): copy.kind = .draw(shapes.map { Shape($0.form, action: renamed($0.action)) })
        case .slider, .choose, .window: break
        }
        return copy
    }
}
