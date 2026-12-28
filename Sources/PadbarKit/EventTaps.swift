import AppKit
import PadCore

/// Marks the events Padbar sends, so it does not react to its own shortcuts.
let ownEventMark: Int64 = 0x70616462

/// Two taps: a light one that is always on and watches the held key, and one that swallows the
/// pointer, on only while the pad is open. Keeping them apart means the pointer never goes through
/// Padbar in normal use.
@MainActor
final class EventTaps {
    enum Input {
        case flags(KeyFlags)
        case key(KeyCombo?)
        case click
    }

    /// What a mouse does while the pad is open.
    enum Pointer: Equatable {
        case move(Double, Double)
        case down, up
        /// Notches of the wheel, positive away from the hand or to the right.
        case scroll(Double)
    }

    /// Returns true to keep the event for itself. Only keys can be kept.
    var onInput: ((Input) -> Bool)?
    var onPointer: ((Pointer) -> Void)?
    /// Lets the scroll and the gestures of macOS through while the pointer is blocked. The value is
    /// the held key, which is taken off them: with it, a scroll would be a zoom in many apps.
    var passesGestures: KeyFlags?
    private var watcher: CFMachPort?
    private var blocker: CFMachPort?
    private var anchor: CGPoint?

    /// Needs the Accessibility permission; without it macOS hands out no taps.
    func start() -> Bool {
        watcher = makeTap([.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown], at: .tailAppendEventTap) { taps, type, event in
            switch type {
            case .flagsChanged:
                _ = taps.onInput?(.flags(KeyFlags(rawValue: event.flags.rawValue)))
                return true
            case .keyDown:
                let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
                return taps.onInput?(.key(KeyCombo(keyCode: code, flags: KeyFlags(rawValue: event.flags.rawValue)))) != true
            default:
                _ = taps.onInput?(.click)
                return true
            }
        }
        blocker = makeTap(Self.pointerEvents, at: .headInsertEventTap) { taps, type, event in
            if let held = taps.passesGestures, Self.gestureEvents.contains(type.rawValue) {
                event.flags.subtract(CGEventFlags(rawValue: held.rawValue))
                return true
            }
            if let pointer = Self.pointer(type, event) { taps.onPointer?(pointer) }
            taps.holdPointer(event.location)
            return false
        }
        if let blocker { CGEvent.tapEnable(tap: blocker, enable: false) }
        return watcher != nil && blocker != nil
    }

    func blockPointer(_ block: Bool) {
        guard let blocker else { return }
        if block {
            anchor = CGEvent(source: nil)?.location
            CGAssociateMouseAndMouseCursorPosition(0)
            CGEvent.tapEnable(tap: blocker, enable: true)
        } else {
            CGEvent.tapEnable(tap: blocker, enable: false)
            CGAssociateMouseAndMouseCursorPosition(1)
            anchor = nil
            passesGestures = nil
        }
    }

    /// Dropping a move event does not always stop the cursor itself, so put it back if it drifts.
    private func holdPointer(_ location: CGPoint) {
        guard let anchor, hypot(location.x - anchor.x, location.y - anchor.y) > 1 else { return }
        CGWarpMouseCursorPosition(anchor)
    }

    static func pointer(_ type: CGEventType, _ event: CGEvent) -> Pointer? {
        switch type {
        case .leftMouseDown: return .down
        case .leftMouseUp: return .up
        case .mouseMoved, .leftMouseDragged:
            return .move(event.getDoubleValueField(.mouseEventDeltaX), event.getDoubleValueField(.mouseEventDeltaY))
        case .scrollWheel:
            // Fingers on a surface scroll in phases; a wheel does not.
            guard event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0,
                  event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0 else { return nil }
            // A wheel with smooth scrolling reports points: ten to a line, as AppKit counts them.
            let isSmooth = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            let up = isSmooth ? event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1) / 10 : event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
            let left = isSmooth ? event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2) / 10 : event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
            // "Natural" scrolling turns the wheel round; here up is always more.
            let isInverted = NSEvent(cgEvent: event)?.isDirectionInvertedFromDevice == true
            let lines = (up - left) * (isInverted ? -1 : 1)
            // macOS speeds up a fast wheel far beyond what a slider needs.
            return lines == 0 ? nil : .scroll(min(max(lines, -4), 4))
        default: return nil
        }
    }

    // MARK: - Taps

    /// Returns false to swallow the event.
    private typealias Handler = @MainActor (EventTaps, CGEventType, CGEvent) -> Bool

    @MainActor
    private final class Context {
        unowned let taps: EventTaps
        let handler: Handler
        var tap: CFMachPort?
        /// Only the blocker is meant to be off at times.
        let isEnabled: @MainActor (EventTaps) -> Bool
        init(taps: EventTaps, handler: @escaping Handler, isEnabled: @escaping @MainActor (EventTaps) -> Bool) {
            self.taps = taps; self.handler = handler; self.isEnabled = isEnabled
        }

        /// Returns false to swallow the event.
        func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
            // macOS turns a tap off if it ever answers late.
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap, isEnabled(taps) { CGEvent.tapEnable(tap: tap, enable: true) }
                return true
            }
            if event.getIntegerValueField(.eventSourceUserData) == ownEventMark { return true }
            return handler(taps, type, event)
        }
    }
    private var contexts: [Context] = []

    private func makeTap(_ types: [CGEventType], at place: CGEventTapPlacement, handler: @escaping Handler) -> CFMachPort? {
        makeTap(types.reduce(0) { $0 | 1 << UInt64($1.rawValue) }, at: place, handler: handler)
    }

    private func makeTap(_ mask: CGEventMask, at place: CGEventTapPlacement, handler: @escaping Handler) -> CFMachPort? {
        let blocks = place == .headInsertEventTap
        let context = Context(taps: self, handler: handler) { !blocks || $0.anchor != nil }
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: place, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, info in
                let context = Unmanaged<Context>.fromOpaque(info!).takeUnretainedValue()
                // The tap's source is on the main run loop.
                let passes = MainActor.assumeIsolated { context.receive(type, event) }
                return passes ? Unmanaged.passUnretained(event) : nil
            },
            userInfo: Unmanaged.passUnretained(context).toOpaque()
        )
        guard let tap else { return nil }
        context.tap = tap
        contexts.append(context)
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        return tap
    }

    /// Scroll, rotate, zoom and swipe.
    private static let gestureEvents: Set<UInt32> = [18, 19, 20, 22, 29, 30, 31, 32]

    /// Moves, clicks, drags and scroll, plus the gesture events without a public name (18–20 rotate,
    /// begin and end; 29–34 gesture, dock swipe, swipe, smart zoom, quick look and pressure).
    private static let pointerEvents: CGEventMask = {
        let types: [UInt64] = [1, 2, 3, 4, 5, 6, 7, 18, 19, 20, 22, 25, 26, 27, 29, 30, 31, 32, 33, 34]
        return types.reduce(0) { $0 | 1 << $1 }
    }()
}
