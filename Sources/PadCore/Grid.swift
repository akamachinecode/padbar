/// Where each control sits: a grid of cells, each control filling a rectangle of them.
///
/// On disk it is text, one string per row and one word per cell; "." is an empty cell.
public struct Grid: Equatable, Sendable {
    public struct Area: Equatable, Hashable, Sendable {
        public var column: Int, row: Int, width: Int, height: Int
        public init(column: Int, row: Int, width: Int = 1, height: Int = 1) {
            self.column = column; self.row = row; self.width = width; self.height = height
        }

        var right: Int { column + width }
        var bottom: Int { row + height }
        var cells: Int { width * height }

        public func contains(column c: Int, row r: Int) -> Bool { c >= column && c < right && r >= row && r < bottom }
        func overlaps(_ other: Area) -> Bool {
            column < other.right && other.column < right && row < other.bottom && other.row < bottom
        }
    }

    public struct Item: Equatable, Sendable, Identifiable {
        public let id: String
        public var area: Area
    }

    public static let columnLimits = 1...12
    public static let rowLimits = 1...8

    public private(set) var columns: Int
    public private(set) var rows: Int
    public private(set) var items: [Item]

    public init(columns: Int, rows: Int) {
        self.columns = columns; self.rows = rows; items = []
    }

    public init(_ text: [String]) throws {
        let grid = text.map { $0.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init) }
        guard let columns = grid.first?.count, columns > 0 else { throw ConfigError(tr("layout: it is empty")) }
        guard Self.columnLimits.contains(columns), Self.rowLimits.contains(grid.count) else {
            throw ConfigError(tr("layout: there is room for \(Self.columnLimits.upperBound) columns and \(Self.rowLimits.upperBound) rows"))
        }
        for (index, row) in grid.enumerated() where row.count != columns {
            throw ConfigError(tr("layout: row \(index + 1) has \(row.count) cells and the first one \(columns)"))
        }

