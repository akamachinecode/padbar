/// Part of a screen: some of its columns, at full height or only one half of it.
public struct Slot: Equatable, Sendable {
    public enum Rows: Equatable, Sendable { case all, top, bottom }

    /// Which screen of the desk.
    public let screen: Int
    public let column: Int
    public let width: Int
    public let columns: Int
    public let rows: Rows

    public init(column: Int, width: Int, of columns: Int = Desk.columns, rows: Rows = .all, screen: Int = 0) {
        self.column = column; self.width = width; self.columns = columns; self.rows = rows; self.screen = screen
    }

    /// Everything from one point to the other, both 0...1. A stroke that keeps near the top or the
    /// bottom takes that half; anywhere else, the full height, which is what is wanted most often.
    init(from a: Point, to b: Point, columns: Int, screen: Int = 0) {
        let left = min(Int(min(a.x, b.x) * Double(columns)), columns - 1)
        let right = min(Int(max(a.x, b.x) * Double(columns)), columns - 1)
        let rows: Rows = max(a.y, b.y) < Self.band ? .top : min(a.y, b.y) > 1 - Self.band ? .bottom : .all
        self.init(column: left, width: right - left + 1, of: columns, rows: rows, screen: screen)
    }

    private static let band = 0.36

    /// Within its screen, 0...1.
    public var frame: Rect {
        Rect(
            x: Double(column) / Double(columns), y: rows == .bottom ? 0.5 : 0,
            width: Double(width) / Double(columns), height: rows == .all ? 1 : 0.5
        )
    }

    /// The usual places from left to right.
    static func usual(columns: Int, screen: Int) -> [Slot] {
        let third = columns / 3, half = columns / 2
        var places = [(0, third), (0, half), (0, 2 * third), (third, third)]
        if columns % 4 == 0 { places.append((columns / 4, half)) }
        places += [(0, columns), (third, 2 * third), (half, half), (2 * third, third)]
        return places.map { Slot(column: $0.0, width: $0.1, of: columns, screen: screen) }
    }
}

/// The screens as they stand on the desk, to put a window on any of them.
public struct Desk: Equatable, Sendable {
    /// Both divide by two and by three. A very wide screen takes twice as many.
    public static let columns = 6
    public static func columns(aspect: Double) -> Int { aspect > 2 ? 12 : columns }

    /// In any units, growing to the right and downwards.
    public let screens: [Rect]
    public init(_ screens: [Rect]) { self.screens = screens }
    public static let single = Desk([Rect(x: 0, y: 0, width: 16, height: 10)])

    public func columns(of screen: Int) -> Int { Self.columns(aspect: screens[screen].width / screens[screen].height) }

    /// Where each screen goes on a tile of this size in millimetres, 0...1. One alone fills it, so
    /// that the finger has all the room; several keep their shape and leave the title above.
    public func frames(on tile: PadSize) -> [Rect] {
        guard screens.count > 1 else { return [Rect(x: 0, y: 0, width: 1, height: 1)] }
        let left = screens.map(\.x).min()!, top = screens.map(\.y).min()!
        let width = screens.map { $0.x + $0.width }.max()! - left, height = screens.map { $0.y + $0.height }.max()! - top
        let margin = 3.0, title = tile.height > 20 ? 6.0 : 0
        let room = PadSize(width: tile.width - 2 * margin, height: tile.height - 2 * margin - title)
        let scale = min(room.width / width, room.height / height)
        let x = (tile.width - width * scale) / 2, y = margin + title + (room.height - height * scale) / 2
        return screens.map {
            Rect(
                x: (x + ($0.x - left) * scale) / tile.width, y: (y + ($0.y - top) * scale) / tile.height,
                width: $0.width * scale / tile.width, height: $0.height * scale / tile.height
            )
        }
    }

    /// What a stroke over the tile covers, on the screen where it is now: one that comes from
    /// another screen counts from the edge it came in by.
    public func slot(from a: Point, to b: Point, on tile: PadSize) -> Slot {
        let frames = frames(on: tile)
        func distance(_ frame: Rect) -> Double {
            let inside = frame.within(b)
            let x = (frame.x + inside.x * frame.width - b.x) * tile.width, y = (frame.y + inside.y * frame.height - b.y) * tile.height
            return x * x + y * y
        }
        let screen = frames.indices.min { distance(frames[$0]) < distance(frames[$1]) }!
        return Slot(from: frames[screen].within(a), to: frames[screen].within(b), columns: columns(of: screen), screen: screen)
    }

    /// The usual places of every screen, one after the other, for the wheel and the arrow keys.
    public var usual: [Slot] { screens.indices.flatMap { Slot.usual(columns: columns(of: $0), screen: $0) } }

    /// The one of `usual` most like a window that is there now, 0...1 of its screen.
    public func nearest(to frame: Rect, on screen: Int) -> Int {
        let all = usual
        func distance(_ slot: Slot) -> Double {
            abs(slot.frame.x - frame.x) + abs(slot.frame.x + slot.frame.width - frame.x - frame.width) + (slot.screen == screen ? 0 : 10)
        }
        return all.indices.min { distance(all[$0]) < distance(all[$1]) }!
    }
}
