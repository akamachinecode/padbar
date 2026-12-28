import Foundation

/// A drawing made in one stroke, and what it runs.
public struct Shape: Equatable, Sendable {
    /// No square: drawn by hand it is too close to a circle.
    public enum Known: String, CaseIterable, Sendable {
        case circle, triangle, check, caret, z, l, up, down, left, right

        /// Corners of the drawing, in the order the finger goes, with y growing down.
        var corners: [Point] {
            switch self {
            case .circle: (0...32).map { step in
                let turn = Double(step) / 32 * 2 * .pi
                return Point(50 + 50 * sin(turn), 50 - 50 * cos(turn))
            }
            case .triangle: [Point(50, 0), Point(0, 90), Point(100, 90), Point(50, 0)]
            case .check: [Point(0, 55), Point(32, 90), Point(100, 0)]
            case .caret: [Point(0, 100), Point(45, 0), Point(90, 100)]
            case .z: [Point(0, 0), Point(90, 0), Point(0, 100), Point(90, 100)]
            case .l: [Point(0, 0), Point(0, 100), Point(70, 100)]
            case .up: [Point(0, 100), Point(0, 0)]
            case .down: [Point(0, 0), Point(0, 100)]
            case .left: [Point(100, 0), Point(0, 0)]
            case .right: [Point(0, 0), Point(100, 0)]
            }
        }
    }

    public enum Form: Equatable, Sendable {
        case known(Known)
        /// Samples drawn by the user, 0 to 100 on their longer side.
        case own(name: String, samples: [[Point]])
    }

    public var form: Form
    public var action: Action

    public init(_ form: Form, action: Action) { self.form = form; self.action = action }

    /// One of its drawings, to show it. 0 to 100.
    public var drawing: [Point] {
        switch form {
        case .known(let known): known.corners
        case .own(_, let samples): samples[0]
        }
    }

    fileprivate var samples: [[Point]] {
        switch form {
        case .known(let known): [known.corners]
        case .own(_, let samples): samples
        }
    }
}

/// Recognises a stroke by how far it is, point by point, from each shape. Size and place do not
/// matter; the direction does, except in closed shapes, which can start anywhere and turn either way.
public struct ShapeMatcher: Sendable {
    /// Mean distance per point, with the longer side as 1. Beyond this it is not a match.
    static let limit = 0.14
    /// How much closer the best shape has to be than the next one.
    static let margin = 0.03
    static let count = 48

    private let templates: [(index: Int, points: [Point])]

    public init(_ shapes: [Shape]) {
        templates = shapes.enumerated().flatMap { index, shape in
            shape.samples.flatMap(Self.variants).map { (index, $0) }
        }
    }

    /// Index of the shape drawn, or nil when it is not clearly one of them.
    public func match(_ stroke: [Point]) -> Int? {
        guard let points = Self.normalize(stroke) else { return nil }
        var best: [Int: Double] = [:]
        for template in templates {
            best[template.index] = min(best[template.index] ?? .infinity, Self.distance(points, template.points))
        }
        let ranking = best.sorted { $0.value < $1.value }
        guard let first = ranking.first, first.value <= Self.limit else { return nil }
        if ranking.count > 1, ranking[1].value - first.value < Self.margin { return nil }
        return first.key
    }

    /// The stroke in the scale it is saved in: 0 to 100, few points. Nil when it is too short.
    public static func sample(from stroke: [Point]) -> [Point]? {
        guard let points = normalize(stroke, count: 24) else { return nil }
        let left = points.map(\.x).min()!, top = points.map(\.y).min()!
        return points.map { Point(($0.x - left) * 100, ($0.y - top) * 100) }
    }

    private static func variants(of sample: [Point]) -> [[Point]] {
        guard let points = normalize(sample) else { return [] }
        let first = points[0], last = points[count - 1]
        guard length(first, last) < 0.25 else { return [points] }
        return [points, points.reversed()].flatMap { turn in
            stride(from: 0, to: count, by: count / 24).map { start in Array(turn[start...] + turn[..<start]) }
        }
    }

    /// Evenly spaced points, centred, with the longer side as 1.
    static func normalize(_ stroke: [Point], count: Int = count) -> [Point]? {
        let total = zip(stroke, stroke.dropFirst()).reduce(0) { $0 + length($1.0, $1.1) }
        guard total > 0 else { return nil }
        let gap = total / Double(count - 1)

        var points = [stroke[0]], previous = stroke[0], travelled = 0.0
        for next in stroke.dropFirst() {
            var step = length(previous, next)
            while step > 0, travelled + step >= gap, points.count < count {
                let t = (gap - travelled) / step
                previous = Point(previous.x + (next.x - previous.x) * t, previous.y + (next.y - previous.y) * t)
                points.append(previous)
                step = length(previous, next)
                travelled = 0
            }
            travelled += step
            previous = next
        }
        while points.count < count { points.append(stroke[stroke.count - 1]) }

        let xs = points.map(\.x), ys = points.map(\.y)
        let side = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!)
        guard side > 0 else { return nil }
        let centre = Point(xs.reduce(0, +) / Double(count), ys.reduce(0, +) / Double(count))
        return points.map { Point(($0.x - centre.x) / side, ($0.y - centre.y) / side) }
    }

    private static func distance(_ a: [Point], _ b: [Point]) -> Double {
        zip(a, b).reduce(0) { $0 + length($1.0, $1.1) } / Double(count)
    }

    private static func length(_ a: Point, _ b: Point) -> Double {
        let x = a.x - b.x, y = a.y - b.y
        return (x * x + y * y).squareRoot()
    }
}
