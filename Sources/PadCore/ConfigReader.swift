import Foundation

extension Config {
    /// Reads the file. JSON5 is accepted, so it can be edited by hand with comments.
    public init(json data: Data) throws {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        do {
            self = try decoder.decode(File.self, from: data).config
            try validate()
        } catch let error as ConfigError {
            throw error
        } catch let error as DecodingError {
            throw ConfigError(Self.explain(error))
        }
    }

    private static func explain(_ error: DecodingError) -> String {
        func place(_ context: DecodingError.Context) -> String {
            context.codingPath.map(\.stringValue).joined(separator: ".")
        }
        switch error {
        case .typeMismatch(let type, let c), .valueNotFound(let type, let c):
            return tr("\(place(c)): expected \(String(describing: type))")
        case .keyNotFound(let key, let c):
            return tr("\(place(c)): “\(key.stringValue)” is missing")
        case .dataCorrupted(let c):
            let detail = (c.underlyingError as NSError?)?.userInfo["NSDebugDescription"] as? String
            return tr("the file is not valid JSON: \(detail ?? c.debugDescription)")
        @unknown default:
            return "\(error)"
        }
    }
}

private struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

/// A misspelled option would otherwise be ignored in silence.
private func rejectUnknownKeys(_ decoder: Decoder, known: [String], at place: String) throws {
    let keys = try decoder.container(keyedBy: AnyKey.self).allKeys.map(\.stringValue)
    if let unknown = keys.sorted().first(where: { !known.contains($0) }) {
        let options = known.joined(separator: ", ")
        throw ConfigError(tr("\(place): there is no option “\(unknown)”. There are: \(options)"))
    }
}

private func choice<T: RawRepresentable & CaseIterable>(_ text: String, _ place: String) throws -> T where T.RawValue == String {
    if let value = T(rawValue: text) { return value }
    let options = T.allCases.map(\.rawValue).joined(separator: ", ")
    throw ConfigError(tr("\(place): there is no “\(text)”. There are: \(options)"))
}

private func clamp(_ value: Double, _ limits: ClosedRange<Double>) -> Double { min(max(value, limits.lowerBound), limits.upperBound) }

private func colour(_ text: String, _ place: String) throws -> String {
    guard Control.colours.contains(text) else {
        let options = Control.colours.joined(separator: ", ")
        throw ConfigError(tr("\(place): “\(text)” is not a colour. There are: \(options)"))
    }
    return text
}

private struct File: Decodable {
    let config: Config

    enum CodingKeys: String, CodingKey, CaseIterable {
        case hold, holdDelay, latch, haptics, view, width, layout, controls, pages
    }

    init(from decoder: Decoder) throws {
        try rejectUnknownKeys(decoder, known: CodingKeys.allCases.map(\.rawValue), at: "config")
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var config = Config(
            hold: try HoldKeys(try c.decodeIfPresent(String.self, forKey: .hold) ?? "rightCmd"),
            general: Page(
                name: Config.generalName,
                grid: try Grid(try c.decode([String].self, forKey: .layout)),
                controls: try c.decode([String: ControlEntry].self, forKey: .controls).mapValues(\.control)
            )
        )
        if let value = try c.decodeIfPresent(Double.self, forKey: .holdDelay) { config.holdDelay = clamp(value, Config.holdDelayLimits) }
        if let value = try c.decodeIfPresent(Bool.self, forKey: .latch) { config.latch = value }
        if let value = try c.decodeIfPresent(Double.self, forKey: .haptics) { config.haptics = clamp(value, 0...1) }
        if let value = try c.decodeIfPresent(String.self, forKey: .view) { config.view = try choice(value, "view") }
        if let value = try c.decodeIfPresent(Double.self, forKey: .width) { config.width = clamp(value, Config.widthLimits) }
        for entry in try c.decodeIfPresent([PageEntry].self, forKey: .pages) ?? [] {
            guard config[page: entry.page.name] == nil else {
                throw ConfigError(tr("pages: two pages are called “\(entry.page.name)”"))
            }
            config[page: entry.page.name] = entry.page
        }
        self.config = config
    }
}

private struct PageEntry: Decodable {
    let page: Page

    enum CodingKeys: String, CodingKey, CaseIterable { case name, apps, layout, controls }

    init(from decoder: Decoder) throws {
        try rejectUnknownKeys(decoder, known: CodingKeys.allCases.map(\.rawValue), at: "pages")
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let name = try c.decode(String.self, forKey: .name)
        do {
            page = Page(
                name: name,
                apps: try c.decodeIfPresent([String].self, forKey: .apps) ?? [],
                grid: try Grid(try c.decode([String].self, forKey: .layout)),
                controls: try c.decodeIfPresent([String: ControlEntry].self, forKey: .controls)?.mapValues(\.control) ?? [:]
            )
        } catch let error as ConfigError { throw ConfigError("\(name): \(error)") }
    }
}

private struct ControlEntry: Decodable {
    let control: Control

