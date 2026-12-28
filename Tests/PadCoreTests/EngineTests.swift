import XCTest
@testable import PadCore

final class EngineTests: XCTestCase {
    /// 100 × 100 mm, so a hundredth of the pad is a millimetre.
    private let pad = PadSize(width: 100, height: 100)
    private var clock = 0.0

    private func engine(resting: Set<Int> = []) throws -> Engine {
        let text = """
        {
          layout: ["vol a b", "vol strip strip", "vol d d"],
          controls: {
            vol: { slider: "volume" },
            a: { button: { media: "next" } }, b: { button: { media: "previous" } },
            strip: { steps: { back: { keys: "a" }, forward: { keys: "b" } }, every: 10 },
            d: { draw: [] },
          },
        }
        """
        let config = try Config(json: Data(text.utf8))
        return Engine(layout: try config.layout(of: config.general), pad: pad, resting: resting)
    }

    private func touch(_ x: Double, _ y: Double, id: Int = 1, size: Double = 9) -> Engine.Touch {
        .init(id: id, position: Point(x / 100, y / 100), size: size)
    }

    /// One frame, a second after the last one unless told otherwise.
    private func send(_ e: inout Engine, _ touches: Engine.Touch..., after: Double = 1) -> [Engine.Event] {
        clock += after
        return e.update(touches, at: clock)
    }

    func testButtonFiresOnLift() throws {
        var e = try engine()
        XCTAssertEqual(send(&e, touch(50, 20)), [.hover("a")])
        XCTAssertEqual(send(&e, touch(51, 21)), [])
        XCTAssertEqual(send(&e), [.press("a")])
        XCTAssertEqual(send(&e), [])
    }

    func testSlideAcrossButtonsPicksTheLast() throws {
        var e = try engine()
        _ = send(&e, touch(50, 20))
        XCTAssertEqual(send(&e, touch(68, 20)), [], "still inside the margin of a")
        XCTAssertEqual(send(&e, touch(80, 20)), [.hover("b")])
        XCTAssertEqual(send(&e), [.press("b")])
    }

    func testSlidingOffAButtonCancels() throws {
        var e = try engine()
        _ = send(&e, touch(50, 20))
        XCTAssertEqual(send(&e, touch(50, 50)), [])
        XCTAssertEqual(send(&e), [])
    }

    func testVerticalSliderIsRelativeAndKeepsTheFinger() throws {
        var e = try engine()
        XCTAssertEqual(send(&e, touch(10, 60)), [], "touching does not change the value")
        XCTAssertEqual(send(&e, touch(10, 59)), [], "within the slop")
        XCTAssertEqual(send(&e, touch(10, 58)), [], "the slop itself is not counted")
        guard case .slide("vol", let up)? = send(&e, touch(10, 48)).first else { return XCTFail() }
        XCTAssertEqual(up, 0.1, accuracy: 1e-9)
        guard case .slide("vol", let down)? = send(&e, touch(38, 68)).first else { return XCTFail() }
        XCTAssertEqual(down, -0.2, accuracy: 1e-9, "keeps control outside its cell, at full speed while it is near")
        XCTAssertEqual(send(&e), [.release("vol")])
    }

    func testSliderSlowsDownAwayFromIt() throws {
        var e = try engine()
        _ = send(&e, touch(10, 60))
        _ = send(&e, touch(10, 58))
        // 33.3 is the edge of the slider, plus 6 of margin and 12 to halve the speed.
        guard case .slide("vol", let half)? = send(&e, touch(100 / 3 + 18, 48)).first else { return XCTFail() }
        XCTAssertEqual(half, 0.05, accuracy: 1e-9)
        XCTAssertEqual(e.fingers.first?.speed ?? 0, 0.5, accuracy: 1e-9)
    }

    func testSteps() throws {
        var e = try engine()
        _ = send(&e, touch(40, 50))
        _ = send(&e, touch(42, 50))
        XCTAssertEqual(send(&e, touch(51, 50)), [])
        XCTAssertEqual(e.fingers.first?.progress ?? 0, 0.9, accuracy: 1e-9)
        XCTAssertEqual(send(&e, touch(73, 50)), [.step("strip", 1), .step("strip", 1), .step("strip", 1)])
        XCTAssertEqual(send(&e, touch(64, 50)), [])
        XCTAssertEqual(send(&e, touch(61, 50)), [.step("strip", -1)])
        XCTAssertEqual(send(&e), [.release("strip")])
    }

