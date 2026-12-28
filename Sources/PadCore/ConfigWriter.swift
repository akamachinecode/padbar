import Foundation

extension Config {
    /// The file as the editor writes it: always in the same order and one control per line, so a
    /// change shows up in git as the lines it touches.
    public var json: String {
        var root: [(String, JSON)] = [
            ("hold", .string(hold.text)),
            ("holdDelay", .number(holdDelay)),
            ("latch", .bool(latch)),
            ("haptics", .number(haptics)),
            ("view", .string(view.rawValue)),
            ("width", .number(width)),
        ]
        root += Self.body(of: general)
        if pages.count > 1 {
            root.append(("pages", .lines(pages.dropFirst().map { page in
                var entry: [(String, JSON)] = [("name", .string(page.name))]
                if !page.apps.isEmpty { entry.append(("apps", .list(page.apps.map(JSON.string)))) }
                return .object(entry + Self.body(of: page), expanded: true)
            })))
        }
        return JSON.object(root, expanded: true).text() + "\n"
    }

    private static func body(of page: Page) -> [(String, JSON)] {
        // In the order they appear on the pad; the ones not in use go last.
        let placed = page.grid.items.sorted { ($0.area.row, $0.area.column) < ($1.area.row, $1.area.column) }.map(\.id)
        let ids = placed.filter { page.controls[$0] != nil } + page.controls.keys.filter { !placed.contains($0) }.sorted()
        var body: [(String, JSON)] = [("layout", .lines(page.grid.text.map(JSON.string)))]
        if !ids.isEmpty || page.apps.isEmpty {
            body.append(("controls", .object(ids.map { ($0, page.controls[$0]!.entry(id: $0)) }, expanded: true)))
        }
        return body
    }
}

extension Control {
    fileprivate func entry(id: String) -> JSON {
        var entry: [(String, JSON)] = []
        switch kind {
        case .slider(.shell(let get, let set)):
            entry.append(("slider", .object([("get", .string(get)), ("set", .string(set))])))
        case .slider(let target):
            entry.append(("slider", .string(SliderTarget.names.first { $0.1 == target }!.0)))
        case .button(let action):
            entry.append(("button", action.entry))
        case .steps(let back, let forward):
            entry.append(("steps", .object([("back", back.entry), ("forward", forward.entry)])))
        case .choose(let choice):
            entry.append(("choose", .string(choice.rawValue)))
        case .window:
            entry.append(("place", .string("window")))
        case .draw(let shapes):
            entry.append(("draw", .lines(shapes.map(\.entry))))
        }
        if closes { entry.append(("closes", .bool(true))) }
        if every != Self.defaultEvery { entry.append(("every", .number(every))) }
        if label != id { entry.append(("label", .string(label))) }
        if !icon.isEmpty { entry.append(("icon", .string(icon))) }
        if !color.isEmpty { entry.append(("color", .string(color))) }
        return .object(entry)
    }
}

extension Shape {
    fileprivate var entry: JSON {
        switch form {
        case .known(let known): .object([("shape", .string(known.rawValue)), ("do", action.entry)])
        case .own(let name, let samples):
            .object([
                ("name", .string(name)),
                ("samples", .list(samples.map { .list($0.flatMap { [.number($0.x.rounded()), .number($0.y.rounded())] }) })),
                ("do", action.entry),
            ])
        }
    }
}

extension Action {
    fileprivate var entry: JSON {
        switch self {
        case .keys(let combo): .object([("keys", .string(combo.text))])
        case .media(let key): .object([("media", .string(key.rawValue))])
        case .toggle(let toggle): .object([("toggle", .string(toggle.rawValue))])
        case .system(let action): .object([("system", .string(action.rawValue))])
        case .open(let target): .object([("open", .string(target))])
        case .shell(let command): .object([("shell", .string(command))])
        case .type(let text): .object([("type", .string(text))])
        case .shortcut(let name): .object([("shortcut", .string(name))])
        case .page(let name): .object([("page", .string(name))])
        }
    }
}

/// JSON that keeps its order. `expanded` and `lines` put one element per line; the rest stays inline.
private indirect enum JSON {
    case string(String), number(Double), bool(Bool)
    case list([JSON]), lines([JSON])
    case object([(String, JSON)], expanded: Bool = false)

    func text(_ indent: String = "") -> String {
        let inner = indent + "  "
        func block(_ open: String, _ parts: [String], _ close: String) -> String {
            parts.isEmpty ? open + close : "\(open)\n\(parts.map { inner + $0 }.joined(separator: ",\n"))\n\(indent)\(close)"
        }
        switch self {
        case .string(let value): return Self.quote(value)
        case .bool(let value): return value ? "true" : "false"
        case .number(let value):
            let rounded = (value * 1000).rounded() / 1000
            return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
        case .list(let values): return "[\(values.map { $0.text(inner) }.joined(separator: ", "))]"
        case .lines(let values): return block("[", values.map { $0.text(inner) }, "]")
        case .object(let entries, let expanded):
            let parts = entries.map { "\(Self.quote($0.0)): \($0.1.text(expanded ? inner : indent))" }
            if expanded { return block("{", parts, "}") }
            return parts.isEmpty ? "{}" : "{ \(parts.joined(separator: ", ")) }"
        }
    }

    private static func quote(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\t": out += "\\t"
            case "\r": out += "\\r"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }
}
