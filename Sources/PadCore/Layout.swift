/// A grid with its controls, ready to use: each cell is a rectangle of the trackpad.
public struct Layout: Equatable, Sendable {
    public struct Cell: Equatable, Sendable, Identifiable {
        public let id: String
        public let frame: Rect
        public let control: Control
        /// The buttons of a song: the module they are drawn in, which is another cell.
        public var owner: String?
        /// The module as it is drawn, when `frame` is only the part of it that slides.
        public var module: Rect?
    }

    public let cells: [Cell]

    public init(grid: Grid, controls: [String: Control]) throws {
        cells = try grid.items.flatMap { item in
            guard let control = controls[item.id] else { throw ConfigError(tr("layout: “\(item.id)” is not in controls")) }
            let frame = grid.frame(of: item.area)
            guard control.kind == .slider(.track), let parts = SongParts(in: frame) else { return [Cell(id: item.id, frame: frame, control: control)] }
            return [Cell(id: item.id, frame: parts.song, control: control, module: frame)] + parts.buttons.map {
                Cell(id: "\(item.id)/\($0.key.rawValue)", frame: $0.frame, control: Control(kind: .button(.media($0.key)), label: ""), owner: item.id)
            }
        }
    }

    public subscript(id: String) -> Cell? { cells.first { $0.id == id } }

    public func cell(at point: Point) -> Cell? { cells.first { $0.frame.contains(point) } }

    /// The next control from left to right, for the arrow keys: within a column, downwards. It goes
    /// round, so the sliders at both ends of the pad are one step apart.
    public func next(from id: String?, by step: Int) -> Cell? {
        let order = cells.filter { $0.owner == nil }.sorted { ($0.frame.x, $0.frame.y) < ($1.frame.x, $1.frame.y) }
            // The buttons of a song come right after it.
            .flatMap { cell in [cell] + cells.filter { $0.owner == cell.id } }
        guard !order.isEmpty else { return nil }
        guard let now = order.firstIndex(where: { $0.id == id }) else { return step > 0 ? order.first : order.last }
        return order[((now + step) % order.count + order.count) % order.count]
    }

    /// Controls slide along their longer side.
    public static func isVertical(_ frame: Rect, on pad: PadSize) -> Bool {
        frame.height * pad.height > frame.width * pad.width
    }
}

/// A song has its buttons in the same module, when they fit: below it, or at its right if it is low.
public struct SongParts: Equatable, Sendable {
    public struct Button: Equatable, Sendable {
        public let key: Action.MediaKey
        public let frame: Rect
    }

    public let song: Rect
    public let buttons: [Button]
    public let isTall: Bool

    /// `frame` in parts of the pad, whose sides are about 8 to 5.
    public init?(in frame: Rect) {
        guard frame.width >= 0.45, frame.width * 1.5 > frame.height else { return nil }
        isTall = frame.height > 0.31
        let area: Rect
        if isTall {
            song = Rect(x: frame.x, y: frame.y, width: frame.width, height: frame.height * 0.58)
            area = Rect(x: frame.x + frame.width * 0.14, y: frame.y + frame.height * 0.58, width: frame.width * 0.72, height: frame.height * 0.42)
        } else {
            song = Rect(x: frame.x, y: frame.y, width: frame.width * 0.61, height: frame.height)
            area = Rect(x: frame.x + frame.width * 0.61, y: frame.y, width: frame.width * 0.37, height: frame.height)
        }
        buttons = [Action.MediaKey.previous, .playPause, .next].enumerated().map { index, key in
            Button(key: key, frame: Rect(x: area.x + area.width / 3 * Double(index), y: area.y, width: area.width / 3, height: area.height))
        }
    }
}

extension Grid {
    public func frame(of area: Area) -> Rect {
        Rect(
            x: Double(area.column) / Double(columns), y: Double(area.row) / Double(rows),
            width: Double(area.width) / Double(columns), height: Double(area.height) / Double(rows)
        )
    }
}
