import PadCore
import SwiftUI

/// The trackpad drawn large, with its controls to pick, move and resize.
struct PadMap: View {
    @ObservedObject var model: EditorModel
    @State private var drag: Drag?
    @State private var hover: Edges = []
    /// The empty cell that is waiting for something from the gallery.
    @State private var filling: PadCore.Grid.Area?

    private let gap = 8.0
    static let inset = 12.0
    /// How close to its edge a control is grabbed to resize it, in points.
    private static let edge = 9.0

    struct Edges: OptionSet {
        let rawValue: Int
        static let left = Edges(rawValue: 1), right = Edges(rawValue: 2), top = Edges(rawValue: 4), bottom = Edges(rawValue: 8)
    }

    private struct Drag {
        let id: String?
        let edges: Edges
        let start: (column: Int, row: Int)
        let from: PadCore.Grid
        var grid: PadCore.Grid
        var offset = CGSize.zero
        var hasMoved = false
    }

    private var grid: PadCore.Grid { drag?.grid ?? model.page.grid }

    var body: some View {
        GeometryReader { proxy in
            let cell = CGSize(width: proxy.size.width / Double(grid.columns), height: proxy.size.height / Double(grid.rows))
            ZStack(alignment: .topLeading) {
                ForEach(grid.emptyCells, id: \.self) { area in empty(area, cell) }
                ForEach(grid.items) { item in tile(item, cell) }
                ForEach(Array(model.fingers.enumerated()), id: \.offset) { _, point in
                    Circle().fill(.gray.opacity(0.45)).strokeBorder(.white.opacity(0.9), lineWidth: 1.5)
                        .frame(width: 30, height: 30)
                        .position(x: point.x * proxy.size.width, y: point.y * proxy.size.height)
                }
            }
            // The stack is only as big as its biggest tile, and every cell has to answer.
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(dragging(cell))
            .onContinuousHover { phase in hovering(phase, cell) }
        }
        .padding(Self.inset)
        .aspectRatio(model.pad.width / model.pad.height, contentMode: .fit)
        .background(Backdrop().clipShape(.rect(cornerRadius: Tile.radius + Self.inset)))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Trackpad")
    }

    // MARK: - Pieces

    private func rect(_ area: PadCore.Grid.Area, _ cell: CGSize) -> CGRect {
        // Not insetBy: before the map has a size, that gives a rectangle at infinity.
        CGRect(
            x: Double(area.column) * cell.width + gap / 2, y: Double(area.row) * cell.height + gap / 2,
            width: max(Double(area.width) * cell.width - gap, 0), height: max(Double(area.height) * cell.height - gap, 0)
        )
    }

