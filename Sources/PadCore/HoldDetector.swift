/// Decides when the held modifier opens and closes the pad.
///
/// The pad opens only after the modifier alone has been down for a moment, so shortcuts that use the
/// same key keep working. Any key press closes it until the modifier is released. Two quick taps keep
/// it open with nothing held.
public struct HoldDetector: Sendable {
    public enum State: Equatable, Sendable {
        case idle
        /// The modifier is down; waiting for the delay.
        case armed
        case open
        /// Open without holding anything, until the next tap.
        case latched
        /// The modifier is still down, but it already did something else.
        case spent
    }

    /// Longest pause between the two taps, in seconds.
    static let tapGap = 0.35

    public private(set) var state: State = .idle
    public let keys: HoldKeys
    public var latches: Bool
    private var lastTap: Double?

    public init(keys: HoldKeys, latches: Bool = false) { self.keys = keys; self.latches = latches }

    public var isOpen: Bool { state == .open || state == .latched }

    /// `time` in seconds, from any origin.
    public mutating func flagsChanged(_ flags: KeyFlags, at time: Double) {
        let families = flags.intersection(.families)
        if state == .latched {
            // Any modifier could be the start of a shortcut; only the pad's own key closes it.
            if keys.matches(flags) { state = .spent }
        } else if keys.matches(flags) {
            if state == .idle { state = .armed }
        } else if families.isEmpty {
            let wasTap = state == .armed
            state = .idle
            guard wasTap, latches else { return }
            if let lastTap, time - lastTap <= Self.tapGap {
                state = .latched
                self.lastTap = nil
            } else {
                lastTap = time
            }
        } else if state != .idle {
            state = .spent
        } else if !flags.isDisjoint(with: keys.families) {
            // Part of a longer combination, pressed one key at a time: still waiting.
            state = families.isSubset(of: keys.families) ? .idle : .spent
        }
    }

    /// A key or mouse button went down.
    public mutating func interrupted() {
        lastTap = nil
        if state == .armed || state == .open { state = .spent }
    }

    /// Closes the pad, however it was opened.
    public mutating func close() {
        interrupted()
        if state == .latched { state = .idle }
    }

    /// The delay passed. Returns true if the pad opens now.
    public mutating func delayPassed() -> Bool {
        guard state == .armed else { return false }
        lastTap = nil
        state = .open
        return true
    }
}
