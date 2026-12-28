import PadCore
import XCTest
@testable import PadbarKit

/// The whole way from the key and the fingers to the actions, without a trackpad or permissions.
@MainActor
final class ControllerTests: XCTestCase {
    private var url: URL!
    private var actions: [Action] = []
    private var controller: Controller!
    private var stage: Stage?
    private let device = UnsafeMutableRawPointer(bitPattern: 0x1000)!
    private let command: KeyFlags = [.command, KeyFlags(rawValue: 0x10)]

    override func setUp() async throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("padbar-\(UUID().uuidString).json")
        try Data(#"""
        { "layout": ["a b", "d d"], "controls": {
            "a": { "button": { "keys": "cmd+a" } }, "b": { "button": { "page": "Two" } },
            "d": { "draw": [{ "shape": "circle", "do": { "open": "Circle" } }, { "shape": "z", "do": { "open": "Zeta" } }] } },
          "pages": [{ "name": "Two", "layout": ["s s"], "controls": { "s": { "steps": { "back": { "type": "-" }, "forward": { "type": "+" } }, "every": 10 } } }] }
        """#.utf8).write(to: url)
        actions = []
        controller = Controller(file: try ConfigFile(url: url), showsPanel: false) { [weak self] in self?.actions.append($0) }
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: url) }

    private var clock = 1000.0
    private func touch(_ points: Point..., after: Double = 0.3) {
        clock += after
        let touches = points.enumerated().map { Engine.Touch(id: $0, position: $1) }
        controller.received(Trackpad.Frame(device: device, pad: PadSize(width: 100, height: 100), touches: touches, time: clock))
    }
    private func press() { _ = controller.received(.flags(command)) }
    private func lift() { _ = controller.received(.flags([])) }
    private func open() {
        controller.isMousePressed = { false }
        press(); controller.delayPassed()
    }

    func testHoldTapAndRelease() throws {
        open()
        XCTAssertNotNil(controller.model)
        touch(Point(0.2, 0.2)); touch()
        XCTAssertEqual(actions, [.keys(try KeyCombo("cmd+a"))])
        lift()
        XCTAssertNil(controller.model)
        touch(Point(0.2, 0.2)); touch()
        XCTAssertEqual(actions.count, 1, "closed, it does nothing")
    }

    func testItStaysClosedWhileDragging() {
        controller.isMousePressed = { true }
        press(); controller.delayPassed()
        XCTAssertNil(controller.model)
    }

    func testAShortcutClosesIt() {
        open()
        XCTAssertFalse(controller.received(.key(try? KeyCombo("cmd+c"))), "the key goes on to its app")
        XCTAssertNil(controller.model)
    }

    func testAButtonChangesThePage() {
        open()
        touch(Point(0.8, 0.2)); touch()
        XCTAssertEqual(controller.model?.page, "Two")
        touch(Point(0.1, 0.5)); touch(Point(0.13, 0.5)); touch(Point(0.35, 0.5)); touch()
        XCTAssertEqual(actions, [.type("+"), .type("+")])
    }

    func testDrawing() {
        open()
        touch(Point(0.2, 0.6))
        for p in [Point(0.4, 0.6), Point(0.6, 0.6), Point(0.4, 0.8), Point(0.2, 0.99), Point(0.4, 0.99), Point(0.6, 0.99)] { touch(p) }
        touch()
        XCTAssertEqual(actions, [.open("Zeta")])
        XCTAssertEqual(controller.model?.states["d"]?.notice, "Zeta")
        touch(Point(0.2, 0.6)); touch(Point(0.3, 0.9)); touch(Point(0.4, 0.6)); touch(Point(0.5, 0.9)); touch(Point(0.6, 0.6)); touch()
        XCTAssertEqual(actions.count, 1, "an unknown drawing does nothing")
        XCTAssertEqual(controller.model?.states["d"]?.notice, "Not recognised")
    }

    func testTwoTapsLatchAndEscapeCloses() {
        press(); lift(); press(); lift()
        XCTAssertEqual(controller.model?.isLatched, true)
        touch(Point(0.2, 0.2)); touch()
        XCTAssertEqual(actions.count, 1)
        XCTAssertFalse(controller.received(.key(try? KeyCombo("a"))))
        XCTAssertNotNil(controller.model, "typing goes on with the pad open")
        XCTAssertTrue(controller.received(.key(try? KeyCombo("escape"))), "the app in front does not get it")
        XCTAssertNil(controller.model)
    }

    // MARK: - Without a trackpad

    private func key(_ name: String) throws -> Bool { controller.received(.key(try KeyCombo("cmd+" + name))) }

    /// A page with one of each kind that the wheel can move.
    private func openAnother() throws {
        try Data(#"""
        { "layout": ["w w t", "s s b"], "controls": {
            "w": { "place": "window" }, "t": { "button": { "keys": "cmd+a" } },
            "s": { "steps": { "back": { "type": "-" }, "forward": { "type": "+" } } }, "b": { "choose": "output" } } }
        """#.utf8).write(to: url)
        controller = Controller(file: try ConfigFile(url: url), showsPanel: false) { [weak self] in self?.actions.append($0) }
        open()
    }

    func testTheArrowsChooseAndChange() throws {
        try openAnother()
        XCTAssertNil(controller.model?.focus)
        XCTAssertFalse(try key("return"), "until the arrows are used, ⌘ Return is for the app")
        XCTAssertNil(controller.model)
        lift(); open()
        XCTAssertTrue(try key("left"))
        XCTAssertEqual(controller.model?.focus, "b", "it goes round")
        XCTAssertTrue(try key("left"))
        XCTAssertEqual(controller.model?.focus, "t")
        XCTAssertTrue(try key("return"))
        XCTAssertEqual(actions, [.keys(try KeyCombo("cmd+a"))])
        XCTAssertTrue(try key("left"))
        XCTAssertEqual(controller.model?.focus, "s")
        _ = try key("up"); _ = try key("up"); _ = try key("down")
        XCTAssertEqual(actions.dropFirst(), [.type("+"), .type("+"), .type("-")])
        lift(); open()
        _ = try key("up")
        XCTAssertEqual(controller.model?.focus, "s", "it remembers the last one")
    }

    /// In an app that does not say what it has, the arrows still go through it, downwards.
    func testAListWithoutNamesUsesTheKeys() throws {
        try Data(#"{ "layout": ["a"], "controls": { "a": { "choose": "list" } } }"#.utf8).write(to: url)
        controller = Controller(file: try ConfigFile(url: url), showsPanel: false) { [weak self] in self?.actions.append($0) }
        open()
        XCTAssertTrue(try key("right"))
        _ = try key("down"); _ = try key("up")
        XCTAssertEqual(actions, [.keys(try KeyCombo("ctrl+tab")), .keys(try KeyCombo("ctrl+shift+tab"))])
    }

    func testTheWheelPlacesAWindowAndEscapeForgetsIt() throws {
        try openAnother()
        _ = try key("left")
        _ = try key("right")
        XCTAssertEqual(controller.model?.focus, "w")
        let all = try XCTUnwrap(controller.model).window.desk.usual
        controller.received(.scroll(0.6))
        XCTAssertNil(controller.model?.states["w"]?.slot, "not a whole notch yet")
        controller.received(.scroll(0.6))
        XCTAssertEqual(controller.model?.states["w"]?.slot, all[controller.model!.window.desk.nearest(to: Rect(x: 0, y: 0, width: 1, height: 1), on: 0) + 1])
        _ = try key("right")
        XCTAssertNil(controller.model?.states["w"]?.slot, "going to another one places it")
        controller.received(.scroll(2))
        XCTAssertTrue(try key("escape"))
        XCTAssertNil(controller.model)
    }

    func testTheMouseIsAFinger() throws {
        try openAnother()
        let model = try XCTUnwrap(controller.model), height = model.width * model.pad.height / model.pad.width
        model.window.desk = .single
        controller.received(.move(-1000, -1000))
        XCTAssertEqual(model.pointer, Point(0, 0))
        XCTAssertEqual(model.focus, "w")
        controller.received(.down)
        controller.received(.move(model.width * 0.3, height * 0.4))
        XCTAssertEqual(model.states["w"]?.slot, Slot(column: 0, width: 3))
        controller.received(.up)
        XCTAssertNil(model.states["w"]?.slot)
        controller.received(.move(1000, -1000))
        controller.received(.down); controller.received(.up)
        XCTAssertEqual(actions, [.keys(try KeyCombo("cmd+a"))])
        touch(Point(0.1, 0.9))
        XCTAssertNil(model.pointer, "a finger takes over")
        XCTAssertNil(model.focus)
    }

    func testWhatTheMouseSays() throws {
        func wheel(_ up: Int32, _ right: Int32 = 0) throws -> EventTaps.Pointer? {
            let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: up, wheel2: right, wheel3: 0))
            return EventTaps.pointer(.scrollWheel, event)
        }
        XCTAssertEqual(try wheel(1), .scroll(1))
        XCTAssertEqual(try wheel(-2), .scroll(-2))
        XCTAssertEqual(try wheel(40), .scroll(4), "however fast it turns")
        XCTAssertEqual(try wheel(0), nil)
        let fingers = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 30, wheel2: 0, wheel3: 0))
        XCTAssertEqual(EventTaps.pointer(.scrollWheel, fingers), .scroll(3))
        fingers.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2)
        XCTAssertNil(EventTaps.pointer(.scrollWheel, fingers), "two fingers on a trackpad")
    }

    func testPaused() {
        controller.isPaused = true
        open()
        XCTAssertNil(controller.model)
    }

    func testTheEditorInFrontPicksInstead() throws {
        let config = try ConfigFile(url: url).config
        let stage = Stage(layout: try config.layout(of: config.general))
        self.stage = stage
        controller.stage = stage
        open()
        XCTAssertNil(controller.model)
        touch(Point(0.8, 0.2))
        XCTAssertEqual(stage.picked, ["b"])
        touch(Point(0.2, 0.2))
        XCTAssertEqual(stage.picked, ["b"], "moving the same finger does not pick again")
        touch(); touch(Point(0.5, 0.8)); touch()
        XCTAssertEqual(stage.picked, ["b", "d"])
        XCTAssertTrue(actions.isEmpty)
        lift()
        XCTAssertEqual(stage.points, [])
    }

    func testRecordingAShortcut() throws {
        var recorded: KeyCombo?
        controller.onShortcut = { recorded = $0 }
        press()
        XCTAssertTrue(controller.received(.key(try KeyCombo("cmd+shift+4"))), "macOS must not see it")
        XCTAssertEqual(recorded, try KeyCombo("cmd+shift+4"))
        XCTAssertFalse(controller.received(.key(try KeyCombo("cmd+c"))))
    }

    @MainActor
    private final class Stage: PadStage {
        let isInFront = true
        let stageLayout: PadCore.Layout?
        var picked: [String] = []
        var points: [Point] = [Point(9, 9)]
        init(layout: PadCore.Layout) { stageLayout = layout }
        func fingersMoved(to points: [Point]) { self.points = points }
        func pick(_ id: String) { picked.append(id) }
    }

    /// With the arrows: the song, its buttons, and Return on the last one used as soon as it opens.
    func testTheButtonsOfASong() throws {
        try Data(#"{ "layout": ["s s s", "s s s"], "controls": { "s": { "slider": "track" } } }"#.utf8).write(to: url)
        controller = Controller(file: try ConfigFile(url: url), showsPanel: false) { [weak self] in self?.actions.append($0) }
        func key(_ code: UInt16) -> Bool { controller.received(.key(KeyCombo(keyCode: code, flags: command))) }
        open()
        XCTAssertFalse(key(36), "nothing in focus yet")
        open(); lift(); open()
        XCTAssertTrue(key(124)); XCTAssertEqual(controller.model?.focus, "s/previous")
        XCTAssertTrue(key(124)); XCTAssertTrue(key(124)); XCTAssertTrue(key(36))
        XCTAssertEqual(actions, [.media(.next)])
        XCTAssertTrue(key(123)); XCTAssertTrue(key(36))
        XCTAssertTrue(key(123)); XCTAssertTrue(key(123)); XCTAssertEqual(controller.model?.focus, "s"); XCTAssertTrue(key(36))
        XCTAssertEqual(actions, [.media(.next), .media(.playPause), .media(.playPause)])
        XCTAssertNotNil(controller.model, "it stays open")
    }
}
