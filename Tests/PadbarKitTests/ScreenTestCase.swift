import AppKit
import PadCore
import SwiftUI
import XCTest
@testable import PadbarKit

/// Configs to draw, and a way to look at what is drawn.
@MainActor
class ScreenTestCase: XCTestCase {
    /// The one a new user gets.
    func defaultConfig(_ language: String = "en") throws -> Config {
        try Config(json: Data(contentsOf: URL(fileURLWithPath: #filePath + "/../../../Resources/\(language).lproj/config.json").standardizedFileURL))
    }

    /// One of each, and always the same.
    func config() throws -> Config { try Config(json: Data(Self.text.utf8)) }

    private static let text = #"""
        {
          "hold": "rightCmd",
          "holdDelay": 0.15,
          "latch": true,
          "haptics": 0.6,
          "view": "panel",
          "width": 560,
          "layout": [
            "brightness  window  window  window  window  volume",
            "brightness  window  window  window  window  volume",
            "brightness  song  song  song  song  volume",
            "brightness  warmth  warmth  music   music   volume",
            "brightness  mic    output   output   output   volume"
          ],
          "controls": {
            "brightness": { "slider": "screens", "label": "Brightness", "icon": "sun.max.fill", "color": "yellow" },
            "window": { "place": "window", "label": "Window", "icon": "macwindow" },
            "volume": { "slider": "volume", "label": "Volume", "icon": "speaker.wave.2.fill", "color": "blue" },
            "song": { "slider": "track", "label": "Now playing", "icon": "music.note" },
            "warmth": { "slider": "warmth", "label": "Warmth", "icon": "sun.horizon.fill", "color": "orange" },
            "music": { "slider": "music", "label": "Music", "icon": "music.note", "color": "pink" },
            "mic": { "button": { "toggle": "micMute" }, "label": "Mic", "icon": "mic.fill" },
            "output": { "choose": "output", "every": 12, "label": "Output", "icon": "hifispeaker.fill" }
          },
          "pages": [
            {
              "name": "Helium",
              "apps": ["net.imput.helium"],
              "layout": [
                "brightness  window   window   window   window   volume",
                "brightness  window   window   window   window   volume",
                "brightness  tabs  tabs  tabs  tabs  volume",
                "brightness  song   song   song   song   volume",
                "brightness  mic     output    output    output    volume"
              ],
              "controls": {
                "tabs": { "steps": { "back": { "keys": "shift+ctrl+tab" }, "forward": { "keys": "ctrl+tab" } }, "every": 12, "label": "Tabs", "icon": "rectangle.on.rectangle" }
              }
            }
          ]
        }
        """#

    /// Lays it out and draws it, which is where it would crash. Glass, and what it holds, only exist
    /// on the screen: with PADBAR_SHOTS=folder it is photographed there, and looked at.
    func check(_ view: some View, _ name: String) throws {
        let host = NSHostingView(rootView: view.fixedSize())
        host.frame.size = host.fittingSize
        XCTAssertGreaterThan(host.fittingSize.width, 100, name)
        _ = try draw(host)
        if let path = shot(name) { try check(XCTUnwrap(Snapshot.take(view.padding(30).background(Backdrop()), to: path) ? NSImage(contentsOfFile: path) : nil), name) }
    }

    func check(_ window: NSWindow, _ name: String) throws {
        try check(draw(XCTUnwrap(window.contentView?.superview)), name)
        if let path = shot(name) { XCTAssertTrue(Snapshot.take(window, to: path), name) }
    }

    private func draw(_ view: NSView) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    private func check(_ image: NSImage, _ name: String) throws { try check(XCTUnwrap(image.representations.first as? NSBitmapImageRep), name) }

    var takesShots: Bool { shot("") != nil }
    private func shot(_ name: String) -> String? { ProcessInfo.processInfo.environment["PADBAR_SHOTS"].map { "\($0)/\(name).png" } }

    /// Fails when it is a flat colour.
    private func check(_ bitmap: NSBitmapImageRep, _ name: String) throws {
        var colours: Set<UInt32> = []
        for x in stride(from: 0, to: bitmap.pixelsWide, by: 7) {
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 7) {
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                colours.insert(UInt32(c.redComponent * 255) << 16 | UInt32(c.greenComponent * 255) << 8 | UInt32(c.blueComponent * 255))
            }
        }
        XCTAssertGreaterThan(colours.count, 8, name)
    }

    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("padbar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: folder) }

    func openEditor(_ shown: Config? = nil) throws -> (EditorWindow, NSWindow, URL) {
        let url = folder.appendingPathComponent("config.json")
        try Data((shown ?? config()).json.utf8).write(to: url)
        let file = try ConfigFile(url: url)
        let editor = EditorWindow(file: file, controller: Controller(file: file, showsPanel: false, perform: { _ in }))
        let window = editor.makeWindow()
        return (editor, window, url)
    }
}
