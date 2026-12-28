import PadCore
import SwiftUI

/// What a control has to show right now.
struct TileState: Equatable {
    /// Sliders, 0...1. Nil means there is nothing to control (a display without volume).
    var value: Double?
    var text: String?
    /// Songs only: what is left.
    var rest: String?
    /// Replaces the label, such as the name of the song.
    var title: String?
    var artist: String?
    var player: Player?
    var isOn = false
    var chooser: Chooser?
    /// Where the window will go.
    var slot: Slot?
    /// What a drawing ran, or that it was not understood.
    var notice: String?
}

/// What the buttons of a song do now.
struct Player: Equatable {
    var isPlaying = false, hasNext = false, hasPrevious = false, canSkip = true

    func icon(_ key: Action.MediaKey) -> String {
        switch key {
        case .playPause: isPlaying ? "pause.fill" : "play.fill"
        case .next: hasNext || !canSkip ? "forward.fill" : "goforward.10"
        case .previous: hasPrevious || !canSkip ? "backward.fill" : "gobackward.10"
        }
    }

    func name(_ key: Action.MediaKey) -> String {
        switch key {
        case .playPause: isPlaying ? tr("Pause") : tr("Play")
        case .next: hasNext || !canSkip ? tr("Next") : tr("10 seconds forward")
        case .previous: hasPrevious || !canSkip ? tr("Previous") : tr("10 seconds back")
        }
    }

    func isEnabled(_ key: Action.MediaKey) -> Bool {
        switch key {
        case .playPause: true
        case .next: hasNext || canSkip
        case .previous: hasPrevious || canSkip
        }
    }
}

/// One control as a module of glass, the same on the panel and in the editor.
struct Tile: View {
    let control: Control
    let frame: Rect
    let pad: PadSize
    var state = TileState()
    var finger: Engine.Finger?
    var isFocused = false
    /// The window tile only.
    var window = WindowPlace()
    /// Songs only: the button under a finger, and the one in focus.
    var pressed: Action.MediaKey?
    var focused: Action.MediaKey?

    static let radius = 22.0
    static let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

    private var isVertical: Bool { PadCore.Layout.isVertical(frame, on: pad) }
    private var isActive: Bool { finger != nil || isFocused }
    private var isPressed: Bool { if case .button = control.kind { finger != nil } else { false } }
    private var label: String { state.title ?? control.label }

    var body: some View {
        content
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(Self.shape)
            .glassEffect(.regular.tint(isActive ? .white.opacity(0.14) : nil), in: Self.shape)
            .overlay { lit.lineLimit(1).clipShape(Self.shape) }
            .overlay { if isFocused { Self.shape.strokeBorder(.white.opacity(0.85), lineWidth: 2) } }
            .scaleEffect(isPressed ? 0.94 : isActive ? 1.015 : 1)
            .animation(.spring(duration: 0.22, bounce: 0.3), value: isActive)
    }

    @ViewBuilder
    private var content: some View {
        switch control.kind {
        case .slider(.track): song
        case .slider: sliderFace(isDark: false)
        case .button: buttonFace(isDark: false)
        case .steps: steps
        case .choose(let choice): chooser(choice)
        case .window: desk
        case .draw(let shapes): drawing(shapes)
        }
    }

    /// What is white: a level, or a button that is on. Over the glass and not in it, because the
    /// glass takes the strength out of the colours it holds.
    @ViewBuilder
    private var lit: some View {
        switch control.kind {
        case .slider(.track): EmptyView()
        case .slider: ZStack { level.foregroundStyle(.white.opacity(0.94)); sliderFace(isDark: true).mask { level } }
        case .button:
            // A module that is on turns white, with its symbol in colour, as in Control Center.
            let isLit = state.isOn || isPressed
            buttonFace(isDark: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white.opacity(0.94))
                .opacity(isLit ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: isLit)
        default: EmptyView()
        }
    }

    // MARK: - Button

