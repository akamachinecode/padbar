import AppKit
import PadCore
import SwiftUI

/// What the open pad shows.
@MainActor
final class HUDModel: ObservableObject {
    @Published var layout: PadCore.Layout
    @Published var states: [String: TileState] = [:]
    @Published var fingers: [Engine.Finger] = []
    @Published var isLatched = false
    @Published var problem: String?
    /// What the arrows and the wheel move.
    @Published var focus: String?
    /// Where the mouse is on the pad, since the real pointer stays still.
    @Published var pointer: Point?
    var page = Config.generalName
    var window = WindowPlace()
    let pad: PadSize
    let view: Config.View
    let width: Double

    init(config: Config, layout: PadCore.Layout, pad: PadSize) {
        self.layout = layout
        self.pad = pad
        view = config.view
        width = config.width
    }

    func finger(on id: String) -> Engine.Finger? { fingers.first { $0.control == id && !$0.isIgnored } }
}

/// The trackpad, drawn on screen: same proportions, a module of glass per control, a dot per finger.
struct PanelView: View {
    @ObservedObject var model: HUDModel
    private let gap = 8.0

    var body: some View {
        VStack(spacing: 10) {
            pad
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .symbolRenderingMode(.multicolor)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .glassEffect(.regular, in: Tile.shape)
            }
        }
        .frame(width: model.width)
    }

    private var pad: some View {
        GeometryReader { proxy in
            let size = proxy.size
            // Not in a GlassEffectContainer: it draws all the glass over what the tiles put on top.
            ForEach(model.layout.cells.filter { $0.owner == nil }) { cell in
                let frame = cell.module ?? cell.frame
                Tile(
                    control: cell.control, frame: frame, pad: model.pad, state: model.states[cell.id] ?? TileState(),
                    finger: model.finger(on: cell.id), isFocused: model.focus == cell.id, window: model.window,
                    pressed: key(of: cell) { model.finger(on: $0) != nil }, focused: key(of: cell) { model.focus == $0 }
                )
                .frame(width: max(frame.width * size.width - gap, 0), height: max(frame.height * size.height - gap, 0))
                .offset(x: frame.x * size.width + gap / 2, y: frame.y * size.height + gap / 2)
            }
            ForEach(model.fingers) { finger in
                Trail(points: finger.trail).stroke(.white, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                    .shadow(color: .black.opacity(0.3), radius: 3)
                Dot(size: finger.isIgnored ? 14 : 32, isFaint: finger.isIgnored)
                    .position(x: finger.position.x * size.width, y: finger.position.y * size.height)
            }
            if let pointer = model.pointer, model.fingers.isEmpty {
                Dot(size: 20, isFaint: false).position(x: pointer.x * size.width, y: pointer.y * size.height)
            }
            if model.isLatched {
                Symbol("pin.fill", 10, .semibold)
                    .padding(6)
                    .glassEffect(.regular, in: .circle)
                    .position(x: size.width / 2, y: -10)
            }
        }
        .aspectRatio(model.pad.width / model.pad.height, contentMode: .fit)
    }
}

private extension PanelView {
    /// The button of a song that is the one asked for.
    func key(of cell: PadCore.Layout.Cell, where matches: (String) -> Bool) -> Action.MediaKey? {
        guard cell.module != nil, let part = model.layout.cells.first(where: { $0.owner == cell.id && matches($0.id) }),
              case .button(.media(let key)) = part.control.kind else { return nil }
        return key
    }
}

/// A finger, drawn like the pointer of the iPad.
private struct Dot: View {
    let size: Double
    let isFaint: Bool

    var body: some View {
        Circle()
            .fill(.gray.opacity(isFaint ? 0.25 : 0.45))
            .strokeBorder(.white.opacity(isFaint ? 0.3 : 0.9), lineWidth: 1.5)
            .shadow(color: .black.opacity(isFaint ? 0 : 0.25), radius: 4, y: 1)
            .frame(width: size, height: size)
    }
}

/// Where a finger has been, in the coordinates of the pad.
private struct Trail: SwiftUI.Shape {
    let points: [Point]
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.x * rect.width, y: $0.y * rect.height) })
        return path
    }
}

/// Only the control in use, for when the pad is known by heart. It looks like the volume of macOS.
struct MiniView: View {
    @ObservedObject var model: HUDModel

    /// The one being touched or moved, or the one that has just answered.
    private var cell: PadCore.Layout.Cell? {
        let touched = model.fingers.first { $0.control != nil && !$0.isIgnored }?.control
        return (touched ?? model.focus ?? model.states.first { $0.value.notice != nil }?.key).flatMap { model.layout[$0] }
    }

