import AppKit
import PadCore
import SwiftUI
import XCTest
@testable import PadbarKit

/// The pictures of the README and the website, with made-up content. `scripts/pictures.sh` makes them.
@MainActor
final class WebsitePictures: ScreenTestCase {
    private var place: String { get throws {
        try ProcessInfo.processInfo.environment["PADBAR_PICTURES"] ?? { throw XCTSkip("only when they are asked for") }()
    } }

    func testPanels() throws {
        let folder = try place, config = try defaultConfig()
        for (name, page, focus) in [("panel", Config.generalName, nil), ("browser", "Browser", "tabs"), ("list", "T3 Code", "threads"), ("teams", "Teams", nil)] as [(String, String, String?)] {
            let layout = try config.layout(of: XCTUnwrap(config[page: page]))
            let model = HUDModel.sample(config, layout)
            model.focus = focus
            if focus != nil || page != Config.generalName { model.fingers = [] }
            model.states["brightness"] = TileState(value: 0.82, text: "82")
            model.states["volume"] = TileState(value: 0.45, text: "45")
            model.states["warmth"] = TileState(value: 0.3, text: "30")
            model.states["song"] = TileState(value: 0.38, text: "1:24", rest: "−2:17", title: "Slow Sunday", artist: "The Paper Boats", player: Player(isPlaying: true, hasNext: true, hasPrevious: true))
            if let id = layout.cells.first(where: { $0.control.kind == .choose(.tabs) })?.id { model.states[id] = TileState(chooser: Chooser(.tabs, items: Self.tabs, index: 1)) }
            if let id = layout.cells.first(where: { $0.control.kind == .choose(.list) })?.id {
                model.states[id] = TileState(chooser: Chooser(.list, items: page == "Teams" ? Self.chats : Self.threads, index: 1))
            }
            for (theme, scheme) in [("dark", ColorScheme.dark), ("light", .light)] {
                let view = PanelView(model: model).padding(44).background(Wallpaper(isLight: scheme == .light)).environment(\.colorScheme, scheme)
                XCTAssertTrue(Snapshot.take(view, to: "\(folder)/\(name)-\(theme).png"))
                // What a link to the website shows, almost twice as wide as high.
                if name == "panel", theme == "dark" { XCTAssertTrue(Snapshot.take(PanelView(model: model).padding(.horizontal, 120).padding(.vertical, 40).background(Wallpaper(isLight: false)), to: "\(folder)/link.png")) }
            }
        }
    }

    func testEditor() throws {
        let folder = try place
        lookInFront()
        for (theme, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            let (editor, window, _) = try openEditor(defaultConfig())
            window.appearance = NSAppearance(named: appearance)
            window.setContentSize(NSSize(width: 1040, height: 680))
            editor.model.selection = "warmth"
            Snapshot.show(window)
            RunLoop.main.run(until: .now + 0.5)
            window.makeFirstResponder(nil)
            RunLoop.main.run(until: .now + 0.5)
            XCTAssertTrue(Snapshot.take(window, to: "\(folder)/editor-\(theme).png"))
            window.orderOut(nil)
        }
    }

    /// Every window looks like the one in front, without taking that place from anyone.
    private func lookInFront() {
        let yes: @convention(block) (NSWindow) -> Bool = { _ in true }
        for name in ["isKeyWindow", "isMainWindow", "hasKeyAppearance", "hasMainAppearance"] {
            guard let method = class_getInstanceMethod(NSWindow.self, Selector(name)) else { continue }
            method_setImplementation(method, imp_implementationWithBlock(yes))
        }
    }

    private static let chats: [Chooser.Item] = [("Design review", "2"), ("Ana Ruiz", ""), ("Launch week", ""), ("Tom Baker", ""), ("Weekly sync", ""), ("Support", "")]
        .enumerated().map { .init(id: $0.offset, name: $0.element.0, detail: $0.element.1, picture: .page(nil)) }
    private static let threads: [Chooser.Item] = [("Fix the checkout", "Working · shop"), ("Dark mode for the docs", "3m · website"), ("Faster search", "2h · api"), ("Upgrade the database", "1d · api"), ("New onboarding", "2d · shop")]
        .enumerated().map { .init(id: $0.offset, name: $0.element.0, detail: $0.element.1, picture: .page(nil)) }

    private static let tabs: [Chooser.Item] = [("Trail map", NSColor.systemGreen), ("Sourdough for beginners", .systemOrange), ("Inbox (3)", .systemBlue), ("Flights to Lisbon", .systemTeal)]
        .enumerated().map { .init(id: $0.offset, name: $0.element.0, picture: .page(page($0.element.1))) }

    /// A web page, more or less.
    private static func page(_ colour: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 360, height: 200), flipped: true) { area in
            NSColor(white: 0.97, alpha: 1).setFill(); area.fill()
            colour.setFill(); NSRect(x: 0, y: 0, width: 360, height: 92).fill()
            NSColor.white.withAlphaComponent(0.92).setFill()
            NSBezierPath(roundedRect: NSRect(x: 24, y: 26, width: 170, height: 16), xRadius: 5, yRadius: 5).fill()
            NSBezierPath(roundedRect: NSRect(x: 24, y: 52, width: 110, height: 10), xRadius: 4, yRadius: 4).fill()
            for column in 0..<3 {
                let x = 24 + Double(column) * 108
                colour.withAlphaComponent(0.25).setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: 110, width: 96, height: 46), xRadius: 6, yRadius: 6).fill()
                NSColor(white: 0.75, alpha: 1).setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: 164, width: 80, height: 7), xRadius: 3, yRadius: 3).fill()
                NSBezierPath(roundedRect: NSRect(x: x, y: 178, width: 56, height: 7), xRadius: 3, yRadius: 3).fill()
            }
            return true
        }
    }
}

private struct Wallpaper: View {
    let isLight: Bool
    var body: some View { Backdrop().overlay(Color.white.opacity(isLight ? 0.45 : 0)) }
}
