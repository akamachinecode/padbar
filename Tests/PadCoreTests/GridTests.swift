import XCTest
@testable import PadCore

final class GridTests: XCTestCase {
    private func grid(_ rows: String...) throws -> Grid { try Grid(rows) }

    /// The text without the padding, easier to compare.
    private func plain(_ grid: Grid) -> [String] {
        grid.text.map { $0.split(separator: " ").joined(separator: " ") }
    }

    func testTextRoundTrip() throws {
        let text = ["brightness  a       b  volume", "brightness  strips  .  volume"]
        let grid = try Grid(text)
        XCTAssertEqual(grid.text, text)
        XCTAssertEqual(grid["brightness"], .init(column: 0, row: 0, width: 1, height: 2))
        XCTAssertEqual(grid.emptyCells, [.init(column: 2, row: 1)])
    }

    func testMoveToEmptyCellsKeepsTheSize() throws {
        var g = try grid("a a . .", ". . . .")
        XCTAssertTrue(g.move("a", grabbedAt: (1, 0), to: (3, 1)))
        XCTAssertEqual(plain(g), [". . . .", ". . a a"])
        XCTAssertTrue(g.move("a", grabbedAt: (0, 0), to: (3, 0)), "stays inside the grid")
        XCTAssertEqual(plain(g), [". . a a", ". . . ."])
    }

    func testMoveOverAnotherSwapsThem() throws {
        var g = try grid("a a b", "c d b")
        XCTAssertTrue(g.move("a", grabbedAt: (0, 0), to: (2, 1)))
        XCTAssertEqual(plain(g), ["b b a", "c d a"])
    }

    func testMoveShrinksToFitTheGap() throws {
        var g = try grid("a a a", "b . .")
        XCTAssertTrue(g.move("a", grabbedAt: (0, 0), to: (1, 1)))
        XCTAssertEqual(plain(g), [". . .", "b a a"])
    }

    func testResizePushesNeighboursButKeepsThem() throws {
        var g = try grid("a b b", "a c d")
        XCTAssertFalse(g.resize("a", to: .init(column: 0, row: 0, width: 2, height: 2)))
        XCTAssertEqual(plain(g), ["a b b", "a c d"], "c has nowhere to go, so a stays as it is")
        g.remove("c")
        XCTAssertTrue(g.resize("a", to: .init(column: 0, row: 0, width: 2, height: 2)))
        XCTAssertEqual(plain(g), ["a a b", "a a d"])

        var free = try grid("a . .", ". . .")
        XCTAssertTrue(free.resize("a", to: .init(column: 0, row: 0, width: 9, height: 2)))
        XCTAssertEqual(plain(free), ["a a a", "a a a"])
        XCTAssertTrue(free.resize("a", to: .init(column: 2, row: 1, width: 1, height: 1)))
        XCTAssertEqual(plain(free), [". . .", ". . a"])
    }

    func testResizeTakesRoomFromTheLeft() throws {
        var g = try grid("t t t v", "t t t v")
        XCTAssertTrue(g.resize("v", to: .init(column: 2, row: 0, width: 2, height: 2)))
        XCTAssertEqual(plain(g), ["t t v v", "t t v v"])
    }

    func testInsertAndRemove() throws {
        var g = try grid("a . .", "a b .")
        XCTAssertFalse(g.insert("x", column: 0, row: 0))
        XCTAssertTrue(g.insert("x", column: 1, row: 0, width: 2, height: 2))
        XCTAssertEqual(plain(g), ["a x x", "a b ."])
        XCTAssertFalse(g.insert("x", column: 2, row: 1), "names are unique")
        g.remove("a")
        XCTAssertEqual(plain(g), [". x x", ". b ."])
    }

    func testColumnsAndRows() throws {
        var g = try grid("a a", "b c")
        XCTAssertFalse(g.canRemoveColumn, "c would disappear")
        g.removeColumn()
        XCTAssertEqual(g.columns, 2)
        g.addColumn(); g.addRow()
        XCTAssertEqual(plain(g), ["a a .", "b c .", ". . ."])
        g.removeRow(); g.removeColumn()
        g.remove("c")
        XCTAssertTrue(g.canRemoveColumn)
        g.removeColumn()
        XCTAssertEqual(plain(g), ["a", "b"])
    }

    /// Whatever is done to it, a grid can always be written and read back.
    func testRandomEditsStayValid() throws {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<40 {
            var g = try grid("a b c d", "a e e d", "f f g .")
            for _ in 0..<60 {
                let id = g.items.randomElement(using: &random)!.id
                let c = Int.random(in: -1...g.columns, using: &random), r = Int.random(in: -1...g.rows, using: &random)
                switch Int.random(in: 0..<6, using: &random) {
                case 0, 1: g.move(id, grabbedAt: (0, 0), to: (c, r))
                case 2, 3: g.resize(id, to: .init(column: c, row: r, width: Int.random(in: 1...4), height: Int.random(in: 1...3)))
                case 4: Bool.random() ? g.addColumn() : g.addRow()
                default: Bool.random() ? g.removeColumn() : g.removeRow()
                }
                XCTAssertEqual(g.items.count, 7)
                let back = try Grid(g.text)
                XCTAssertEqual(Set(back.items.map(\.id)), Set(g.items.map(\.id)))
                for item in g.items { XCTAssertEqual(back[item.id], item.area) }
            }
        }
    }

    /// A song brings its buttons, below it or beside it, and the arrows find them after it.
    func testTheButtonsOfASong() throws {
        func layout(_ rows: String) throws -> Layout {
            let config = try Config(json: Data(#"{ layout: [\#(rows)], controls: { s: { slider: "track" }, a: { slider: "mic" }, b: { slider: "volume" } } }"#.utf8))
            return try config.layout(of: config.general)
        }
        let parts = ["s/previous", "s/playPause", "s/next"]
        for rows in [#""a s s s s b", "a s s s s b", "a . . . . b""#, #""a s s s s b", "a . . . . b", "a . . . . b", "a . . . . b""#] {
            let song = try layout(rows), all = try XCTUnwrap(song["s"]?.module)
            XCTAssertEqual(song.cells.filter { $0.owner == "s" }.map(\.id), parts)
            var order = ["a"]
            for _ in 0..<5 { order.append(try XCTUnwrap(song.next(from: order.last, by: 1)?.id)) }
            XCTAssertEqual(order, ["a", "s"] + parts + ["b"])
            for cell in song.cells where cell.id.hasPrefix("s") {
                XCTAssertEqual(song.cell(at: cell.frame.center)?.id, cell.id)
                XCTAssertTrue(all.contains(Point(cell.frame.x, cell.frame.y)))
                XCTAssertTrue(all.contains(Point(cell.frame.x + cell.frame.width, cell.frame.y + cell.frame.height), marginX: 1e-9, marginY: 1e-9))
            }
        }
        XCTAssertNil(try layout(#""a s b""#)["s"]?.module, "it does not fit")
    }
}