    /// A list goes down as it is read, whatever its shape.
    func testAListGoesDown() throws {
        let layout = try Layout(grid: Grid(["a"]), controls: ["a": Control(kind: .choose(.list), label: "", every: 10)])
        var e = Engine(layout: layout, pad: PadSize(width: 160, height: 100))
        _ = e.update([.init(id: 1, position: Point(0.5, 0.2))], at: 1)
        _ = e.update([.init(id: 1, position: Point(0.5, 0.25))], at: 1.1)
        XCTAssertEqual(e.update([.init(id: 1, position: Point(0.9, 0.36))], at: 1.2), [.step("a", 1)])
        XCTAssertEqual(e.update([.init(id: 1, position: Point(0.9, 0.24))], at: 1.3), [.step("a", -1)])
    }

    func testRestingFingersAndPalmsDoNothing() throws {
        var e = try engine(resting: [1])
        XCTAssertEqual(send(&e, touch(50, 20)), [])
        XCTAssertEqual(e.fingers.first?.isIgnored, true)
        XCTAssertEqual(send(&e, touch(50, 20), touch(80, 20, id: 2)), [.hover("b")], "a resting thumb is not half a gesture")
        XCTAssertFalse(e.isGesture)
        XCTAssertEqual(send(&e), [.press("b")])
        XCTAssertEqual(send(&e, touch(50, 20)), [.hover("a")], "the same id works once lifted")

        var palm = try engine()
        _ = send(&palm, touch(50, 20))
        _ = send(&palm, touch(50, 20, size: 30))
        XCTAssertEqual(send(&palm, touch(50, 20)), [])
        XCTAssertEqual(send(&palm), [])
    }

    func testTwoFingersOneAfterTheOther() throws {
        var e = try engine()
        _ = send(&e, touch(10, 60, id: 1))
        _ = send(&e, touch(10, 60, id: 1), touch(50, 20, id: 2))
        _ = send(&e, touch(10, 50, id: 1), touch(50, 20, id: 2))
        XCTAssertFalse(e.isGesture)
        XCTAssertEqual(send(&e, touch(10, 50, id: 1)), [.press("a")])
        _ = send(&e, touch(10, 50, id: 1), touch(12, 50, id: 3))
        XCTAssertEqual(send(&e, touch(10, 50, id: 1), touch(12, 20, id: 3)), [], "one finger per slider")
    }

    func testTwoFingersTogetherAreAGesture() throws {
        var e = try engine()
        _ = send(&e, touch(45, 20, id: 1))
        XCTAssertEqual(send(&e, touch(45, 20, id: 1), touch(65, 20, id: 2), after: 0.05), [])
        XCTAssertTrue(e.isGesture)
        XCTAssertEqual(send(&e, touch(45, 40, id: 1), touch(65, 40, id: 2), after: 0.05), [])
        XCTAssertEqual(send(&e), [], "no button is pressed")
        XCTAssertTrue(e.isGesture, "the scroll may still be coasting")
        XCTAssertEqual(send(&e, touch(50, 20, id: 3)), [.hover("a")])
        XCTAssertFalse(e.isGesture)
    }

    func testTwoFarFingersAreNotAGesture() throws {
        var e = try engine()
        XCTAssertEqual(send(&e, touch(5, 50, id: 1), touch(90, 20, id: 2)), [.hover("b")])
        XCTAssertFalse(e.isGesture)
    }

    func testDrawing() throws {
        var e = try engine()
        _ = send(&e, touch(40, 80))
        _ = send(&e, touch(60, 80))
        XCTAssertEqual(e.fingers.first?.trail.count, 2)
        XCTAssertEqual(send(&e), [.stroke("d", [Point(40, 80), Point(60, 80)])])
    }

