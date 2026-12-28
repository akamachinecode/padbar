import PadCore
import SwiftUI

/// The right side: what the selected control is and does.
struct Inspector: View {
    let id: String
    let control: Control
    @ObservedObject var model: EditorModel
    @State private var isPickingIcon = false
    @State private var isDrawing = false

    var body: some View {
        Form {
            Section {
                DraftField(title: tr("Name"), text: control.label, allowsEmpty: true) { text in model.update(id, merging: "label") { $0.label = text } }
                if showsIcon {
                    LabeledContent(tr("Icon")) {
                        Button { isPickingIcon = true } label: { Symbol(control.icon.isEmpty ? "circle.dashed" : control.icon, 14).frame(width: 24, height: 18) }
                            .accessibilityLabel(tr("Change the icon"))
                            .popover(isPresented: $isPickingIcon, arrowEdge: .leading) {
                                SymbolPicker(current: control.icon) { name in
                                    model.update(id) { $0.icon = name }
                                    isPickingIcon = false
                                }
                            }
                    }
                    colours
                }
            } footer: {
                if model.isInherited(id) { footnote(tr("It comes from “\(Config.generalTitle)”. If you change it, it changes only here.")) }
            }

            switch control.kind {
            case .button(let action): button(action)
            case .slider(let target): slider(target)
            case .steps(let back, let forward): steps(back, forward)
            case .choose(let choice): chooser(choice)
            case .window:
                Section {
                    footnote(tr("Slide a finger over the small screen: the front window fills what you cover. Along the top or bottom edge, only that half."))
                }
            case .draw(let shapes): drawing(shapes)
            }

            Section {
                if model.hasOwnVersion(id) { Button(tr("Go back to the one in “\(Config.generalTitle)”")) { model.backToGeneral(id) } }
                Button(tr("Remove from the panel"), role: .destructive) { model.removeSelected() }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $isDrawing) {
            ShapeCanvas(others: shapes) { shape in
                isDrawing = false
                if let shape { edit(shapes) { $0.append(shape) } }
            }
        }
    }

    // MARK: - The common part

    /// The song and the drawings show what they have, not an icon.
    private var showsIcon: Bool { control.kind != .slider(.track) && shapes.isEmpty }
    private var shapes: [PadCore.Shape] { if case .draw(let shapes) = control.kind { shapes } else { [] } }

    private var colours: some View {
        LabeledContent(tr("Colour")) {
            // The same row of dots as the tags in Finder.
            HStack(spacing: 5) {
                ForEach(["", "red", "orange", "yellow", "green", "blue", "purple", "pink"], id: \.self) { name in
                    Button { model.update(id) { $0.color = name } } label: {
                        Circle()
                            .fill(Color(system: name).map { AnyShapeStyle($0) } ?? AnyShapeStyle(.quaternary))
                            .frame(width: 15, height: 15)
                            .overlay { if control.color == name { Circle().strokeBorder(.primary, lineWidth: 2).padding(-2.5) } }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Self.colourNames[name] ?? name)
                }
            }
        }
    }

    private static let colourNames = [
        "": tr("No colour"), "red": tr("Red"), "orange": tr("Orange"), "yellow": tr("Yellow"), "green": tr("Green"), "blue": tr("Blue"), "purple": tr("Purple"), "pink": tr("Pink"),
    ]

    // MARK: - Each type

    @ViewBuilder
    private func button(_ action: Action) -> some View {
        Section(tr("On tap")) {
            ActionRows(title: tr("Action"), action: action, model: model) { new, preset in
                model.update(id, merging: "action") { control in
                    // The name follows the action until you change it.
                    let wasDefault = ActionPreset.matching(action).map { control.label == $0.title } ?? false
                    control.kind = .button(new)
                    if let preset {
                        if wasDefault || control.label.isEmpty { control.label = preset.title }
                        control.icon = preset.icon
                        control.closes = preset.closes
                    }
                }
            }
            if case .page(let name) = action {
                Button(tr("Edit “\(name)”")) { model.pageName = name }
            } else {
                Toggle(isOn: Binding(get: { control.closes }, set: { on in model.update(id) { $0.closes = on } })) {
                    Text(tr("Close the panel first"))
                    Text(tr("For anything that needs the trackpad free."))
                }
                Button(tr("Try it")) { model.run(action) }
            }
        }
    }

    private func slider(_ target: SliderTarget) -> some View {
        Section {
            if case .shell(let get, let set) = target {
                DraftField(title: tr("Read, from 0 to 100"), text: get, lines: 3, isCode: true) { text in
                    model.update(id, merging: "get") { $0.kind = .slider(.shell(get: text, set: set)) }
                }
                DraftField(title: tr("Change, with $VALUE"), text: set, lines: 3, isCode: true) { text in
                    model.update(id, merging: "set") { $0.kind = .slider(.shell(get: get, set: text)) }
                }
            } else {
                LabeledContent(tr("Controls"), value: GalleryItem.all.first { $0.control.kind == control.kind }?.detail ?? "")
            }
        } footer: {
            footnote(tr("Move your finger away while you slide to fine-tune."))
        }
    }

    @ViewBuilder
    private func steps(_ back: Action, _ forward: Action) -> some View {
        Section(tr("Towards the left or down")) {
            ActionRows(title: tr("Action"), action: back, model: model) { new, _ in
                model.update(id, merging: "back") { $0.kind = .steps(back: new, forward: forward) }
            }
        }
        Section(tr("Towards the right or up")) {
            ActionRows(title: tr("Action"), action: forward, model: model) { new, _ in
                model.update(id, merging: "forward") { $0.kind = .steps(back: back, forward: new) }
            }
        }
        Section { every }
    }

    private func chooser(_ choice: Choice) -> some View {
        Section {
            Picker(tr("Choose between"), selection: Binding(get: { choice }, set: { new in model.update(id) { $0.kind = .choose(new) } })) {
                Text(tr("Sound outputs")).tag(Choice.output)
                Text(tr("Microphones")).tag(Choice.input)
                Text(tr("Open apps")).tag(Choice.apps)
                Text(tr("Browser tabs")).tag(Choice.tabs)
                Text(tr("What is open in the app")).tag(Choice.list)
            }
            every
        } footer: {
            footnote(Self.about(choice))
        }
    }

    private static func about(_ choice: Choice) -> String {
        switch choice {
        case .tabs: tr("Each tab shows how it was the last time you saw it, and its title until then. The pictures never leave your Mac's memory, and none are taken of private windows.")
        case .list: tr("The names of its chats, sessions, lists or tabs, depending on the app. In one that does not share them, it goes to the next or previous tab.")
        case .apps, .output, .input: tr("Slide to choose and lift your finger to switch.")
        }
    }

    private var every: some View {
        LabeledContent(tr("One step every")) {
            HStack {
                Slider(
                    value: Binding(get: { control.every }, set: { new in model.update(id, merging: "every") { $0.every = new.rounded() } }),
                    in: 3...40
                )
                .accessibilityLabel(tr("Millimetres per step"))
                Text("\(Int(control.every)) mm").monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
            }
        }
    }

    @ViewBuilder
    private func drawing(_ shapes: [PadCore.Shape]) -> some View {
        ForEach(Array(shapes.enumerated()), id: \.offset) { index, shape in
            Section {
                ActionRows(title: tr("Action"), action: shape.action, model: model) { new, _ in
                    edit(shapes, merging: "shape\(index)") { $0[index].action = new }
                }
            } header: {
                HStack {
                    Stroke(points: shape.drawing)
                        .stroke(.tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(width: 14, height: 14)
                    Text(shape.title)
                    Spacer()
                    Button(tr("Remove \(shape.title)"), systemImage: "minus.circle") { edit(shapes) { $0.remove(at: index) } }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
        }
        Section {
            Menu(tr("Add a shape")) {
                ForEach(Shape.Known.allCases.filter { known in !shapes.contains { $0.form == .known(known) } }, id: \.self) { known in
                    Button(known.title) { edit(shapes) { $0.append(Shape(.known(known), action: .system(.missionControl))) } }
                }
                Divider()
                Button(tr("Draw a new one…")) { isDrawing = true }
            }
        }
    }

    private func edit(_ shapes: [PadCore.Shape], merging key: String? = nil, _ change: (inout [PadCore.Shape]) -> Void) {
        var new = shapes
        change(&new)
        model.update(id, merging: key) { $0.kind = .draw(new) }
    }
}
