import AppKit
import PadCore
import SwiftUI
import XCTest
@testable import PadbarKit

@MainActor
final class PanelTests: ScreenTestCase {
    func testPanels() throws {
        for (name, config) in [("en", try defaultConfig()), ("es", try defaultConfig("es")), ("each", try config())] {
            for page in config.pages {
                try check(PanelView(model: .sample(config, try config.layout(of: page))), "\(name)-\(page.name)")
            }
        }
    }

    /// The song big and small: a video, a live stream and nothing at all.
    func testSong() throws {
        let config = try defaultConfig()
        let video = TileState(value: 0.3, text: "18:04", rest: "−42:19", title: "A video with a name so long that it does not fit in a single line of the panel", artist: "A channel", player: Player(isPlaying: true))
        let album = TileState(value: 0.6, text: "2:04", rest: "−1:19", title: "A song", artist: "A band", player: Player(hasNext: true, hasPrevious: true))
        for (name, state) in [("video", video), ("list", album), ("live", TileState(title: "Music to focus, live", artist: "A channel", player: Player(isPlaying: true, canSkip: false))), ("nothing", TileState())] {
            for page in config.pages.prefix(2) {
                let model = HUDModel.sample(config, try config.layout(of: page))
                model.fingers = []
                model.states["song"] = state
                if name == "video" { model.focus = "song/playPause" }
                if name == "list" { model.fingers = Self.finger(on: "song/next", model) }
                try check(PanelView(model: model), "song-\(name)-\(page.name)")
            }
        }
    }

    /// Some tabs with their picture and some not seen yet, on the panel and on its own.
    func testTabs() throws {
        let config = try defaultConfig()
        let page = try XCTUnwrap(config[page: "Browser"]), layout = try config.layout(of: page)
        let id = try XCTUnwrap(layout.cells.first { $0.control.kind == .choose(.tabs) }?.id)
        func picture(_ colour: NSColor) -> NSImage {
            NSImage(size: NSSize(width: 360, height: 200), flipped: true) { area in
                colour.setFill(); area.fill()
                NSColor.white.setFill(); NSRect(x: 30, y: 25, width: 200, height: 24).fill(); NSRect(x: 30, y: 70, width: 300, height: 90).fill()
                return true
            }
        }
        let items: [Chooser.Item] = [
            .init(id: 1, name: "Inbox", picture: .page(picture(.systemBlue))), .init(id: 2, name: "A page you have not seen yet", picture: .page(nil)),
            .init(id: 3, name: "A video with a name so long that it does not fit in a single line of the panel - YouTube", picture: .page(picture(.systemRed))),
            .init(id: 4, name: "Documentation", picture: .page(picture(.systemGreen))), .init(id: 5, name: "Other", picture: .page(nil)),
        ]
        for (name, index, focus) in [("middle", 2, true), ("first", 0, false), ("no-picture", 1, true)] {
            let model = HUDModel.sample(config, layout)
            model.fingers = []
            model.focus = focus ? id : nil
            model.states[id] = TileState(chooser: Chooser(.tabs, items: items, index: index))
            try check(PanelView(model: model), "tabs-\(name)")
            if focus { try check(MiniView(model: model), "mini-tabs-\(name)") }
        }
        // Not every browser lists them.
        let model = HUDModel.sample(config, layout)
        model.states[id] = TileState(chooser: Chooser(.tabs, items: []))
        try check(PanelView(model: model), "tabs-none")
    }

    func testAPageNotDrawnYetIsNoPicture() throws {
        func image(_ draw: (NSRect) -> Void) throws -> CGImage {
            let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 360, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            defer { NSGraphicsContext.current = nil }
            NSColor.darkGray.setFill()
            NSRect(x: 0, y: 0, width: 360, height: 200).fill()
            draw(NSRect(x: 40, y: 40, width: 60, height: 12))
            return try XCTUnwrap(bitmap.cgImage)
        }
        XCTAssertTrue(PageView.isBlank(try image { _ in }))
        XCTAssertFalse(PageView.isBlank(try image { NSColor.white.setFill(); $0.fill() }))
    }