    private func empty(_ area: PadCore.Grid.Area, _ cell: CGSize) -> some View {
        let frame = rect(area, cell)
        return Tile.shape
            .strokeBorder(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
            .overlay(Symbol("plus", 15).foregroundStyle(.white.opacity(0.6)))
            .popover(isPresented: Binding(get: { filling == area }, set: { if !$0 { filling = nil } })) {
                Gallery { item in
                    filling = nil
                    model.add(item, at: (area.column, area.row))
                }
            }
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .accessibilityElement()
            .accessibilityLabel(tr("Empty cell, row \(area.row + 1), column \(area.column + 1)"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { filling = area }
    }

    @ViewBuilder
    private func tile(_ item: PadCore.Grid.Item, _ cell: CGSize) -> some View {
        if let control = model.config.control(item.id, in: model.page) {
            let frame = rect(item.area, cell)
            let isSelected = model.selection == item.id
            let isMoving = drag?.id == item.id && drag?.edges == [] && drag?.hasMoved == true
            Tile(control: control, frame: grid.frame(of: item.area), pad: model.pad, state: .sample(control), window: WindowPlace(desk: WindowPlacer.desk, screen: 0, frame: Slot(column: 0, width: 3).frame))
                .opacity(model.isInherited(item.id) && !isSelected ? 0.55 : 1)
                .overlay {
                    if isSelected {
                        Tile.shape.strokeBorder(.tint, lineWidth: 3)
                        handles
                    }
                }
                .frame(width: frame.width, height: frame.height)
                .scaleEffect(isMoving ? 1.03 : 1)
                .shadow(color: .black.opacity(isMoving ? 0.5 : 0), radius: 12, y: 6)
                .offset(x: frame.minX, y: frame.minY)
                .animation(.spring(duration: 0.22), value: item.area)
                .offset(isMoving ? remaining(item, cell) : .zero)
                .zIndex(isMoving ? 1 : 0)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(control.label), \(control.typeName)")
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { model.selection = item.id }
        }
    }

    /// While it moves, the tile stays under the pointer even though its cell jumps.
    private func remaining(_ item: PadCore.Grid.Item, _ cell: CGSize) -> CGSize {
        guard let drag, let old = drag.from[item.id] else { return .zero }
        return CGSize(
            width: drag.offset.width - Double(item.area.column - old.column) * cell.width,
            height: drag.offset.height - Double(item.area.row - old.row) * cell.height
        )
    }

    private var handles: some View {
        ZStack {
            ForEach([Alignment.leading, .trailing], id: \.self.horizontal.hash) { side in
                Capsule().fill(.white).shadow(radius: 1).frame(width: 4, height: 18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side)
            }
            ForEach([Alignment.top, .bottom], id: \.self.vertical.hash) { side in
                Capsule().fill(.white).shadow(radius: 1).frame(width: 18, height: 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side)
            }
        }
        .padding(1)
    }

    // MARK: - Dragging

    private func position(_ point: CGPoint, _ cell: CGSize) -> (column: Int, row: Int) {
        (Int((point.x / cell.width).rounded(.down)), Int((point.y / cell.height).rounded(.down)))
    }

    private func edges(_ point: CGPoint, of item: PadCore.Grid.Item, _ cell: CGSize) -> Edges {
        let frame = rect(item.area, cell)
        var edges: Edges = []
        if point.x < frame.minX + Self.edge { edges.insert(.left) } else if point.x > frame.maxX - Self.edge { edges.insert(.right) }
        if point.y < frame.minY + Self.edge { edges.insert(.top) } else if point.y > frame.maxY - Self.edge { edges.insert(.bottom) }
        return edges
    }

    private func dragging(_ cell: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if drag == nil {
                    let start = position(value.startLocation, cell)
                    let item = model.page.grid.item(atColumn: start.column, row: start.row)
                    drag = Drag(
                        id: item?.id, edges: item.map { edges(value.startLocation, of: $0, cell) } ?? [],
                        start: start, from: model.page.grid, grid: model.page.grid
                    )
                    if let item { model.selection = item.id }
                }
                guard var now = drag, let id = now.id, let area = now.from[id] else { return }
                now.offset = value.translation
                now.hasMoved = now.hasMoved || hypot(value.translation.width, value.translation.height) > 4
                if now.hasMoved {
                    // Always from the grid it started with, so going back undoes what was pushed.
                    now.grid = now.from
                    if now.edges.isEmpty {
                        let grab = (now.start.column - area.column, now.start.row - area.row)
                        now.grid.move(id, grabbedAt: grab, to: position(value.location, cell))
                    } else {
                        now.grid.resize(id, to: resized(area, now.edges, value.translation, cell))
                    }
                }
                drag = now
            }
            .onEnded { _ in
                guard let done = drag else { return }
                drag = nil
                if done.id == nil {
                    let grid = model.page.grid
                    guard !done.hasMoved, (0..<grid.columns).contains(done.start.column), (0..<grid.rows).contains(done.start.row) else { return }
                    model.selection = nil
                    filling = .init(column: done.start.column, row: done.start.row)
                } else if done.grid != done.from {
                    model.setGrid(done.grid)
                }
            }
    }

    private func resized(_ area: PadCore.Grid.Area, _ edges: Edges, _ move: CGSize, _ cell: CGSize) -> PadCore.Grid.Area {
        let dx = Int((move.width / cell.width).rounded()), dy = Int((move.height / cell.height).rounded())
        var new = area
        if edges.contains(.left) { new.column += min(dx, area.width - 1); new.width -= min(dx, area.width - 1) }
        if edges.contains(.right) { new.width = max(area.width + dx, 1) }
        if edges.contains(.top) { new.row += min(dy, area.height - 1); new.height -= min(dy, area.height - 1) }
        if edges.contains(.bottom) { new.height = max(area.height + dy, 1) }
        return new
    }

    private func hovering(_ phase: HoverPhase, _ cell: CGSize) {
        guard drag == nil else { return }
        var now: Edges = []
        if case .active(let point) = phase {
            let at = position(point, cell)
            if let item = grid.item(atColumn: at.column, row: at.row) { now = edges(point, of: item, cell) }
        }
        guard now != hover else { return }
        hover = now
        let sideways = !now.isDisjoint(with: [.left, .right]), upright = !now.isDisjoint(with: [.top, .bottom])
        switch (sideways, upright) {
        case (true, true): NSCursor.crosshair.set()
        case (true, false): NSCursor.resizeLeftRight.set()
        case (false, true): NSCursor.resizeUpDown.set()
        case (false, false): NSCursor.arrow.set()
        }
    }
}

private extension HorizontalAlignment { var hash: Int { self == .leading ? 0 : 1 } }
private extension VerticalAlignment { var hash: Int { self == .top ? 0 : 1 } }

/// Something with colour behind the glass, as the desktop will be.
struct Backdrop: View {
    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.55, 0.45], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
            colors: [
                .init(red: 0.16, green: 0.24, blue: 0.52), .init(red: 0.30, green: 0.30, blue: 0.66), .init(red: 0.52, green: 0.32, blue: 0.62),
                .init(red: 0.10, green: 0.38, blue: 0.58), .init(red: 0.24, green: 0.34, blue: 0.62), .init(red: 0.70, green: 0.36, blue: 0.48),
                .init(red: 0.08, green: 0.30, blue: 0.40), .init(red: 0.22, green: 0.26, blue: 0.48), .init(red: 0.56, green: 0.30, blue: 0.36),
            ]
        )
    }
}