        var bounds: [String: (left: Int, top: Int, right: Int, bottom: Int, count: Int)] = [:]
        var order: [String] = []
        for (r, row) in grid.enumerated() {
            for (c, name) in row.enumerated() where name != "." {
                if let b = bounds[name] {
                    bounds[name] = (min(b.left, c), min(b.top, r), max(b.right, c), max(b.bottom, r), b.count + 1)
                } else {
                    bounds[name] = (c, r, c, r, 1)
                    order.append(name)
                }
            }
        }
        items = try order.map { name in
            let b = bounds[name]!
            let area = Area(column: b.left, row: b.top, width: b.right - b.left + 1, height: b.bottom - b.top + 1)
            guard b.count == area.cells else { throw ConfigError(tr("layout: “\(name)” has to form a rectangle")) }
            return Item(id: name, area: area)
        }
        self.columns = columns
        rows = grid.count
    }

    /// The same text it is read from, with the columns lined up.
    public var text: [String] {
        let names = (0..<rows).map { r in (0..<columns).map { c in item(atColumn: c, row: r)?.id ?? "." } }
        let widths = (0..<columns).map { c in names.map { $0[c].count }.max() ?? 1 }
        return names.map { row in
            var line = ""
            for (c, name) in row.enumerated() {
                line += name
                if c < columns - 1 { line += String(repeating: " ", count: widths[c] - name.count + 2) }
            }
            return line
        }
    }

    // MARK: - Reading

    public subscript(id: String) -> Area? { items.first { $0.id == id }?.area }

    public func item(atColumn column: Int, row: Int) -> Item? {
        items.first { $0.area.contains(column: column, row: row) }
    }

    public var emptyCells: [Area] {
        (0..<rows).flatMap { r in
            (0..<columns).compactMap { c in item(atColumn: c, row: r) == nil ? Area(column: c, row: r) : nil }
        }
    }

    private func fits(_ area: Area) -> Bool {
        area.column >= 0 && area.row >= 0 && area.width > 0 && area.height > 0
            && area.right <= columns && area.bottom <= rows
    }

    private func isFree(_ area: Area, ignoring id: String? = nil) -> Bool {
        fits(area) && !items.contains { $0.id != id && $0.area.overlaps(area) }
    }

    /// The biggest free rectangle with its top left corner here, no larger than asked.
    private func free(atColumn column: Int, row: Int, width: Int, height: Int, ignoring id: String? = nil) -> Area? {
        var best: Area?
        for w in 1...max(width, 1) {
            for h in 1...max(height, 1) {
                let area = Area(column: column, row: row, width: w, height: h)
                if isFree(area, ignoring: id), area.cells > (best?.cells ?? 0) { best = area }
            }
        }
        return best
    }

    // MARK: - Editing

    /// Adds a control where the cell is empty, shrinking it if the size asked for does not fit.
    @discardableResult
    public mutating func insert(_ id: String, column: Int, row: Int, width: Int = 1, height: Int = 1) -> Bool {
        guard self[id] == nil, let area = free(atColumn: column, row: row, width: width, height: height) else { return false }
        items.append(Item(id: id, area: area))
        return true
    }

    public mutating func remove(_ id: String) { items.removeAll { $0.id == id } }

    /// Moves a control so that the cell it was grabbed by lands on the one under the finger. Over
    /// another control, the two change places.
    @discardableResult
    public mutating func move(_ id: String, grabbedAt grab: (column: Int, row: Int), to target: (column: Int, row: Int)) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        let old = items[index].area
        var new = old
        new.column = min(max(target.column - grab.column, 0), columns - old.width)
        new.row = min(max(target.row - grab.row, 0), rows - old.height)
        guard new != old else { return false }

        if isFree(new, ignoring: id) {
            items[index].area = new
            return true
        }
        guard target.column >= 0, target.column < columns, target.row >= 0, target.row < rows else { return false }
        if let other = items.firstIndex(where: { $0.id != id && $0.area.contains(column: target.column, row: target.row) }) {
            items[index].area = items[other].area
            items[other].area = old
            return true
        }
        guard let area = free(atColumn: target.column, row: target.row, width: old.width, height: old.height, ignoring: id),
              area != old else { return false }
        items[index].area = area
        return true
    }

    /// Changes the size of a control. The neighbours in the way get smaller, but none disappears: the
    /// result is the closest size that leaves everyone at least a cell.
    @discardableResult
    public mutating func resize(_ id: String, to wanted: Area) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        let old = items[index].area
        func between(_ a: Int, _ b: Int) -> ClosedRange<Int> { min(a, b)...max(a, b) }

        var best: (distance: Int, items: [Item])?
        for left in between(old.column, max(wanted.column, 0)) {
            for right in between(old.right, min(wanted.right, columns)) where right > left {
                for top in between(old.row, max(wanted.row, 0)) {
                    for bottom in between(old.bottom, min(wanted.bottom, rows)) where bottom > top {
                        let area = Area(column: left, row: top, width: right - left, height: bottom - top)
                        let distance = abs(left - wanted.column) + abs(right - wanted.right)
                            + abs(top - wanted.row) + abs(bottom - wanted.bottom)
                        if let best, best.distance <= distance { continue }
                        if let items = making(room: area, for: index) { best = (distance, items) }
                    }
                }
            }
        }
        guard let best, best.items != items else { return false }
        items = best.items
        return true
    }

    private func making(room area: Area, for index: Int) -> [Item]? {
        guard fits(area) else { return nil }
        var result = items
        result[index].area = area
        for other in items.indices where other != index && items[other].area.overlaps(area) {
            guard let rest = Self.trim(items[other].area, by: area) else { return nil }
            result[other].area = rest
        }
        return result
    }

    /// The biggest part of a rectangle outside another one.
    private static func trim(_ area: Area, by cut: Area) -> Area? {
        var parts: [Area] = []
        if cut.column > area.column {
            parts.append(Area(column: area.column, row: area.row, width: cut.column - area.column, height: area.height))
        }
        if cut.right < area.right {
            parts.append(Area(column: cut.right, row: area.row, width: area.right - cut.right, height: area.height))
        }
        if cut.row > area.row {
            parts.append(Area(column: area.column, row: area.row, width: area.width, height: cut.row - area.row))
        }
        if cut.bottom < area.bottom {
            parts.append(Area(column: area.column, row: cut.bottom, width: area.width, height: area.bottom - cut.bottom))
        }
        return parts.max { $0.cells < $1.cells }
    }

    public var canAddColumn: Bool { columns < Self.columnLimits.upperBound }
    public var canAddRow: Bool { rows < Self.rowLimits.upperBound }
    /// Only when no control would disappear with it.
    public var canRemoveColumn: Bool { columns > 1 && !items.contains { $0.area.column == columns - 1 } }
    public var canRemoveRow: Bool { rows > 1 && !items.contains { $0.area.row == rows - 1 } }

    public mutating func addColumn() { if canAddColumn { columns += 1 } }
    public mutating func addRow() { if canAddRow { rows += 1 } }

    public mutating func removeColumn() {
        guard canRemoveColumn else { return }
        columns -= 1
        for index in items.indices where items[index].area.right > columns { items[index].area.width -= 1 }
    }

    public mutating func removeRow() {
        guard canRemoveRow else { return }
        rows -= 1
        for index in items.indices where items[index].area.bottom > rows { items[index].area.height -= 1 }
    }
}