    func testTabTitles() {
        let titles = ["Video", "Video - YouTube", "Video", "Videos", "A very long tit…"]
        func selected(_ window: String, marked: Int? = nil) -> Int? { AppList.selected(titles, window: window, marked: marked) }
        XCTAssertEqual(selected("Video - YouTube - Helium", marked: 0), 1, "the mark comes late")
        XCTAssertEqual(selected("Videos - Helium", marked: 0), 3)
        XCTAssertEqual(selected("Video - Helium", marked: 2), 2, "two with the same title")
        XCTAssertEqual(selected("Video - Helium", marked: 3), 0)
        XCTAssertEqual(selected("A very long title - Helium", marked: 0), 4)
        XCTAssertEqual(selected("Something else", marked: 3), 3)
        XCTAssertNil(selected("Something else"))
        XCTAssertTrue(PageView.isPrivate("Bank - Helium (Incognito)"))
        XCTAssertTrue(PageView.isPrivate("Bank - Google Chrome (Incógnito)"))
        XCTAssertFalse(PageView.isPrivate("Bank - Helium"))
        XCTAssertTrue(PageView.isPrivate("Bank — Zen Browser Private Browsing"))
        XCTAssertEqual(selected("Videos — Zen Browser"), 3)
        XCTAssertEqual(selected("Videos"), 3)
        XCTAssertEqual(selected("Videos (Channel) - Team - Slack"), 3)
        XCTAssertEqual(selected("Chat | Videos"), 3, "Teams puts what it is first")
        XCTAssertEqual(selected("Chat | Videos | Microsoft Teams"), 3)
        XCTAssertNil(selected("Chat | Videos by someone else"))
        XCTAssertEqual(AppList.selected(["Videos", "Chat | Videos"], window: "Chat | Videos - Helium", marked: nil), 1, "the whole title goes first")
        XCTAssertNil(AppList.selected(["", "a"], window: "", marked: nil), "a window without a title is none of them")
    }

    /// Few and many, with one in use and with none.
    func testLists() throws {
        let config = try defaultConfig()
        let page = try XCTUnwrap(config[page: "T3 Code"]), layout = try config.layout(of: page)
        let id = try XCTUnwrap(layout.cells.first { $0.control.kind == .choose(.list) }?.id)
        let few: [Chooser.Item] = [
            .init(id: 1, name: "Fix the checkout", detail: "Working · shop", picture: .page(nil)),
            .init(id: 2, name: "A thread with a name so long that there is no way it fits in the panel", detail: "12m · mail-server", picture: .page(nil)),
            .init(id: 3, name: "Ideas", picture: .page(nil)),
        ]
        let many = (1...40).map { Chooser.Item(id: $0, name: "Thread \($0)", detail: "project", picture: .page(nil)) }
        for (name, items, start, steps) in [("few", few, 0, 1), ("many", many, 20, 2), ("end", many, 39, 0), ("none-in-use", few, nil, 0)] as [(String, [Chooser.Item], Int?, Int)] {
            var chooser = Chooser(.list, items: items, index: start)
            _ = chooser.move(by: steps)
            let model = HUDModel.sample(config, layout)
            model.fingers = []
            model.focus = name == "few" ? id : nil
            model.states[id] = TileState(chooser: chooser)
            try check(PanelView(model: model), "list-\(name)")
            if model.focus != nil { try check(MiniView(model: model), "mini-list-\(name)") }
        }
    }

    func testWithNoneInUseNothingIsChosenYet() {
        var chooser = Chooser(.list, items: [.init(id: 1, name: "a", picture: .page(nil)), .init(id: 2, name: "b", picture: .page(nil))], index: nil)
        XCTAssertFalse(chooser.isMoved)
        XCTAssertNil(chooser.chosen)
        XCTAssertTrue(chooser.move(by: 1))
        XCTAssertEqual(chooser.chosen?.id, 1)
        XCTAssertTrue(chooser.isMoved)
    }

