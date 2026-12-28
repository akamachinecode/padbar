import XCTest
@testable import PadCore

final class ShapeTests: XCTestCase {
    private let known = Shape.Known.allCases
    private var matcher: ShapeMatcher { ShapeMatcher(known.map { Shape(.known($0), action: .open("x")) }) }

    /// The shape as a hand would draw it: stretched, tilted, shaky and anywhere on the pad.
    private func hand(_ corners: [Point], seed: Int, wobble: Double = 2.5, tilt: Double = 0.12) -> [Point] {
        var random = Seeded(state: UInt64(seed) &* 7919 &+ 13)
        func about(_ range: Double) -> Double { Double.random(in: -range...range, using: &random) }
        let wide = 1 + about(0.18), angle = about(tilt), scale = 0.15 + abs(about(0.4)), x0 = about(50), y0 = about(50)
        var out: [Point] = []
        for (a, b) in zip(corners, corners.dropFirst()) {
            for step in 0..<12 {
                let t = Double(step) / 12
                let x = (a.x + (b.x - a.x) * t) * wide + about(wobble), y = a.y + (b.y - a.y) * t + about(wobble)
                out.append(Point((x * cos(angle) - y * sin(angle)) * scale + x0, (x * sin(angle) + y * cos(angle)) * scale + y0))
            }
        }
        return out
    }

    func testRecognisesHandDrawnShapes() {
        for (index, shape) in known.enumerated() {
            let hits = (0..<100).filter { matcher.match(hand(shape.corners, seed: $0)) == index }.count
            XCTAssertGreaterThanOrEqual(hits, 95, "\(shape): \(hits) of 100")
        }
    }

    func testNeverMistakesOneForAnother() {
        for (index, shape) in known.enumerated() {
            for seed in 0..<100 {
                if let match = matcher.match(hand(shape.corners, seed: seed)) {
                    XCTAssertEqual(match, index, "\(shape) read as \(known[match])")
                }
            }
        }
    }

    func testClosedShapesStartAnywhereAndTurnEitherWay() {
        let circle = Shape.Known.circle.corners
        for start in stride(from: 0, to: 32, by: 5) {
            let turned = Array(circle[start..<32] + circle[..<start])
            XCTAssertEqual(matcher.match(hand(turned, seed: start)), 0)
            XCTAssertEqual(matcher.match(hand(turned.reversed(), seed: start)), 0)
        }
    }

    func testScribblesMatchNothing() {
        let zigzag = (0..<10).map { Point(Double($0) * 10, $0 % 2 == 0 ? 0 : 100) }
        XCTAssertNil(matcher.match(zigzag))
        let spring = (0..<120).map { Point(Double($0) + 20 * cos(Double($0) / 3), 20 * sin(Double($0) / 3)) }
        XCTAssertNil(matcher.match(spring))
        XCTAssertNil(matcher.match([Point(1, 1)]))
        XCTAssertNil(matcher.match([]))
    }

    func testOwnShapes() throws {
        let wave = [Point(0, 50), Point(25, 0), Point(50, 50), Point(75, 100), Point(100, 50)]
        let sample = try XCTUnwrap(ShapeMatcher.sample(from: hand(wave, seed: 1)))
        XCTAssertLessThanOrEqual(sample.count, 24)
        let all = ShapeMatcher(known.map { Shape(.known($0), action: .open("x")) } + [Shape(.own(name: "Ola", samples: [sample]), action: .open("y"))])
        let hits = (2..<52).filter { all.match(hand(wave, seed: $0)) == known.count }.count
        XCTAssertGreaterThanOrEqual(hits, 45, "\(hits) of 50")
    }
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 { // SplitMix64
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
