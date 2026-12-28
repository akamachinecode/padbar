import AppKit
import PadCore
import SwiftUI

/// The window that can be placed, as the tile draws it.
struct WindowPlace: Equatable {
    var desk = Desk.single
    var app: NSImage?
    /// Where it is now: its screen and, within it, 0...1.
    var screen: Int?
    var frame = Rect(x: 0, y: 0, width: 1, height: 1)
}

/// Moves the window that was in front when the pad opened, and shows where it will go before.
@MainActor
final class WindowPlacer {
    private let window: AXUIElement
    private let screens: [NSScreen]
    let place: WindowPlace
    private static let preview = Preview()

    /// From left to right, which is the order of the wheel.
    private static var screens: [NSScreen] { NSScreen.screens.sorted { ($0.frame.minX, -$0.frame.maxY) < ($1.frame.minX, -$1.frame.maxY) } }

    static var desk: Desk {
        let all = screens.map { Rect(x: $0.frame.minX, y: -$0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
        return all.isEmpty ? .single : Desk(all)
    }

    /// Nil when there is no window that can be moved, such as one in full screen.
    convenience init?() {
        guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
        self.init(app: front)
    }

    init?(app: NSRunningApplication) {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // A hung app must not hang the pad.
        AXUIElementSetMessagingTimeout(element, 0.25)
        guard let window: AXUIElement = element.read(kAXFocusedWindowAttribute) ?? element.read(kAXMainWindowAttribute),
              (window.read("AXFullScreen") as Bool?) != true,
              let frame = Self.frame(of: window)
        else { return nil }
        var movable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &movable) == .success, movable.boolValue else { return nil }
        let screens = Self.screens
        // The screen that has most of it.
        func share(_ screen: NSScreen) -> CGFloat { let part = screen.frame.intersection(frame); return part.width * part.height }
        guard let index = screens.indices.max(by: { share(screens[$0]) < share(screens[$1]) }) else { return nil }
        self.window = window
        self.screens = screens
        let area = screens[index].visibleFrame
        place = WindowPlace(
            desk: Self.desk, app: app.icon, screen: index,
            frame: Rect(
                x: (frame.minX - area.minX) / area.width, y: (area.maxY - frame.maxY) / area.height,
                width: frame.width / area.width, height: frame.height / area.height
            )
        )
    }

    func preview(_ slot: Slot) { frame(of: slot).map { Self.preview.show($0.insetBy(dx: 6, dy: 6)) } }
    static func hidePreview() { preview.hide() }

    func place(_ slot: Slot) {
        guard let target = frame(of: slot) else { return }
        var origin = CGPoint(x: target.minX, y: Self.top - target.maxY), size = target.size
        guard let position = AXValueCreate(.cgPoint, &origin), let extent = AXValueCreate(.cgSize, &size) else { return }
        // The size first, or a window near the edge is cut to what fits; and again after moving it.
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
    }

    func frame(of slot: Slot) -> NSRect? {
        // A screen can be unplugged while the pad is open.
        guard screens.indices.contains(slot.screen) else { return nil }
        let area = screens[slot.screen].visibleFrame, part = slot.frame
        return NSRect(
            x: area.minX + part.x * area.width, y: area.maxY - (part.y + part.height) * area.height,
            width: part.width * area.width, height: part.height * area.height
        ).integral
    }

    /// Accessibility counts from the top of the first screen, and AppKit from its bottom.
    private static var top: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }

    private static func frame(of window: AXUIElement) -> NSRect? {
        window.frame.map { NSRect(x: $0.minX, y: top - $0.maxY, width: $0.width, height: $0.height) }
    }

    /// A sheet of glass where the window will go, as macOS shows when one is dragged to an edge.
    @MainActor
    private final class Preview {
        private var panel: NSPanel?

        func show(_ frame: NSRect) {
            if let panel {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.16
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().setFrame(frame, display: true)
                }
                return
            }
            let panel = HUDPanel.makePanel()
            // Under the pad, over everything else.
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
            panel.contentView = NSHostingView(rootView: Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 20)))
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
            self.panel = panel
        }

        func hide() {
            panel?.orderOut(nil)
            panel = nil
        }
    }
}
