/// Turns raw touches into control events. Every finger is tracked on its own.
public struct Engine: Sendable {
    public struct Touch: Equatable, Sendable {
        public var id: Int
        public var position: Point
        /// Longest side of the contact, in millimetres.
        public var size: Double
        public init(id: Int, position: Point, size: Double = 9) {
            self.id = id; self.position = position; self.size = size
        }
    }

    public enum Event: Equatable, Sendable {
        /// A finger lifted over a button.
        case press(String)
        /// A finger moved along a slider, as a fraction of its range.
        case slide(String, Double)
        /// A finger travelled one step: -1 back, +1 forward.
        case step(String, Int)
        /// A finger that was sliding or stepping lifted.
        case release(String)
        /// A finger drew something and lifted. In millimetres.
        case stroke(String, [Point])
        /// A finger covers another part of a screen in small. `release` follows when it lifts.
        case aim(String, Slot)
        /// A finger entered a button (for the haptic tick).
        case hover(String)
    }

    /// What the HUD draws for one finger.
    public struct Finger: Equatable, Sendable, Identifiable {
        public let id: Int
        public let position: Point
        public let control: String?
        public let isIgnored: Bool
        /// Steps only: how far towards the next step, -1...1.
        public let progress: Double
        /// Sliders only: 1 at full speed, less the further the finger is from the slider.
        public let speed: Double
        /// Drawing only: where the finger has been.
        public let trail: [Point]
    }

    enum Mode: Equatable {
        /// Was already resting when the pad opened, is a palm, or has nothing to do.
        case ignored
        case button
        /// On a slider or steps, not moving yet.
        case waiting
        case sliding
        case drawing
        case aiming
    }

    struct Track {
        var mode: Mode
        var position: Point
        let start: Point
        let time: Double
        var control: String?
        /// Where the current movement is measured from, in millimetres along the control.
        var anchor: Double = 0
        var progress: Double = 0
        var speed: Double = 1
        var trail: [Point] = []
        var slot: Slot?
    }

    /// Movement before a slider reacts, so that resting a finger changes nothing.
    static let slop = 1.5
    /// How far a finger can leave a button and still be on it.
    static let buttonMargin = 2.0
    /// The same for the screen in small, where a touch by mistake would move a window.
    static let aimSlop = 4.0
    static let palmSize = 22.0
    public static var palmLimit: Double { palmSize }
    /// Two fingers landing this close in time and space are a scroll or a pinch.
    static let gestureTime = 0.2
    static let gestureReach = 70.0
    static let gestureSlop = 3.0
    /// Sliding slows down once the finger is this far from the slider, and halves every `fineReach`.
    static let fineMargin = 6.0
    static let fineReach = 12.0

    let layout: Layout
    let pad: PadSize
    /// The screens where a window can go.
    let desk: Desk
    var tracks: [Int: Track] = [:]

    /// True from the moment two fingers make a macOS gesture until the next touch after it, so the
    /// scroll that coasts on its own is included.
    public private(set) var isGesture = false
    private var gestureFingers: Set<Int> = []

    /// `resting`: the fingers already down when the pad opens. They do nothing until lifted.
    public init(layout: Layout, pad: PadSize, resting: Set<Int> = [], desk: Desk = .single) {
        self.layout = layout
        self.pad = pad
        self.desk = desk
        for id in resting {
            tracks[id] = Track(mode: .ignored, position: Point(-1, -1), start: Point(-1, -1), time: 0)
        }
    }

    public var fingers: [Finger] {
        tracks.filter { $0.value.position.x >= 0 }.sorted { $0.key < $1.key }.map { id, track in
            Finger(
                id: id, position: track.position, control: track.mode == .ignored ? nil : track.control,
                isIgnored: track.mode == .ignored, progress: track.progress, speed: track.speed, trail: track.trail
            )
        }
    }

    /// Takes the fingers touching right now; the ones missing since the last call have been lifted.
    /// `time` in seconds, from any origin.
    public mutating func update(_ touches: [Touch], at time: Double) -> [Event] {
        var events: [Event] = []

        let down = Set(touches.map(\.id))
        for (id, track) in tracks.sorted(by: { $0.key < $1.key }) where !down.contains(id) {
            if let control = track.control {
                switch track.mode {
                case .button: events.append(.press(control))
                case .sliding, .aiming: events.append(.release(control))
                case .drawing: events.append(.stroke(control, track.trail.map { Point($0.x * pad.width, $0.y * pad.height) }))
                case .ignored, .waiting: break
                }
            }
            tracks[id] = nil
        }

        for touch in touches where tracks[touch.id] == nil {
            if gestureFingers.isDisjoint(with: tracks.keys) {
                isGesture = false
                gestureFingers = []
            }
            var track = begin(touch, at: time)
            if touch.size <= Self.palmSize, isGesture || startsGesture(track) {
                isGesture = true
                track.mode = .ignored
                for id in tracks.keys { tracks[id]!.mode = .ignored }
                gestureFingers = Set(tracks.keys).union([touch.id])
            }
            tracks[touch.id] = track
        }

        for touch in touches {
            var track = tracks[touch.id]!
            track.position = touch.position
            if touch.size > Self.palmSize { track.mode = .ignored }
            move(&track, &events)
            tracks[touch.id] = track
        }
        return events
    }

