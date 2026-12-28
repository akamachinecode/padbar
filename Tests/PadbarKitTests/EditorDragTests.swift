import AppKit
import PadCore
import SwiftUI
import XCTest
@testable import PadbarKit

@MainActor
final class EditorDragTests: ScreenTestCase {
    /// Moves a pointer of its own over the map; the real one stays where it is. The map is alone in
    /// its window: inside the editor, one that is not in front keeps the clicks for itself.
    func testDraggingOnTheMap() throws {
        let model = try openEditor().0.model
        let content = FirstClick(rootView: PadMap(model: model).frame(width: 700, height: 700 * model.pad.height / model.pad.width))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: content.fittingSize), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = content
        window.alphaValue = 0.02
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        func wait(_ time: Double = 0.05) {
            let end = Date(timeIntervalSinceNow: time)
            while let event = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
        }
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        wait(0.4)
        let map = content.bounds.insetBy(dx: PadMap.inset, dy: PadMap.inset)

        func send(_ type: NSEvent.EventType, _ x: Double, _ y: Double) throws {
            let event = NSEvent.mouseEvent(
                with: type, location: NSPoint(x: x, y: content.bounds.height - y), modifierFlags: [], timestamp: Trackpad.now,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )
            // Through the queue of the app: SwiftUI ignores what does not come from there.
            NSApp.postEvent(try XCTUnwrap(event), atStart: false)
            wait()
        }
        func drag(_ from: (Double, Double), _ to: (Double, Double)) throws {
            try send(.leftMouseDown, from.0, from.1)
            for step in 1...6 {
                let t = Double(step) / 6
                try send(.leftMouseDragged, from.0 + (to.0 - from.0) * t, from.1 + (to.1 - from.1) * t)
            }
            try send(.leftMouseUp, to.0, to.1)
        }
        /// Columns and rows, with decimals, into points of the window.
        func at(_ column: Double, _ row: Double) -> (Double, Double) {
            let grid = model.page.grid
            return (map.minX + column / Double(grid.columns) * map.width, map.minY + row / Double(grid.rows) * map.height)
        }

        // A click selects.
        try drag(at(1.5, 4.5), at(1.5, 4.5))
        XCTAssertEqual(model.selection, "mic")
        XCTAssertFalse(model.canUndo)

        // Dragging one over another swaps them.
        try drag(at(1.5, 3.5), at(3.5, 3.5))
        XCTAssertEqual(model.page.grid["warmth"], .init(column: 3, row: 3, width: 2))
        XCTAssertEqual(model.page.grid["music"], .init(column: 1, row: 3, width: 2))
        model.undo()

        // Dragging an edge inwards makes it smaller and leaves empty cells.
        try drag(at(4.95, 2.5), at(2.95, 2.5))
        XCTAssertEqual(model.page.grid["song"], .init(column: 1, row: 2, width: 2))

        // A click on an empty cell offers what can go there, and changes nothing yet.
        let before = model.config
        try drag(at(4.5, 2.5), at(4.5, 2.5))
        XCTAssertNil(model.selection)
        XCTAssertEqual(model.config, before)
    }
}

/// Takes the clicks also when another app is in front, as it is whenever someone uses the Mac meanwhile.
private final class FirstClick<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