    var body: some View {
        Group {
            if model.problem == nil, let cell, cell.control.kind == .window {
                // Already a tile of glass.
                Tile(control: cell.control, frame: cell.frame, pad: model.pad, state: model.states[cell.id] ?? TileState(), finger: model.finger(on: cell.id), window: model.window)
                    .frame(width: 360, height: 360 * cell.frame.height * model.pad.height / (cell.frame.width * model.pad.width))
            } else {
                content
                    .lineLimit(1)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 52)
                    .glassEffect(.regular, in: .rect(cornerRadius: 26))
            }
        }
        .fixedSize()
        .animation(.spring(duration: 0.25), value: cell?.id)
        .frame(width: 520, height: 150, alignment: .bottom)
        .padding(4)
    }

    @ViewBuilder
    private var content: some View {
        if let problem = model.problem {
            Label(problem, systemImage: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor).font(.callout)
        } else if let cell {
            detail(cell, model.states[cell.id] ?? TileState())
        } else {
            Symbol(model.isLatched ? "pin.fill" : "rectangle.and.hand.point.up.left.fill", 17).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func detail(_ cell: PadCore.Layout.Cell, _ state: TileState) -> some View {
        let finger = model.finger(on: cell.id)
        let tint = AnyShapeStyle(cell.control.tint ?? .primary)
        switch cell.control.kind {
        case .slider:
            HStack(spacing: 14) {
                Symbol(cell.control.icon, 17).foregroundStyle(tint).frame(width: 26)
                VStack(alignment: .leading, spacing: 5) {
                    if let title = state.title { Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).frame(maxWidth: 220, alignment: .leading) }
                    Capsule().fill(.primary.opacity(0.2)).frame(width: 220, height: 6)
                        .overlay(alignment: .leading) { Capsule().fill(.primary).frame(width: max(220 * (state.value ?? 0), 6), height: 6) }
                }
                Text(state.value == nil ? "—" : state.text ?? "")
                    .font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit().frame(minWidth: 34, alignment: .trailing)
            }
        case .button(.media(let key)) where cell.owner != nil:
            let player = cell.owner.flatMap { model.states[$0]?.player }
            Label(player?.name(key) ?? "", systemImage: player?.icon(key) ?? "play.fill").font(.system(size: 14, weight: .semibold))
        case .button:
            Label(cell.control.label, systemImage: state.isOn ? Symbol.slashed(cell.control.icon) : cell.control.icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(state.isOn ? AnyShapeStyle(.red) : tint)
        case .choose(.tabs) where state.chooser?.items.isEmpty == false:
            TabRow(chooser: state.chooser!).frame(width: 420, height: 120)
        case .choose(.list) where state.chooser?.items.isEmpty == false:
            NameList(chooser: state.chooser!).frame(width: 380, height: 130)
        case .choose(let choice) where state.chooser?.items.isEmpty == false:
            ChooserStrip(chooser: state.chooser!, size: choice == .apps ? 44 : 32).frame(width: 340, height: choice == .apps ? 84 : 66)
        case .steps, .choose:
            HStack(spacing: 12) {
                Symbol("chevron.left", 12, .semibold).opacity((finger?.progress ?? 0) < 0 ? 1 : 0.35)
                Label(cell.control.label, systemImage: cell.control.icon).font(.system(size: 14, weight: .semibold))
                Symbol("chevron.right", 12, .semibold).opacity((finger?.progress ?? 0) > 0 ? 1 : 0.35)
            }
            .foregroundStyle(tint)
        case .window: EmptyView()
        case .draw:
            if let notice = state.notice {
                Text(notice).font(.system(size: 14, weight: .semibold))
            } else {
                Stroke(points: (finger?.trail ?? []).map { Point($0.x * model.pad.width, $0.y * model.pad.height) })
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    .frame(width: 90, height: 90)
                    .padding(.vertical, 14)
            }
        }
    }
}

/// Rises from below as it appears.
private struct Entrance<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        content
            .scaleEffect(isShown || isStill ? 1 : 0.94, anchor: .bottom)
            .offset(y: isShown || isStill ? 0 : 18)
            .opacity(isShown ? 1 : 0)
            .onAppear { withAnimation(isStill ? .linear(duration: 0.08) : .spring(duration: 0.26, bounce: 0.24)) { isShown = true } }
    }
}

/// The floating window. It never takes the focus or the clicks.
@MainActor
final class HUDPanel {
    private var panel: NSPanel?
    /// Room around the content for the spring and the shadow.
    private let margin = 40.0

    func show(_ model: HUDModel) {
        let content = Entrance {
            switch model.view {
            case .panel: AnyView(PanelView(model: model))
            case .mini: AnyView(MiniView(model: model))
            }
        }
        .padding(margin)
        let host = NSHostingView(rootView: content)
        let size = host.fittingSize
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }

        let panel = self.panel ?? Self.makePanel()
        self.panel = panel
        panel.contentView = host
        panel.setFrame(
            NSRect(x: area.midX - size.width / 2, y: area.minY + 56 - margin, width: size.width, height: size.height), display: true
        )
        panel.orderFrontRegardless()
    }

    /// At once, so a screenshot taken right after does not include it.
    func hide() {
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    static func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        return panel
    }
}