    func testPlacingAWindow() throws {
        let config = try Config(json: Data(#"{ layout: ["w", "w", "a"], controls: { w: { place: "window" }, a: { button: { media: "next" } } } }"#.utf8))
        var e = Engine(layout: try config.layout(of: config.general), pad: pad)
        XCTAssertEqual(send(&e, touch(5, 30)), [])
        XCTAssertEqual(send(&e, touch(7, 30)), [], "a touch that hardly moves places nothing")
        XCTAssertEqual(send(&e), [])
        _ = send(&e, touch(5, 30))
        XCTAssertEqual(send(&e, touch(30, 30)), [.aim("w", Slot(column: 0, width: 2))])
        XCTAssertEqual(send(&e, touch(31, 35)), [], "the same part of the screen")
        XCTAssertEqual(send(&e, touch(49, 35)), [.aim("w", Slot(column: 0, width: 3))])
        XCTAssertEqual(send(&e, touch(130, 90)), [.aim("w", Slot(column: 0, width: 6))], "outside, it stays at the edge")
        XCTAssertEqual(send(&e), [.release("w")])
        _ = send(&e, touch(95, 5))
        XCTAssertEqual(send(&e, touch(60, 8)), [.aim("w", Slot(column: 3, width: 3, rows: .top))])
    }

    func testSlots() {
        XCTAssertEqual(Slot(from: Point(0.9, 0.9), to: Point(0.6, 0.8), columns: 12), Slot(column: 7, width: 4, of: 12, rows: .bottom))
        XCTAssertEqual(Slot(from: Point(0, 0), to: Point(1, 1), columns: 6).frame, Rect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertEqual(Desk.columns(aspect: 3440.0 / 1440), 12)
        XCTAssertEqual(Desk.columns(aspect: 1.55), 6)
    }

    /// Three displays in a row, the middle one lower and very wide.
    private let desk = Desk([Rect(x: -1920, y: 0, width: 1920, height: 1080), Rect(x: 0, y: 180, width: 3440, height: 1440), Rect(x: 3440, y: 0, width: 1920, height: 1080)])

    func testTheDeskInSmall() {
        let tile = PadSize(width: 90, height: 40), frames = desk.frames(on: tile)
        for (frame, screen) in zip(frames, desk.screens) {
            XCTAssertEqual(frame.width * tile.width / (frame.height * tile.height), screen.width / screen.height, accuracy: 1e-9, "same shape")
            XCTAssertTrue(frame.x >= 0 && frame.x + frame.width <= 1 && frame.y >= 9.0 / 40 - 1e-9 && frame.y + frame.height <= 1)
        }
        XCTAssertEqual(frames[0].x + frames[0].width, frames[1].x, accuracy: 1e-9)
        XCTAssertEqual(Desk.single.frames(on: tile), [Rect(x: 0, y: 0, width: 1, height: 1)])
        for (index, slot) in desk.usual.enumerated() { XCTAssertEqual(desk.nearest(to: slot.frame, on: slot.screen), index) }
        XCTAssertEqual(desk.usual.map(\.screen), desk.usual.map(\.screen).sorted(), "from left to right")
    }

    func testPlacingAWindowOnAnotherScreen() throws {
        let tile = PadSize(width: 90, height: 40), frames = desk.frames(on: tile)
        func at(_ screen: Int, _ x: Double, _ y: Double) -> Point {
            Point(frames[screen].x + x * frames[screen].width, frames[screen].y + y * frames[screen].height)
        }
        XCTAssertEqual(desk.slot(from: at(2, 0.1, 0.5), to: at(2, 0.45, 0.5), on: tile), Slot(column: 0, width: 3, screen: 2))
        XCTAssertEqual(desk.slot(from: at(1, 0.6, 0.2), to: at(1, 0.9, 0.1), on: tile), Slot(column: 7, width: 4, of: 12, rows: .top, screen: 1))
        XCTAssertEqual(desk.slot(from: at(0, 0.5, 0.5), to: at(1, 0.45, 0.5), on: tile), Slot(column: 0, width: 6, of: 12, screen: 1), "it comes in by the edge")
        XCTAssertEqual(desk.slot(from: at(1, 0.5, 0.5), to: at(0, 0.6, 0.5), on: tile), Slot(column: 3, width: 3, screen: 0))
        XCTAssertEqual(desk.slot(from: Point(0, 0), to: Point(0, 0), on: tile).screen, 0, "over the title, the nearest one")
    }

    func testTheArrowsGoFromLeftToRight() throws {
        let layout = try engine().layout
        XCTAssertEqual(layout.next(from: nil, by: 1)?.id, "vol")
        var order = ["vol"]
        while let next = layout.next(from: order.last, by: 1)?.id, next != "vol" { order.append(next) }
        XCTAssertEqual(order, ["vol", "a", "strip", "d", "b"])
        XCTAssertEqual(layout.next(from: "vol", by: -1)?.id, "b")
    }
}
