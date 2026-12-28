/// A point on the trackpad: 0...1 on both axes, origin at the top left (as seen by the user).
public struct Point: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

public struct Rect: Equatable, Sendable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    /// What is left of it within 0...1.
    public var clipped: Rect {
        let left = min(max(x, 0), 1), top = min(max(y, 0), 1)
        return Rect(x: left, y: top, width: min(max(x + width, left), 1) - left, height: min(max(y + height, top), 1) - top)
    }

    public var center: Point { Point(x + width / 2, y + height / 2) }

    /// Where a point of the pad is within this rectangle, 0...1.
    public func within(_ p: Point) -> Point {
        Point(min(max((p.x - x) / width, 0), 1), min(max((p.y - y) / height, 0), 1))
    }

    /// This one, 0...1 of another that holds it.
    public func part(of whole: Rect) -> Rect {
        Rect(x: (x - whole.x) / whole.width, y: (y - whole.y) / whole.height, width: width / whole.width, height: height / whole.height)
    }

    public func contains(_ p: Point, marginX: Double = 0, marginY: Double = 0) -> Bool {
        p.x >= x - marginX && p.x <= x + width + marginX
            && p.y >= y - marginY && p.y <= y + height + marginY
    }
}

/// Physical size of the trackpad, in millimetres.
public struct PadSize: Equatable, Sendable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }

    /// 14" MacBook Pro, used when the device does not report its size.
    public static let fallback = PadSize(width: 130, height: 81)
}