    private func startsGesture(_ new: Track) -> Bool {
        tracks.values.contains { other in
            other.mode != .ignored && other.mode != .sliding && other.mode != .aiming && new.time - other.time <= Self.gestureTime
                && millimetres(other.start, other.position) <= Self.gestureSlop
                && millimetres(other.position, new.position) <= Self.gestureReach
        }
    }

    private func begin(_ touch: Touch, at time: Double) -> Track {
        var track = Track(mode: .button, position: touch.position, start: touch.position, time: time)
        guard let cell = layout.cell(at: touch.position) else { return track }
        switch cell.control.kind {
        case .button: return track
        case .draw:
            track.mode = .drawing
            track.control = cell.id
        case .slider, .steps, .choose, .window:
            // One finger per slider: a second one would double its speed.
            let taken = tracks.values.contains { $0.control == cell.id && $0.mode != .ignored }
            track.mode = taken ? .ignored : .waiting
            track.control = cell.id
            track.anchor = distance(touch.position, in: cell)
        }
        return track
    }

    private func move(_ track: inout Track, _ events: inout [Event]) {
        switch track.mode {
        case .ignored:
            track.trail = []

        case .button:
            if let current = track.control.flatMap({ layout[$0] }),
               current.frame.contains(
                   track.position, marginX: Self.buttonMargin / pad.width, marginY: Self.buttonMargin / pad.height
               ) { return }
            track.control = nil
            if let cell = layout.cell(at: track.position), case .button = cell.control.kind {
                track.control = cell.id
                events.append(.hover(cell.id))
            }

        case .drawing:
            if let last = track.trail.last, millimetres(last, track.position) < 0.5 { return }
            track.trail.append(track.position)

        case .waiting:
            guard let cell = track.control.flatMap({ layout[$0] }) else { return }
            if case .window = cell.control.kind {
                guard millimetres(track.start, track.position) >= Self.aimSlop else { return }
                track.mode = .aiming
                return move(&track, &events)
            }
            let moved = distance(track.position, in: cell) - track.anchor
            guard abs(moved) >= Self.slop else { return }
            // Start counting here, so the value does not jump by the slop.
            track.anchor += moved
            track.mode = .sliding

        case .aiming:
            guard let cell = track.control.flatMap({ layout[$0] }) else { return }
            let tile = PadSize(width: cell.frame.width * pad.width, height: cell.frame.height * pad.height)
            let slot = desk.slot(from: cell.frame.within(track.start), to: cell.frame.within(track.position), on: tile)
            guard slot != track.slot else { return }
            track.slot = slot
            events.append(.aim(cell.id, slot))

        case .sliding:
            guard let cell = track.control.flatMap({ layout[$0] }) else { return }
            let now = distance(track.position, in: cell)
            if case .slider = cell.control.kind {
                track.speed = speed(at: track.position, from: cell)
                guard now != track.anchor else { return }
                events.append(.slide(cell.id, (now - track.anchor) / length(of: cell) * track.speed))
                track.anchor = now
            } else {
                let every = cell.control.every
                while abs(now - track.anchor) >= every {
                    let direction = now > track.anchor ? 1 : -1
                    track.anchor += Double(direction) * every
                    events.append(.step(cell.id, direction))
                }
                track.progress = (now - track.anchor) / every
            }
        }
    }

    /// Position along the control, in millimetres. Grows to the right, or upwards if it is vertical.
    /// A list goes down, as it is read.
    private func distance(_ point: Point, in cell: Layout.Cell) -> Double {
        if cell.control.kind == .choose(.list) { return point.y * pad.height }
        return Layout.isVertical(cell.frame, on: pad) ? -point.y * pad.height : point.x * pad.width
    }

    private func length(of cell: Layout.Cell) -> Double {
        Layout.isVertical(cell.frame, on: pad) ? cell.frame.height * pad.height : cell.frame.width * pad.width
    }

    private func speed(at point: Point, from cell: Layout.Cell) -> Double {
        let frame = cell.frame
        let away = Layout.isVertical(frame, on: pad)
            ? max(frame.x - point.x, point.x - frame.x - frame.width) * pad.width
            : max(frame.y - point.y, point.y - frame.y - frame.height) * pad.height
        return 1 / (1 + max(away - Self.fineMargin, 0) / Self.fineReach)
    }

    private func millimetres(_ a: Point, _ b: Point) -> Double {
        let x = (a.x - b.x) * pad.width, y = (a.y - b.y) * pad.height
        return (x * x + y * y).squareRoot()
    }
}