    func testWhatArdiaSays() throws {
        func tab(_ id: String, _ rest: String = "") -> String { #"{"type":"tab","id":"\#(id)","title":"Page \#(id)","url":"https://example.com"\#(rest)}"# }
        let space = #"{"shown":true,"activeTab":"c","topApps":[\#(tab("a"))],"pinned":[],"tabs":[{"type":"group","id":"g","label":"Group","items":[\#(tab("b", #","asleep":true"#)),\#(tab("c", #","customTitle":"My own""#))]},\#(tab("d"))]}"#
        func read(_ focused: Bool) -> AppList? {
            Ardia.list(Data(#"{"windows":[{"focused":\#(focused),"spaces":[{"shown":false,"activeTab":"z","topApps":[],"pinned":[],"tabs":[\#(tab("z"))]},\#(space)]}]}"#.utf8))
        }
        let list = try XCTUnwrap(read(true))
        XCTAssertEqual(list.items.map(\.name), ["Page a", "Page b", "My own", "Page d"])
        XCTAssertEqual(list.selected, 2)
        XCTAssertEqual(list.items.map { $0.picture != nil }, [true, false, true, true], "a sleeping tab is left alone")
        XCTAssertNil(read(false), "a private window is in front")
        XCTAssertNil(Ardia.list(Data("no".utf8)))
    }

    func testWhatPortplaneSays() throws {
        func server(_ id: String, _ state: String, _ url: String) -> String { #"{"id":"\#(id)","label":"web","project":"shop","state":"\#(state)","url":\#(url)}"# }
        let text = #"{"apps":[\#(server("a", "on", #""https://a.localhost""#)),\#(server("b", "off", #""https://b.localhost""#)),\#(server("c", "on", "null")),\#(server("d", "on", #""file:///etc/hosts""#))]}"#
        let list = try XCTUnwrap(Portplane.list(Data(text.utf8)))
        XCTAssertEqual(list.items.map(\.id), ["a"], "only what runs and opens in a browser")
        XCTAssertEqual([list.items[0].name, list.items[0].detail], ["shop", "web"])
        XCTAssertNil(list.selected)
    }

    func testAProgramThatHangsIsLeft() {
        let start = Date()
        XCTAssertNil(Shell.output("sleep", ["20"], within: 0.3))
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
        XCTAssertEqual(Shell.output("echo", ["hello"]), Data("hello\n".utf8))
        XCTAssertNil(Shell.output("no-such-program", []))
    }

    func testChoosingWhileTheTabsAreReadAgain() {
        func item(_ id: Int, _ name: String = "") -> Chooser.Item { .init(id: id, name: name, picture: .page(nil)) }
        var chooser = Chooser(.tabs, items: [item(1), item(2), item(3)], index: 0)
        let named = Chooser(.tabs, items: [item(1, "a"), item(2, "b"), item(3, "c")], index: 0)
        XCTAssertEqual(chooser.updated(to: named), named)
        XCTAssertTrue(chooser.move(by: 1))
        XCTAssertEqual(chooser.updated(to: named).chosen, item(2, "b"))
        XCTAssertTrue(chooser.updated(to: named).isMoved)
        XCTAssertEqual(chooser.updated(to: Chooser(.tabs, items: [item(9)])), chooser, "a list that changed waits for the choice")
    }

    private static func finger(on id: String, _ model: HUDModel) -> [Engine.Finger] {
        var engine = Engine(layout: model.layout, pad: model.pad)
        _ = engine.update([.init(id: 0, position: model.layout[id]!.frame.center)], at: 1)
        return engine.fingers
    }

    func testReadingWhatPlays() throws {
        func read(_ text: String) -> NowPlaying? { NowPlaying(Data(text.utf8)) }
        let video = try XCTUnwrap(read(#"{"title":"a","artist":"b","duration":100,"elapsed":20,"rate":1,"age":5}"#))
        XCTAssertEqual([video.duration, video.position], [100, 25])
        XCTAssertEqual(read(#"{"title":"a","duration":100,"elapsed":99,"rate":1,"age":50}"#)?.position, 100)
        let live = try XCTUnwrap(read(#"{"title":"a","artist":null,"duration":null,"elapsed":20,"rate":1,"age":5}"#))
        XCTAssertNil(live.duration)
        XCTAssertEqual(live.title, "a")
        XCTAssertNil(read("{}"))
        XCTAssertLessThan(NowPlaying.script.utf8.count, 1000, "some security software would block it")
        XCTAssertFalse(video.hasNext || video.hasPrevious || video.isPlaying)
        let list = try XCTUnwrap(read(#"{"title":"a","duration":100,"elapsed":20,"rate":1,"age":0,"isPlaying":true,"commands":[0,1,2,4,24]}"#))
        XCTAssertEqual([list.hasNext, list.hasPrevious, list.isPlaying], [true, false, true])
        XCTAssertGreaterThanOrEqual(list.elapsed, 20)
        XCTAssertEqual(Player(isPlaying: true, hasNext: true).icon(.next), "forward.fill")
        XCTAssertEqual(Player(isPlaying: true, hasNext: true).icon(.previous), "gobackward.10")
        XCTAssertFalse(Player(canSkip: false).isEnabled(.next))
        XCTAssertNil(read(""))
    }

    /// As it looks with the lid closed: something in focus, the mouse over it and nothing playing.
    func testWithoutATrackpad() throws {
        let config = try config(), layout = try config.layout(of: config.general)
        for (name, focus) in [("window", "window"), ("output", "output"), ("brightness", "brightness"), ("warmth", "warmth")] {
            let model = HUDModel.sample(config, layout)
            model.fingers = []
            model.focus = focus
            let row = [-1920.0, 0, 1920].map { Rect(x: $0, y: $0 == 0 ? 190 : 0, width: 1920, height: 1080) }
            model.window = WindowPlace(desk: Desk(focus == "window" || focus == "brightness" ? row : [Rect(x: 0, y: 0, width: 3440, height: 1440)]), screen: 0, frame: Rect(x: 0.2, y: 0.1, width: 0.5, height: 0.7))
            if focus == "window" { model.states[focus]?.slot = Slot(column: 3, width: 3, screen: 1) }
            if focus == "warmth" { model.pointer = layout[focus]?.frame.center; model.states["mic"]?.isOn = true; model.isLatched = true }
            if focus == "brightness" {
                model.states["song"] = TileState(); model.states["music"] = TileState()
                model.problem = "config.json: the file is not valid JSON"
            }
            try check(PanelView(model: model), "no-trackpad-\(name)")
            try check(PanelView(model: model).environment(\.colorScheme, .light), "light-\(name)")
        }
    }

    func testMini() throws {
        var config = try config()
        config.view = .mini
        let layout = try config.layout(of: config.general)
        for id in ["volume", "mic", "output", "window", "song", nil] {
            let model = HUDModel.sample(config, layout)
            model.fingers = []
            model.focus = id
            if id == "window" { model.states["window"]?.slot = Slot(column: 0, width: 3) }
            try check(MiniView(model: model), "mini-\(id ?? "nothing")")
        }
    }
}
