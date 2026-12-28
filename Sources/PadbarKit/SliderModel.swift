import Foundation
import PadCore

/// Keeps the value of one slider while the pad is open.
@MainActor
final class SliderModel {
    let target: SliderTarget
    private(set) var value: Double?
    private(set) var track: NowPlaying?
    /// Replaces the label: the song, or the app that plays it.
    private(set) var title: String?
    /// The screens it moves, with the brightness each had when it opened. The first one is the one shown.
    private var screens: [(way: Brightness, start: Double, writer: LatestWriter)] = []
    private var player: MusicVolume.Player?
    /// The display that makes the sound, when the sound device has no volume.
    private var speaker: Monitor?
    private var changed: @MainActor () -> Void = {}
    /// A finger is moving it, so what is read has to wait.
    private var isMoving = false
    private var isRunning = false
    private var pending: Int?
    private let writer = LatestWriter()

    init(target: SliderTarget) { self.target = target }

    /// What to write next to the slider: a percentage, or the time of the song.
    var text: String? {
        guard let value else { return nil }
        return track?.duration.map { Self.time(value * $0) } ?? "\(Int((value * 100).rounded()))"
    }

    /// Songs only: what is left of it.
    var rest: String? {
        guard let value, let duration = track?.duration else { return nil }
        return "−" + Self.time((1 - value) * duration)
    }

    private static func time(_ seconds: Double) -> String {
        let seconds = Int(seconds)
        return seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// Reads the current value. Some answer later, through `changed`.
    func refresh(_ changed: @escaping @MainActor () -> Void) {
        self.changed = changed
        switch target {
        case .volume:
            value = AudioDevice.output?.volume
            guard value == nil, AudioDevice.output?.isDisplay == true else { return }
            let sound = AudioDevice.output?.uid
            writer.read({ Monitor.withVolume(sound: sound) }) { [weak self] found in
                self?.speaker = found?.monitor
                self?.value = found?.volume
                changed()
            }
        case .mic: value = AudioDevice.input?.volume
        case .brightness, .screens:
            let mine = Brightness.display
            let displays = target == .screens ? [mine] + Brightness.displays.filter { $0 != mine } : [mine]
            Task { [weak self] in
                let found = await Brightness.read(displays)
                self?.screens = found.map { ($0.way, $0.value, LatestWriter()) }
                self?.value = found.first?.value
                changed()
            }
        case .keyboard: value = KeyboardLight.value
        case .warmth: value = Warmth.value
        case .music:
            guard let player = MusicVolume.player else { return }
            self.player = player
            title = player.name
            writer.read({ MusicVolume.read(player) }) { [weak self] in self?.value = $0; changed() }
        case .track:
            Task { [weak self] in
                let track = await NowPlaying.read()
                guard let self, !isMoving else { return }
                self.track = track
                title = track?.title
                follow()
                changed()
            }
        case .shell(let get, _):
            Shell.run(get) { [weak self] text in
                let number = text.split(whereSeparator: { $0.isWhitespace || $0 == "%" }).first.flatMap { Double($0) }
                self?.value = number.map { min(max($0 / 100, 0), 1) }
                changed()
            }
        }
    }

    enum Bump { case none, step, end }

    /// Says what to feel: a step at each sixteenth, like the volume keys, and a stop at the ends.
    func move(by delta: Double) -> Bump {
        guard let old = value else { return .none }
        let new = min(max(old + delta, 0), 1)
        guard new != old else { return .none }
        value = new
        isMoving = true
        write(new)
        if new == 0 || new == 1 { return .end }
        return Int(old * 16) != Int(new * 16) ? .step : .none
    }

    /// The finger lifted. A song jumps only now: seeking on the way would stutter.
    func commit() {
        if isMoving, let value, let duration = track?.duration { track?.seek(to: value * duration) }
        isMoving = false
    }

    /// Songs only: moves on with the time.
    func follow() {
        guard target == .track, !isMoving else { return }
        value = track.flatMap { track in track.duration.map { track.elapsed / $0 } }
    }

    /// Songs only. Returns false if there is nothing to do.
    func press(_ key: Action.MediaKey) -> Bool {
        let isDone = track?.press(key) == true
        follow()
        return isDone
    }

    private func write(_ new: Double) {
        switch target {
        case .volume:
            if let speaker {
                return writer.write { [weak self] in
                    guard !speaker.writeChecking(Monitor.volume, new) else { return }
                    Task { @MainActor in self?.value = nil; self?.changed() }
                }
            }
            let device = AudioDevice.output
            writer.write {
                device?.volume = new
                if new > 0, device?.isMuted == true { device?.isMuted = false }
            }
        case .mic:
            let device = AudioDevice.input
            writer.write { device?.volume = new }
        case .brightness, .screens:
            guard let first = screens.first else { return }
            // In proportion, so that a display kept dimmer than the others stays so.
            for screen in screens {
                let value = first.start > 0 ? min(screen.start * new / first.start, 1) : new
                screen.writer.write { screen.way.write(value) }
            }
        case .keyboard: KeyboardLight.value = new
        case .warmth: writer.write { Warmth.value = new }
        case .music: if let player { writer.write { MusicVolume.write(new, to: player) } }
        case .track: break
        case .shell(_, let set): run(set, Int((new * 100).rounded()))
        }
    }

    /// One command at a time: while it runs, only the latest value waits.
    private func run(_ command: String, _ number: Int) {
        guard !isRunning else { pending = number; return }
        isRunning = true
        Shell.run(command, value: number) { [weak self] _ in
            guard let self else { return }
            isRunning = false
            let next = pending
            pending = nil
            if let next, next != number { run(command, next) }
        }
    }
}