extension TileState {
    /// Something to show where the real values are not read: the editor and the pictures.
    static func sample(_ control: Control) -> TileState {
        switch control.kind {
        case .slider(.track): return TileState(value: 0.38, text: "1:24", rest: "−2:17", title: control.label, player: Player(isPlaying: true, hasNext: true, hasPrevious: true))
        case .slider: return TileState(value: 0.6, text: "60")
        case .choose(.output):
            return TileState(chooser: Chooser(.output, items: [
                .init(id: 1, name: tr("MacBook Pro Speakers"), picture: .symbol("macbook")), .init(id: 2, name: "AirPods Pro", picture: .symbol("airpods.pro")),
                .init(id: 3, name: tr("Display"), picture: .symbol("display")),
            ], index: 1))
        case .choose(.input):
            return TileState(chooser: Chooser(.input, items: [.init(id: 1, name: tr("MacBook Pro Microphone"), picture: .symbol("macbook"))]))
        case .choose(.tabs):
            let names = [tr("Mail"), tr("Calendar"), tr("Documentation"), tr("A video"), tr("News")]
            return TileState(chooser: Chooser(.tabs, items: names.enumerated().map { .init(id: $0, name: $1, picture: .page(nil)) }, index: 2))
        case .choose(.list):
            let names = [(tr("Website design"), tr("shop")), (tr("Checkout tests"), tr("shop")), (tr("Email alerts"), tr("server")), (tr("Meeting notes"), ""), (tr("Ideas"), "")]
            return TileState(chooser: Chooser(.list, items: names.enumerated().map { .init(id: $0, name: $1.0, detail: $1.1, picture: .page(nil)) }, index: 1))
        default: return TileState()
        }
    }
}

extension Control {
    var typeName: String {
        switch kind {
        case .slider: tr("slider")
        case .button: tr("button")
        case .steps: tr("steps")
        case .choose: tr("choice")
        case .window: tr("window placement")
        case .draw: tr("drawing")
        }
    }
}