    private func buttonFace(isDark: Bool) -> some View {
        let main = isDark ? AnyShapeStyle(.black.opacity(0.8)) : AnyShapeStyle(.primary)
        return VStack(spacing: 5) {
            if control.icon.isEmpty {
                Text(label).font(.system(size: 19, weight: .medium, design: .rounded))
            } else {
                Symbol(state.isOn ? Symbol.slashed(control.icon) : control.icon, 20)
                    .foregroundStyle(state.isOn && isDark ? AnyShapeStyle(.red) : main)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(height: 23)
                Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(isDark ? AnyShapeStyle(.black.opacity(0.55)) : AnyShapeStyle(.secondary))
            }
        }
        .foregroundStyle(main)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 6)
    }

    // MARK: - Slider

    private var level: some View {
        GeometryReader { proxy in
            Rectangle()
                .frame(
                    width: isVertical ? nil : proxy.size.width * (state.value ?? 0),
                    height: isVertical ? proxy.size.height * (state.value ?? 0) : nil
                )
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: isVertical ? .bottom : .leading)
                .animation(.interactiveSpring(duration: 0.12), value: state.value)
        }
    }

    /// Drawn twice, light and dark: the level uncovers the dark one, so each half reads well on
    /// what it has behind.
    private func sliderFace(isDark: Bool) -> some View {
        let main = isDark ? AnyShapeStyle(.black.opacity(0.75)) : AnyShapeStyle(.primary)
        let icon = Symbol(control.icon, 20).foregroundStyle(isDark ? AnyShapeStyle(control.tint ?? .black.opacity(0.75)) : main)
        let number = Text(state.value == nil ? "—" : state.text ?? "")
            .font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
            .contentTransition(.numericText(value: state.value ?? 0))
            .opacity(isActive || state.value == nil ? 1 : 0)
        return Group {
            if isVertical {
                VStack(spacing: 4) {
                    number
                    slowMark
                    Spacer(minLength: 0)
                    icon.frame(height: 26)
                }
                .padding(.vertical, 14)
            } else {
                HStack(spacing: 8) {
                    icon.frame(width: 26)
                    Text(label).font(.system(size: 12, weight: .semibold)).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    slowMark
                    if isActive || state.value == nil { number }
                }
                .padding(.leading, 12).padding(.trailing, 14)
            }
        }
        .foregroundStyle(main)
        .opacity(state.value == nil ? 0.5 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The finger is far enough from the slider to move it slowly.
    @ViewBuilder
    private var slowMark: some View {
        if (finger?.speed ?? 1) < 0.95 { Symbol("tortoise.fill", 12).opacity(0.6) }
    }

    /// What is playing, as macOS shows it. A live stream has a name but no bar.
    private var song: some View {
        GeometryReader { proxy in
            if let parts = SongParts(in: frame) {
                let size = proxy.size
                let song = size.part(parts.song.part(of: frame))
                songFace(isTall: parts.isTall, hasIcon: state.value == nil && state.title == nil)
                    .padding(.top, parts.isTall ? 10 : 0)
                    .frame(width: song.width, height: song.height)
                ForEach(parts.buttons, id: \.key) { button in
                    let area = size.part(button.frame.part(of: frame))
                    songButton(button.key, isTall: parts.isTall)
                        .frame(width: area.width, height: area.height)
                        .offset(x: area.minX, y: area.minY - (parts.isTall ? 4 : 0))
                }
            } else {
                songFace(isTall: frame.height * pad.height > 30, hasIcon: true)
            }
        }
    }

    private func songButton(_ key: Action.MediaKey, isTall: Bool) -> some View {
        let isPressed = pressed == key, size = (isTall ? 44.0 : 36.0) + (key == .playPause ? 4 : 0)
        return Symbol((state.player ?? Player(canSkip: false)).icon(key), (isTall ? 18 : 15) + (key == .playPause ? 6 : 0))
            .contentTransition(.symbolEffect(.replace))
            .foregroundStyle(isPressed ? AnyShapeStyle(.black.opacity(0.8)) : AnyShapeStyle(.primary))
            .opacity(state.player?.isEnabled(key) == true ? 1 : 0.3)
            .frame(width: size, height: size)
            .background(.white.opacity(isPressed ? 0.94 : focused == key ? 0.16 : 0), in: .circle)
            .overlay { if focused == key { Circle().strokeBorder(.white.opacity(0.85), lineWidth: 2) } }
            .scaleEffect(isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.2), value: isPressed)
    }

    private func songFace(isTall: Bool, hasIcon: Bool) -> some View {
        let isSilent = state.value == nil && state.title == nil
        return HStack(spacing: isTall ? 14 : 10) {
            if hasIcon {
                Symbol(isSilent ? "music.note" : "waveform", isTall ? 24 : 18)
                    .foregroundStyle(.secondary)
                    .frame(width: isTall ? 32 : 26)
            }
            VStack(alignment: .leading, spacing: isTall ? 8 : 5) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(isSilent ? tr("Nothing is playing") : label)
                        .font(.system(size: isTall ? 15 : 12, weight: .semibold))
                        .foregroundStyle(isSilent ? .secondary : .primary)
                        .lineLimit(frame.height * pad.height > 40 ? 2 : 1)
                    if let artist = state.artist, isTall || state.value == nil {
                        Text(artist).font(.system(size: isTall ? 13 : 11)).foregroundStyle(.secondary)
                    }
                }
                if let value = state.value {
                    HStack(spacing: 8) {
                        Text(state.text ?? "").foregroundStyle(.secondary).frame(minWidth: 26, alignment: .leading)
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.primary.opacity(0.2))
                                Capsule().fill(.primary).frame(width: max(proxy.size.width * value, 6))
                            }
                            .frame(height: isActive ? 8 : 5)
                            .frame(maxHeight: .infinity)
                        }
                        .frame(height: 10)
                        Text(state.rest ?? "").foregroundStyle(.secondary).frame(minWidth: 30, alignment: .trailing)
                    }
                    .font(.system(size: isTall ? 11 : 10, weight: .medium)).monospacedDigit()
                }
            }
        }
        .padding(.leading, isTall ? 20 : 14).padding(.trailing, isTall ? 20 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - Steps and choices

    private var steps: some View {
        let lean = finger?.progress ?? 0
        let back = Symbol(isVertical ? "chevron.up" : "chevron.left", 12, .semibold)
        let forward = Symbol(isVertical ? "chevron.down" : "chevron.right", 12, .semibold)
        let parts = Group {
            back.opacity(isVertical ? 0.4 + max(lean, 0) * 0.6 : 0.4 + max(-lean, 0) * 0.6)
            Spacer(minLength: 0)
            Symbol(control.icon, 17)
            if !isVertical { Text(label).font(.system(size: 13, weight: .medium)).minimumScaleFactor(0.7) }
            Spacer(minLength: 0)
            forward.opacity(isVertical ? 0.4 + max(-lean, 0) * 0.6 : 0.4 + max(lean, 0) * 0.6)
        }
        return Group {
            if isVertical { VStack(spacing: 7) { parts }.padding(.vertical, 16) } else { HStack(spacing: 8) { parts }.padding(.horizontal, 16) }
        }
        .foregroundStyle(control.tint ?? .primary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func chooser(_ choice: Choice) -> some View {
        if choice == .list, let chooser = state.chooser, !chooser.items.isEmpty {
            NameList(chooser: chooser)
        } else if choice == .tabs, let chooser = state.chooser, !chooser.items.isEmpty, !isVertical {
            TabRow(chooser: chooser).padding(.vertical, 9)
        } else if let chooser = state.chooser, !chooser.items.isEmpty, !isVertical, isActive {
            ChooserStrip(chooser: chooser, size: choice == .apps ? 32 : 26)
        } else if let chosen = state.chooser?.chosen, !isVertical {
            HStack(spacing: 10) {
                ItemPicture(picture: chosen.picture, size: 20).frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(control.label).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                    Text(chosen.name).font(.system(size: 12, weight: .semibold))
                }
                Spacer(minLength: 0)
                Symbol("chevron.left.chevron.right", 11, .semibold).foregroundStyle(.tertiary)
            }
            .padding(.leading, 12).padding(.trailing, 14)
            .frame(maxHeight: .infinity)
        } else {
            steps
        }
    }

    // MARK: - Window

    /// The screens in small, where the window is and the part chosen for it.
    private var desk: some View {
        let frames = window.desk.frames(on: PadSize(width: frame.width * pad.width, height: frame.height * pad.height))
        let isAlone = frames.count == 1
        return ZStack(alignment: .topLeading) {
            GeometryReader { proxy in
                ForEach(frames.indices, id: \.self) { index in
                    let part = proxy.size.part(frames[index])
                    screen(index, radius: isAlone ? Self.radius : 9, isAlone: isAlone)
                        .frame(width: part.width, height: part.height).offset(x: part.minX, y: part.minY)
                }
            }
            if !isAlone || state.slot == nil {
                HStack(spacing: 7) {
                    if let app = window.app { Image(nsImage: app).resizable().frame(width: 20, height: 20) } else { Symbol(control.icon, 15) }
                    Text(control.label).font(.system(size: 12, weight: .semibold))
                }
                .padding(.leading, 12).padding(.top, isAlone ? 12 : 8)
            }
        }
        .opacity(window.screen == nil ? 0.6 : 1)
    }

    private func screen(_ index: Int, radius: Double, isAlone: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let columns = window.desk.columns(of: index), gap = isAlone ? 5.0 : 2.5
        let inner = RoundedRectangle(cornerRadius: radius - gap, style: .continuous)
        return GeometryReader { proxy in
            if !isAlone { shape.fill(.primary.opacity(0.13)).padding(1) }
            Canvas { context, size in
                for column in 1..<columns {
                    let x = size.width * Double(column) / Double(columns)
                    // Halves and thirds stand out: they are what one looks for.
                    let isMain = column * 2 == columns || column * 3 % columns == 0
                    let height = isMain ? 10.0 : 4.0
                    context.fill(
                        Path(roundedRect: CGRect(x: x - 0.75, y: (size.height - height) / 2, width: 1.5, height: height), cornerRadius: 0.75),
                        with: .style(.primary.opacity(isMain ? 0.32 : 0.18))
                    )
                }
            }
            if window.screen == index, state.slot == nil {
                let here = proxy.size.part(window.frame.clipped)
                inner.fill(.primary.opacity(0.24)).padding(gap)
                    .frame(width: here.width, height: here.height).offset(x: here.minX, y: here.minY)
            }
            if let slot = state.slot, slot.screen == index {
                let there = proxy.size.part(slot.frame)
                inner.fill(.white.opacity(0.94))
                    .overlay {
                        if let app = window.app { Image(nsImage: app).resizable().scaledToFit().frame(maxWidth: 28, maxHeight: 28).padding(2) }
                    }
                    .padding(gap)
                    .frame(width: there.width, height: there.height).offset(x: there.minX, y: there.minY)
                    .animation(.spring(duration: 0.18), value: slot)
            }
        }
    }

    // MARK: - Drawing

    private func drawing(_ shapes: [PadCore.Shape]) -> some View {
        ZStack {
            if let notice = state.notice {
                Text(notice).font(.system(size: 13, weight: .semibold)).minimumScaleFactor(0.7).padding(.horizontal, 10)
            } else if finger == nil {
                if shapes.isEmpty {
                    HStack(spacing: 8) { Symbol(control.icon, 16); Text(label).font(.system(size: 12, weight: .medium)) }
                } else {
                    // As many as fit; the finger does not need to see the rest.
                    ViewThatFits(in: .horizontal) {
                        ForEach([6, 5, 4, 3, 2, 1], id: \.self) { count in
                            HStack(spacing: 14) {
                                ForEach(Array(shapes.prefix(count).enumerated()), id: \.offset) { _, shape in glyph(shape) }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
        .foregroundStyle(control.tint ?? .primary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func glyph(_ shape: PadCore.Shape) -> some View {
        VStack(spacing: 6) {
            Stroke(points: shape.drawing)
                .stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .frame(width: 18, height: 18)
            Text(shape.action.title).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).fixedSize()
        }
    }
}

private extension CGSize {
    /// In points, from a part given as 0...1 of this size.
    func part(_ part: Rect) -> CGRect {
        CGRect(x: part.x * width, y: part.y * height, width: part.width * width, height: part.height * height)
    }
}

struct ItemPicture: View {
    let picture: Chooser.Item.Picture
    let size: Double

    var body: some View {
        switch picture {
        case .app(let image): Image(nsImage: image).resizable().frame(width: size * 1.2, height: size * 1.2)
        case .symbol(let name): Symbol(Symbol.exists(name) ? name : "hifispeaker.fill", size)
        case .page(let image): if let image { Image(nsImage: image).resizable().scaledToFit() } else { Symbol("macwindow", size) }
        }
    }
}

/// The tabs as pages in small, with the chosen one in the middle.
struct TabRow: View {
    let chooser: Chooser

    /// The ones that can be seen: there may be a hundred.
    private var near: [Int] { chooser.items.indices.filter { abs($0 - chooser.index) <= 4 } }

    var body: some View {
        VStack(spacing: 5) {
            GeometryReader { proxy in
                let height = proxy.size.height, width = height * 1.6
                ForEach(near, id: \.self) { index in
                    let away = Double(index - chooser.index), isChosen = index == chooser.index
                    page(chooser.items[index], isChosen, height)
                        .frame(width: width, height: height)
                        .scaleEffect(isChosen ? 1 : 0.84)
                        .opacity(isChosen ? 1 : 0.55)
                        .position(x: proxy.size.width / 2 + away * width * 0.98, y: height / 2)
                        .zIndex(-abs(away))
                }
            }
            .fadingEdges()
            Text(chooser.chosen?.name ?? "").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(duration: 0.22), value: chooser.index)
    }

    private func page(_ item: Chooser.Item, _ isChosen: Bool, _ height: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return ZStack {
            if case .page(let image?) = item.picture {
                Color.clear.overlay(alignment: .top) { Image(nsImage: image).resizable().scaledToFill() }
            } else {
                Rectangle().fill(.primary.opacity(0.12))
                // The chosen one has its name below.
                if isChosen || height < 45 {
                    Symbol("macwindow", height * 0.3).foregroundStyle(.secondary)
                } else {
                    Text(item.name).font(.system(size: 11, weight: .medium)).multilineTextAlignment(.center).lineLimit(3).padding(8)
                }
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(isChosen ? 0.9 : 0.2), lineWidth: isChosen ? 2 : 1) }
    }
}

/// The names one below the other. It only moves when there are more than fit.
struct NameList: View {
    let chooser: Chooser
    private static let row = 27.0, margin = 8.0

    var body: some View {
        GeometryReader { proxy in
            let count = chooser.items.count, room = proxy.size.height, all = Double(count) * Self.row + 2 * Self.margin
            let middle = (Double(max(chooser.index, 0)) + 0.5) * Self.row + Self.margin
            let top = all <= room ? (room - all) / 2 : min(max(room / 2 - middle, room - all), 0)
            ForEach(chooser.items.indices.filter { abs($0 - max(chooser.index, 0)) <= 12 }, id: \.self) { index in
                row(chooser.items[index], isChosen: index == chooser.index, isInUse: index == chooser.start)
                    .frame(width: max(proxy.size.width - 2 * Self.margin, 0), height: Self.row)
                    .position(x: proxy.size.width / 2, y: top + Self.margin + (Double(index) + 0.5) * Self.row)
            }
            .mask {
                // Only where something goes on beyond the edge.
                LinearGradient(stops: [
                    .init(color: top < 0 ? .clear : .black, location: 0), .init(color: .black, location: 0.16),
                    .init(color: .black, location: 0.84), .init(color: top + all > room + 1 ? .clear : .black, location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        .animation(.spring(duration: 0.22), value: chooser.index)
    }

    private func row(_ item: Chooser.Item, isChosen: Bool, isInUse: Bool) -> some View {
        HStack(spacing: 8) {
            Circle().fill(.primary).frame(width: 5, height: 5).opacity(isInUse ? 0.9 : 0)
            Text(item.name).font(.system(size: 12, weight: isChosen ? .semibold : .medium)).foregroundStyle(isChosen ? .primary : .secondary)
            Spacer(minLength: 6)
            if !item.detail.isEmpty { Text(item.detail.count > 24 ? item.detail.prefix(23) + "…" : item.detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize() }
        }
        .padding(.leading, 9).padding(.trailing, 12)
        .frame(maxHeight: .infinity)
        .background { if isChosen { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.18)) } }
    }
}

private extension View {
    /// What is further away fades out instead of being cut.
    func fadingEdges() -> some View {
        mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12), .init(color: .black, location: 0.88), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
    }
}

/// The things to choose from in a row, with the chosen one in the middle.
struct ChooserStrip: View {
    let chooser: Chooser
    let size: Double

    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { proxy in
                let step = size + 18
                HStack(spacing: 18) {
                    ForEach(Array(chooser.items.enumerated()), id: \.element.id) { index, item in
                        let isChosen = index == chooser.index
                        ItemPicture(picture: item.picture, size: size * 0.8)
                            .frame(width: size, height: size)
                            .opacity(isChosen ? 1 : 0.4)
                            .scaleEffect(isChosen ? 1.1 : 0.8)
                    }
                }
                .offset(x: proxy.size.width / 2 - size / 2 - Double(chooser.index) * step)
                .frame(height: proxy.size.height)
            }
            .frame(height: size * 1.15)
            Text(chooser.chosen?.name ?? "").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .fadingEdges()
        .animation(.spring(duration: 0.22), value: chooser.index)
    }
}
