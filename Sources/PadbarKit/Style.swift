import PadCore
import SwiftUI

extension Control {
    /// Its colour, or nil when it goes without one.
    var tint: Color? { Color(system: color) }
}

extension Color {
    init?(system name: String) {
        switch name {
        case "red": self = .red
        case "orange": self = .orange
        case "yellow": self = .yellow
        case "green": self = .green
        case "mint": self = .mint
        case "teal": self = .teal
        case "cyan": self = .cyan
        case "blue": self = .blue
        case "indigo": self = .indigo
        case "purple": self = .purple
        case "pink": self = .pink
        case "brown": self = .brown
        case "gray": self = .gray
        default: return nil
        }
    }
}

struct Symbol: View {
    let name: String
    let size: Double
    var weight = Font.Weight.medium
    init(_ name: String, _ size: Double, _ weight: Font.Weight = .medium) { self.name = name; self.size = size; self.weight = weight }

    var body: some View {
        if !name.isEmpty { Image(systemName: name).font(.system(size: size, weight: weight)) }
    }

    /// "mic.fill" → "mic.slash.fill", when that symbol exists.
    static func slashed(_ name: String) -> String {
        guard !name.contains("slash") else { return name }
        let slashed = name.hasSuffix(".fill") ? name.dropLast(5) + ".slash.fill" : name + ".slash"
        return exists(String(slashed)) ? String(slashed) : name
    }

    static func exists(_ name: String) -> Bool {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    }
}

/// A drawing scaled to fit, as big as its frame allows.
struct Stroke: SwiftUI.Shape {
    let points: [Point]

    func path(in rect: CGRect) -> Path {
        guard let first = points.first else { return Path() }
        var low = first, high = first
        for p in points {
            low = Point(min(low.x, p.x), min(low.y, p.y))
            high = Point(max(high.x, p.x), max(high.y, p.y))
        }
        let side = max(high.x - low.x, high.y - low.y, 0.001), scale = min(rect.width, rect.height) / side
        let dx = rect.midX - (low.x + high.x) / 2 * scale, dy = rect.midY - (low.y + high.y) / 2 * scale
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.x * scale + dx, y: $0.y * scale + dy) })
        return path
    }
}
