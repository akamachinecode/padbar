import AppKit
import PadCore
import XCTest
@testable import PadbarKit

@MainActor
final class EditorScreenTests: ScreenTestCase {
    func testEditor() throws {
        let (editor, window, url) = try openEditor()
        let model = editor.model
        if takesShots { Snapshot.show(window) }
        defer { window.orderOut(nil) }

        func shot(_ name: String) throws {
            RunLoop.main.run(until: .now + 0.5)
            try check(window, "editor-\(name)")
        }
        try shot("page")
        try check(Gallery { _ in }, "gallery")
        for id in ["volume", "output", "window", "mic"] { model.selection = id; try shot(id) }
        model.fingersMoved(to: [Point(0.4, 0.4)])
        model.pageName = "Helium"; try shot("helium")
        model.selection = "tabs"; try shot("tabs")
        model.selection = "brightness"; try shot("inherited")
        model.showsSettings = true; try shot("settings")
        model.showsSettings = false
        model.pageName = Config.generalName
        XCTAssertGreaterThan(window.contentMinSize.width, 900)
        window.setContentSize(window.contentMinSize)
        try shot("smallest")
        try Data("{ broken".utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date() + 5], ofItemAtPath: url.path)
        model.reload(); try shot("error")
        // The warning once asked for a letter per line, and pushed everything out of the window.
        let content = try XCTUnwrap(window.contentView)
        XCTAssertLessThanOrEqual(content.fittingSize.height, window.contentMinSize.height + 1)
        func tallest(_ view: NSView) -> CGFloat { view.subviews.filter { !($0 is NSScrollView) }.map(tallest).reduce(view is NSSplitView ? view.frame.height : 0, max) }
        XCTAssertLessThanOrEqual(tallest(content), content.frame.height + 1)
    }
}
