import AppKit
import PadCore

/// The editor, when it is in front: holding the key picks controls on it instead of opening the pad.
@MainActor
protocol PadStage: AnyObject {
    var isInFront: Bool { get }
    var stageLayout: PadCore.Layout? { get }
    func fingersMoved(to points: [Point])
    func pick(_ id: String)
}

/// Ties it all together: held key → pad open → touches, or arrows and wheel → actions.
@MainActor
final class Controller {
    private let file: ConfigFile
    let trackpad = Trackpad()
    private let taps = EventTaps()
    private let panel = HUDPanel()
    private let perform: @MainActor (Action) -> Void
    private let showsPanel: Bool

    weak var stage: PadStage?
    /// While set, the next combination goes here and does nothing else.
    var onShortcut: ((KeyCombo) -> Void)?
    var isPaused = false { didSet { if isPaused { dismiss() } } }
    private(set) var isRunning = false

    private var hold: HoldDetector
    private var heldSince = 0.0
    /// The tests cannot depend on what someone does meanwhile.
    var isMousePressed: () -> Bool = { NSEvent.pressedMouseButtons != 0 }
    private var delay: Timer?
    private var watchdog: Timer?
    private var lastTouch = 0.0
    private(set) var model: HUDModel?
    private var isPicking = false
    private var sliders: [String: SliderModel] = [:]
    private var engines: [UnsafeMutableRawPointer: Engine] = [:]
    private var pickers: [UnsafeMutableRawPointer: Set<Int>] = [:]
    private var placer: WindowPlacer?
    private let lists = AppLists()
    private var clock: Timer?
    private var hasAskedForScreen = false

    // Without a trackpad.
    /// The last control used on each page: the next time, the wheel moves it straight away.
    private var favourites: [String: String] = [:]
    /// The mouse, as one more finger while its button is down.
    private var mouse: Engine?
    /// The arrows, the wheel or the mouse have been used since it opened.
    private var isSteering = false
    /// Parts of a step the wheel still owes.
    private var turned = 0.0
    /// What was changed without a finger waits for a pause, or for the key to go up.
    private var unsettled: (id: String, timer: Timer?)?

    /// A latched pad nobody touches closes after this long: the pointer is blocked meanwhile.
    static let latchPatience = 20.0
    /// How much of a slider one notch of the wheel, or one press of an arrow, moves.
    static let notch = 0.02

    convenience init(file: ConfigFile) { self.init(file: file, showsPanel: true) { $0.perform() } }

    init(file: ConfigFile, showsPanel: Bool, perform: @escaping @MainActor (Action) -> Void) {
        self.file = file
        self.showsPanel = showsPanel
        self.perform = perform
        hold = HoldDetector(keys: file.config.hold, latches: file.config.latch)
    }