    enum CodingKeys: String, CodingKey, CaseIterable { case slider, button, steps, choose, draw, place, label, icon, color, closes, every }
    struct Steps: Decodable { let back: ActionEntry; let forward: ActionEntry }
    struct ShellSlider: Decodable { let get: String; let set: String }

    init(from decoder: Decoder) throws {
        let name = decoder.codingPath.last?.stringValue ?? "control"
        try rejectUnknownKeys(decoder, known: CodingKeys.allCases.map(\.rawValue), at: name)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kinds = [CodingKeys.slider, .button, .steps, .choose, .draw, .place].filter(c.contains)
        guard kinds.count == 1 else {
            throw ConfigError(tr("\(name): use only one of slider, button, steps, choose, draw or place"))
        }

        let kind: Control.Kind
        switch kinds[0] {
        case .slider:
            if let preset = try? c.decode(String.self, forKey: .slider) {
                guard let target = SliderTarget.names.first(where: { $0.0 == preset })?.1 else {
                    let names = SliderTarget.names.map(\.0).joined(separator: ", ")
                    throw ConfigError(tr("\(name): there is no slider “\(preset)”. There are: \(names), or { get, set }"))
                }
                kind = .slider(target)
            } else {
                let shell = try c.decode(ShellSlider.self, forKey: .slider)
                kind = .slider(.shell(get: shell.get, set: shell.set))
            }
        case .button:
            kind = .button(try c.decode(ActionEntry.self, forKey: .button).action)
        case .draw:
            kind = .draw(try c.decode([ShapeEntry].self, forKey: .draw).map(\.shape))
        case .choose:
            kind = .choose(try choice(try c.decode(String.self, forKey: .choose), "\(name).choose"))
        case .place:
            let target = try c.decode(String.self, forKey: .place)
            guard target == "window" else { throw ConfigError(tr("\(name): there is no place “\(target)”. The only one is window")) }
            kind = .window
        default:
            let steps = try c.decode(Steps.self, forKey: .steps)
            kind = .steps(back: steps.back.action, forward: steps.forward.action)
        }

        let every = try c.decodeIfPresent(Double.self, forKey: .every) ?? Control.defaultEvery
        guard Control.everyLimits.contains(every) else { throw ConfigError(tr("\(name): every goes from 2 to 60 mm")) }
        control = Control(
            kind: kind,
            label: try c.decodeIfPresent(String.self, forKey: .label) ?? name,
            icon: try c.decodeIfPresent(String.self, forKey: .icon) ?? "",
            color: try c.decodeIfPresent(String.self, forKey: .color).map { try colour($0, "\(name).color") } ?? "",
            closes: try c.decodeIfPresent(Bool.self, forKey: .closes) ?? false,
            every: every
        )
    }
}

private struct ShapeEntry: Decodable {
    let shape: Shape

    enum CodingKeys: String, CodingKey, CaseIterable { case shape, name, samples, action = "do" }

    init(from decoder: Decoder) throws {
        try rejectUnknownKeys(decoder, known: CodingKeys.allCases.map(\.rawValue), at: "draw")
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let action = try c.decode(ActionEntry.self, forKey: .action).action
        if let name = try c.decodeIfPresent(String.self, forKey: .shape) {
            shape = Shape(.known(try choice(name, "draw")), action: action)
        } else {
            let samples = try c.decode([[Double]].self, forKey: .samples).map { numbers in
                guard numbers.count >= 4, numbers.count % 2 == 0 else { throw ConfigError(tr("draw: each sample is x, y, x, y…")) }
                return stride(from: 0, to: numbers.count, by: 2).map { Point(numbers[$0], numbers[$0 + 1]) }
            }
            guard !samples.isEmpty else { throw ConfigError(tr("draw: at least one sample is needed")) }
            shape = Shape(.own(name: try c.decode(String.self, forKey: .name), samples: samples), action: action)
        }
    }
}

private struct ActionEntry: Decodable {
    let action: Action

    init(from decoder: Decoder) throws {
        let place = decoder.codingPath.map(\.stringValue).joined(separator: ".")
        let entries = try decoder.singleValueContainer().decode([String: String].self)
        guard entries.count == 1, let (kind, value) = entries.first else {
            throw ConfigError(tr("\(place): an action has a single key: \(Action.names)"))
        }
        switch kind {
        case "keys": action = .keys(try KeyCombo(value))
        case "media": action = .media(try choice(value, "\(place).media"))
        case "toggle": action = .toggle(try choice(value, "\(place).toggle"))
        case "system": action = .system(try choice(value, "\(place).system"))
        case "open": action = .open(value)
        case "shell": action = .shell(value)
        case "type": action = .type(value)
        case "shortcut": action = .shortcut(value)
        case "page": action = .page(value)
        default: throw ConfigError(tr("\(place): there is no action “\(kind)”. There are: \(Action.names)"))
        }
    }
}

extension Action {
    fileprivate static let names = "keys, media, toggle, system, open, shell, type, shortcut, page"
}