    /// Needs the Accessibility permission. Returns false if macOS refuses the event taps.
    func start() -> Bool {
        guard !isRunning else { return true }
        taps.onInput = { [weak self] in self?.received($0) ?? false }
        taps.onPointer = { [weak self] pointer in
            guard let self, !trackpad.isTouched else { return }
            received(pointer)
        }
        trackpad.onFrame = { [weak self] in self?.received($0) }
        guard taps.start() else { return false }
        trackpad.start()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in Monitor.forget() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.wakeList() } }
        wakeList()
        isRunning = true
        return true
    }

    // MARK: - Held key

    /// Returns true to keep the event.
    func received(_ input: EventTaps.Input) -> Bool {
        if let onShortcut {
            guard case .key(let combo?) = input else { return false }
            self.onShortcut = nil
            onShortcut(combo)
            return true
        }
        guard !isPaused else { return false }

        switch input {
        case .flags(let flags):
            if hold.state == .idle {
                file.reloadIfChanged()
                let config = file.config
                if hold.keys != config.hold { hold = HoldDetector(keys: config.hold, latches: config.latch) }
                hold.latches = config.latch && stage?.isInFront != true
            }
            hold.flagsChanged(flags, at: Trackpad.now)
        case .key(let combo):
            if model != nil, let combo, handle(combo) { return true }
            hold.interrupted()
            lookAtTabs()
        case .click:
            hold.interrupted()
            lookAtTabs()
        }
        holdChanged()
        return false
    }

    /// Whether the page of the app in front has one of these.
    private func isInFront(_ choices: Choice...) -> Bool {
        guard showsPanel, let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        return file.config.page(forApp: app).controls.values.contains { control in choices.contains { control.kind == .choose($0) } }
    }

    /// Keeps a picture of the tab in front, in the apps whose page shows them.
    private func lookAtTabs() { if isInFront(.tabs) { lists.lookSoon() } }

    private func wakeList() { if isInFront(.tabs, .list) { lists.wake() } }

    private func holdChanged() {
        if hold.state == .armed {
            guard delay == nil else { return }
            heldSince = Trackpad.now
            delay = .scheduledTimer(withTimeInterval: file.config.holdDelay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.delayPassed() }
            }
        } else {
            delay?.invalidate()
            delay = nil
            if hold.state == .latched { open() } else if !hold.isOpen { close() }
        }
    }

    func delayPassed() {
        delay?.invalidate()
        delay = nil
        // Mid-drag: opening now would swallow the button's release and leave the drag stuck.
        if isMousePressed() { hold.interrupted() }
        if hold.delayPassed() { open() }
    }

    private func dismiss() {
        hold.close()
        holdChanged()
    }

    // MARK: - Open and close

    private func open() {
        guard model == nil, !isPicking else { return }
        if let stage, stage.isInFront {
            isPicking = true
            pickers = trackpad.resting(since: heldSince).mapValues(\.fingers)
        } else {
            let page = file.config.page(forApp: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
            guard show(page, resting: trackpad.resting(since: heldSince)) else { return }
            // With nothing to touch, show from the start what the wheel and the arrows will move.
            if showsPanel, !trackpad.isWithinReach { focusFavourite() }
        }
        lastTouch = Trackpad.now
        trackpad.isActive = true
        if showsPanel { taps.blockPointer(true) }
        startWatchdog()
        // The time of what is playing.
        clock = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for (id, slider) in self.sliders where slider.track?.isPlaying == true { slider.follow(); self.show(slider, on: id) }
            }
        }
    }

    @discardableResult
    private func show(_ page: Page, resting: [UnsafeMutableRawPointer: (pad: PadSize, fingers: Set<Int>)]) -> Bool {
        let config = file.config
        // The config is checked when it is read, so this always works.
        guard let layout = try? config.layout(of: page) else { return false }
        let model = HUDModel(config: config, layout: layout, pad: trackpad.mainSize)
        model.problem = file.problem
        model.isLatched = hold.state == .latched
        model.page = page.name
        self.model = model
        if showsPanel, placer == nil, layout.cells.contains(where: { $0.control.kind == .window }) { placer = WindowPlacer() }
        model.window = placer?.place ?? WindowPlace(desk: WindowPlacer.desk)
        engines = resting.mapValues { Engine(layout: layout, pad: $0.pad, resting: $0.fingers, desk: model.window.desk) }
        mouse = nil
        sliders = [:]
        for cell in layout.cells {
            if case .slider(let target) = cell.control.kind { sliders[cell.id] = SliderModel(target: target) }
        }
        refresh()
        if showsPanel { panel.show(model) }
        return true
    }

    private func close() {
        guard model != nil || isPicking else { return }
        settle()
        // Letting go of the key with a finger still choosing counts as choosing, as with ⌘ Tab.
        for (id, state) in model?.states ?? [:] where state.slot != nil || state.chooser?.isMoved == true { handle(.release(id), from: nil) }
        trackpad.isActive = false
        watchdog?.invalidate()
        watchdog = nil
        clock?.invalidate()
        clock = nil
        taps.blockPointer(false)
        panel.hide()
        WindowPlacer.hidePreview()
        // Not over the panel, and only once: macOS explains it on its own.
        if showsPanel, !hasAskedForScreen, !Permission.seesScreen, model?.layout.cells.contains(where: { $0.control.kind == .choose(.tabs) }) == true {
            hasAskedForScreen = true
            Permission.askForScreen()
        }
        if isPicking { stage?.fingersMoved(to: []) }
        isPicking = false
        model = nil
        engines = [:]
        pickers = [:]
        sliders = [:]
        placer = nil
        mouse = nil
        lists.stop()
        turned = 0
        isSteering = false
    }

    /// If macOS ever loses the key release (a password field, a locked screen), the pointer must not
    /// stay frozen: check the keyboard directly. A latched pad has no key to check, only a time.
    private func startWatchdog() {
        guard showsPanel else { return }
        func isHeld() -> Bool {
            hold.keys.matchesEitherSide(KeyFlags(rawValue: CGEventSource.flagsState(.hidSystemState).rawValue))
        }
        let isLatched = hold.state == .latched
        guard isLatched || isHeld() else { return log("cannot read the keyboard directly; going on without the watchdog") }
        var misses = 0
        watchdog = .scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if isLatched {
                    if Trackpad.now - self.lastTouch > Self.latchPatience { self.dismiss() }
                    return
                }
                misses = isHeld() ? 0 : misses + 1
                guard misses >= 2 else { return }
                self.hold.flagsChanged([], at: Trackpad.now)
                self.holdChanged()
            }
        }
    }

    // MARK: - What the tiles show

    private func refresh() {
        guard let model else { return }
        for (id, slider) in sliders {
            slider.refresh { [weak self, weak slider] in
                if let slider { self?.show(slider, on: id) }
            }
            show(slider, on: id)
        }
        for cell in model.layout.cells {
            switch cell.control.kind {
            case .button(.toggle(let toggle)):
                let device = toggle == .mute ? AudioDevice.output : AudioDevice.input
                model.states[cell.id, default: TileState()].isOn = device?.isMuted == true
            case .choose(let choice) where choice == .tabs || choice == .list:
                guard showsPanel else { break }
                lists.read(pictured: choice == .tabs) { [weak self, weak model] in
                    guard let self, let model, self.model === model else { return }
                    let old = model.states[cell.id]?.chooser, new = lists.chooser(choice)
                    model.states[cell.id, default: TileState()].chooser = old?.updated(to: new) ?? new
                }
            case .choose(let choice) where choice != .apps:
                model.states[cell.id, default: TileState()].chooser = .open(choice)
            default: break
            }
        }
    }

    private func show(_ slider: SliderModel, on id: String) {
        guard let model, sliders[id] === slider else { return }
        var state = model.states[id] ?? TileState()
        state.value = slider.value
        state.text = slider.text
        state.rest = slider.rest
        state.title = slider.title
        state.artist = slider.track?.artist
        state.player = slider.track.map { .init(isPlaying: $0.isPlaying, hasNext: $0.hasNext, hasPrevious: $0.hasPrevious, canSkip: $0.duration != nil) }
        model.states[id] = state
    }

    private func notice(_ text: String, on id: String) {
        guard let model else { return }
        model.states[id, default: TileState()].notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak model] in
            if model?.states[id]?.notice == text { model?.states[id]?.notice = nil }
        }
    }

    // MARK: - Touches

    func received(_ frame: Trackpad.Frame) {
        lastTouch = frame.time
        if isPicking { return pick(frame) }
        guard let model else { return }
        if !frame.touches.isEmpty, model.focus != nil || model.pointer != nil {
            settle()
            model.focus = nil
            model.pointer = nil
            mouse = nil
        }
        var engine = engines[frame.device] ?? Engine(layout: model.layout, pad: frame.pad, desk: model.window.desk)
        let events = engine.update(frame.touches, at: frame.time)
        engines[frame.device] = engine
        model.fingers = engine.fingers
        taps.passesGestures = engine.isGesture ? hold.keys.flags : nil
        for event in events { handle(event, from: frame.device) }
    }

    private func pick(_ frame: Trackpad.Frame) {
        guard let stage else { return }
        let known = pickers[frame.device] ?? []
        for touch in frame.touches where !known.contains(touch.id) && touch.size <= Engine.palmLimit {
            if let cell = stage.stageLayout?.cell(at: touch.position) {
                stage.pick(cell.id)
                tap(frame.device, .tick)
            }
        }
        pickers[frame.device] = Set(frame.touches.map(\.id))
        stage.fingersMoved(to: frame.touches.map(\.position))
    }

    /// `device` is nil when it was not a finger: there is nothing to vibrate.
    private func handle(_ event: Engine.Event, from device: UnsafeMutableRawPointer?) {
        guard let model else { return }
        switch event {
        case .hover:
            tap(device, .press)

        case .slide(let id, let delta):
            guard let slider = sliders[id] else { return }
            favourites[model.page] = id
            switch slider.move(by: delta) {
            case .none: break
            case .step: tap(device, .tick)
            case .end: tap(device, .stop)
            }
            show(slider, on: id)

        case .step(let id, let direction):
            switch model.layout[id]?.control.kind {
            case .steps(let back, let forward):
                run(direction > 0 ? forward : back)
                tap(device, .tick)
            case .choose(let choice):
                var chooser = model.states[id]?.chooser ?? .open(choice)
                if choice == .tabs || choice == .list, chooser.items.isEmpty {
                    // Not every app says what it has. The keys still work.
                    let keys = Self.keys(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
                    for _ in 0..<abs(direction) { perform(.keys(direction > 0 ? keys.next : keys.previous)) }
                    return tap(device, .tick)
                }
                tap(device, chooser.move(by: direction) ? .tick : .stop)
                model.states[id, default: TileState()].chooser = chooser
            default: break
            }

        case .aim(let id, let slot):
            guard placer != nil || !showsPanel else { return tap(device, .stop) }
            model.states[id, default: TileState()].slot = slot
            placer?.preview(slot)
            tap(device, .tick)

        case .release(let id):
            sliders[id]?.commit()
            if let chooser = model.states[id]?.chooser {
                activate(chooser)
                // The apps go back to their label; the devices go on showing the one in use.
                model.states[id]?.chooser = chooser.choice == .apps ? nil : Chooser(chooser.choice, items: chooser.items, index: chooser.index)
            }
            if let slot = model.states[id]?.slot {
                placer?.place(slot)
                WindowPlacer.hidePreview()
                model.states[id]?.slot = nil
                tap(device, .press)
            }

        case .stroke(let id, let points):
            guard case .draw(let shapes)? = model.layout[id]?.control.kind, points.count > 2 else { return }
            guard let index = ShapeMatcher(shapes).match(points) else {
                tap(device, .stop)
                return notice(tr("Not recognised"), on: id)
            }
            tap(device, .press)
            notice(shapes[index].action.title, on: id)
            run(shapes[index].action)

        case .press(let id):
            guard let control = model.layout[id]?.control, case .button(let action) = control.kind else { return }
            if let owner = model.layout[id]?.owner, case .media(let key) = action { return press(key, on: owner, device) }
            if control.closes {
                dismiss()
                // Give the panel time to leave the screen.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [perform] in perform(action) }
            } else {
                run(action)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.refresh() }
            }
        }
    }

    /// A button of the song.
    private func press(_ key: Action.MediaKey, on id: String, _ device: UnsafeMutableRawPointer? = nil) {
        guard showsPanel else { return perform(.media(key)) }
        guard let slider = sliders[id], slider.press(key) else { return tap(device, .stop) }
        show(slider, on: id)
        // The player takes a moment to change, and a page to load what comes next.
        for wait in [0.5, 1.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self, weak slider] in
                guard let self, let slider, sliders[id] === slider else { return }
                slider.refresh { [weak self, weak slider] in if let slider { self?.show(slider, on: id) } }
            }
        }
    }

    private func run(_ action: Action) {
        if case .page(let name) = action {
            // The fingers still down belong to the page that is leaving.
            if let page = file.config[page: name] { show(page, resting: trackpad.resting(since: .infinity)) }
        } else {
            perform(action)
        }
    }

    private static let tabKeys = (previous: try! KeyCombo("ctrl+shift+tab"), next: try! KeyCombo("ctrl+tab"))
    private static let slackKeys = (previous: try! KeyCombo("option+up"), next: try! KeyCombo("option+down"))
    private static func keys(for app: String?) -> (previous: KeyCombo, next: KeyCombo) { app == "com.tinyspeck.slackmacgap" ? slackKeys : tabKeys }

    private func activate(_ chooser: Chooser) {
        guard showsPanel, chooser.isMoved, let chosen = chooser.chosen else { return }
        switch chooser.choice {
        case .tabs, .list:
            lists.open(chosen)
            if chooser.choice == .tabs { lists.lookSoon() }
        default: chooser.activate()
        }
    }

    private func tap(_ device: UnsafeMutableRawPointer?, _ feel: Trackpad.Feel) {
        if showsPanel, let device { trackpad.tap(device, feel, strength: file.config.haptics) }
    }

    // MARK: - Without a trackpad

    /// ← → choose a control, ↑ ↓ change it, Return presses it and Escape leaves things as they were.
    /// Returns true to keep the key.
    private func handle(_ combo: KeyCombo) -> Bool {
        guard let model else { return false }
        switch combo.keyCode {
        case 123, 124: focus(model.layout.next(from: model.focus ?? favourite, by: combo.keyCode == 124 ? 1 : -1)?.id)
        case 125, 126:
            focusFavourite()
            turn(combo.keyCode == 126 ? 1 : -1)
        case 36:
            guard let id = model.focus else { return false }
            switch model.layout[id]?.control.kind {
            case .button: settle(); handle(.press(id), from: nil)
            case .slider(.track): settle(); press(.playPause, on: id)
            // With nothing to press, and until something is chosen here, ⌘ Return is for the app in front.
            default:
                guard isSteering else { return false }
                settle()
            }
        case 53:
            forget()
            for id in model.states.keys { model.states[id]?.slot = nil; model.states[id]?.chooser = nil }
            dismiss()
        default: return false
        }
        isSteering = true
        lastTouch = Trackpad.now
        return true
    }

    func received(_ pointer: EventTaps.Pointer) {
        guard let model, !isPicking else { return }
        lastTouch = Trackpad.now
        isSteering = true
        switch pointer {
        case .scroll(let notches):
            focusFavourite()
            turn(notches)
        case .move(let dx, let dy):
            let from = model.pointer ?? (model.focus ?? favourite).flatMap { model.layout[$0]?.frame.center } ?? Point(0.5, 0.5)
            let height = model.width * model.pad.height / model.pad.width
            let to = Point(min(max(from.x + dx / model.width, 0), 1), min(max(from.y + dy / height, 0), 1))
            model.pointer = to
            if mouse != nil { drag(to) } else if let id = model.layout.cell(at: to)?.id { focus(id) }
        case .down:
            guard let at = model.pointer else { return }
            settle()
            mouse = Engine(layout: model.layout, pad: model.pad, desk: model.window.desk)
            drag(at)
        case .up:
            drag(nil)
            mouse = nil
        }
    }

    private func drag(_ point: Point?) {
        guard let model, var engine = mouse else { return }
        let events = engine.update(point.map { [.init(id: 0, position: $0)] } ?? [], at: Trackpad.now)
        mouse = engine
        model.fingers = engine.fingers
        for event in events { handle(event, from: nil) }
    }

    private var favourite: String? {
        guard let model else { return nil }
        if let id = favourites[model.page], model.layout[id] != nil { return id }
        return (model.layout.cells.first { $0.control.kind == .slider(.volume) } ?? model.layout.next(from: nil, by: 1))?.id
    }

    private func focusFavourite() { if model?.focus == nil { focus(favourite) } }

    private func focus(_ id: String?) {
        guard let model, let id, id != model.focus else { return }
        settle()
        turned = 0
        model.focus = id
        favourites[model.page] = id
    }

    /// Changes the control in focus by some notches of the wheel.
    private func turn(_ notches: Double) {
        guard let model, let id = model.focus, let kind = model.layout[id]?.control.kind else { return }
        if case .slider(let target) = kind {
            handle(.slide(id, notches * Self.notch), from: nil)
            // Only a song has something to do at the end, and it should not wait for the key.
            if target == .track { settleLater(id, after: 0.4) }
            return
        }
        turned += notches
        let steps = Int(turned)
        guard steps != 0 else { return }
        turned -= Double(steps)
        switch kind {
        case .steps:
            for _ in 0..<abs(steps) { handle(.step(id, steps.signum()), from: nil) }
        case .choose(let choice):
            // A list goes down, as it is read.
            handle(.step(id, choice == .list ? -steps : steps), from: nil)
            settleLater(id)
        case .window:
            let window = model.window, all = window.desk.usual
            let now = model.states[id]?.slot.flatMap(all.firstIndex) ?? window.desk.nearest(to: window.frame, on: window.screen ?? 0)
            handle(.aim(id, all[min(max(now + steps, 0), all.count - 1)]), from: nil)
            settleLater(id)
        case .slider, .button, .draw: break
        }
    }

    private func settleLater(_ id: String, after pause: Double? = nil) {
        unsettled?.timer?.invalidate()
        unsettled = (id, pause.map { pause in
            .scheduledTimer(withTimeInterval: pause, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.settle() } }
        })
    }

    /// Does what lifting the finger would do.
    private func settle() {
        guard let id = unsettled?.id else { return }
        forget()
        handle(.release(id), from: nil)
    }

    private func forget() {
        unsettled?.timer?.invalidate()
        unsettled = nil
    }
}
