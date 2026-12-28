import PadCore
import XCTest
@testable import PadbarKit

@MainActor
final class EditorModelTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("padbar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: folder) }

    private let text = #"""
    { "layout": ["vol a b", "vol c ."],
      "controls": {
        "vol": { "slider": "volume" }, "a": { "button": { "media": "next" } },
        "b": { "button": { "page": "Extra" } }, "c": { "button": { "keys": "cmd+c" } } },
      "pages": [
        { "name": "Safari", "apps": ["com.apple.Safari"], "layout": ["vol a x"], "controls": { "x": { "button": { "keys": "cmd+t" } } } },
        { "name": "Extra", "layout": ["b2 ."], "controls": { "b2": { "button": { "page": "All apps" } } } } ] }
    """#

    private func model(_ text: String? = nil) throws -> EditorModel {
        let url = folder.appendingPathComponent("config.json")
        try Data((text ?? self.text).utf8).write(to: url)
        return EditorModel(file: try ConfigFile(url: url))
    }

    private let pause = GalleryItem.all.first { $0.title == "Pause" }!

    private func onDisk(_ model: EditorModel) throws -> Config { try Config(json: Data(contentsOf: model.file.url)) }

    func testEveryChangeIsSavedAndUndone() throws {
        let m = try model(), start = m.config
        XCTAssertTrue(m.add(pause, at: (2, 1)))
        XCTAssertEqual(m.selection, "pause")
        XCTAssertEqual(try onDisk(m), m.config)
        m.update("pause") { $0.label = "Stop" }
        m.removeSelected()
        XCTAssertNil(m.page.grid["pause"])
        XCTAssertNil(m.page.controls["pause"])
        m.undo(); XCTAssertEqual(m.page.controls["pause"]?.label, "Stop")
        m.undo(); m.undo()
        XCTAssertEqual(m.config, start)
        XCTAssertEqual(try onDisk(m), start)
        m.redo()
        XCTAssertNotNil(m.page.grid["pause"])
    }

    func testTypingUndoesTogether() throws {
        let m = try model()
        for name in ["N", "No", "Not", "Note"] { m.update("a", merging: "label") { $0.label = name } }
        XCTAssertEqual(m.config.general.controls["a"]?.label, "Note")
        m.undo()
        XCTAssertEqual(m.config.general.controls["a"]?.label, "a")
        XCTAssertFalse(m.canUndo)
    }

    func testAddingWithoutRoomMakesARow() throws {
        let m = try model()
        m.add(pause); m.add(pause)
        XCTAssertEqual(m.page.grid.rows, 3)
        XCTAssertEqual(m.page.grid["pause-2"], .init(column: 0, row: 2))
        XCTAssertFalse(m.add(pause, at: (0, 0)), "taken")
    }

    func testAppPagesInheritUntilChanged() throws {
        let m = try model()
        m.pageName = "Safari"
        XCTAssertTrue(m.isInherited("a"))
        m.update("a") { $0.label = "Other" }
        XCTAssertFalse(m.isInherited("a"))
        XCTAssertTrue(m.hasOwnVersion("a"))
        XCTAssertEqual(m.config.general.controls["a"]?.label, "a", "the general one stays")
        m.backToGeneral("a")
        XCTAssertTrue(m.isInherited("a"))
        XCTAssertFalse(m.isInherited("x"))
    }

    func testRemovingAControlOthersInheritKeepsIt() throws {
        let m = try model()
        m.selection = "vol"
        m.removeSelected()
        XCTAssertNil(m.page.grid["vol"])
        XCTAssertNotNil(m.config.general.controls["vol"], "Safari still uses it")
        m.selection = "c"
        m.removeSelected()
        XCTAssertNil(m.config.general.controls["c"])
    }

    func testPages() throws {
        let m = try model()
        m.addPage(app: "com.apple.Safari", name: "Safari")
        XCTAssertEqual(m.pageName, "Safari", "goes to the one there is")
        m.addPage(app: "com.apple.Notes", name: "Notes")
        XCTAssertEqual(m.page.apps, ["com.apple.Notes"])
        XCTAssertEqual(m.page.grid, m.config.general.grid)
        XCTAssertTrue(m.page.controls.isEmpty, "all inherited")

        m.pageName = "Extra"
        m.renamePage(to: "More")
        XCTAssertEqual(m.pageName, "More")
        XCTAssertEqual(m.config.general.controls["b"]?.kind, .button(.page("More")))
        m.renamePage(to: "Safari")
        XCTAssertEqual(m.pageName, "More", "the name is taken")
        m.removePage()
        XCTAssertNil(m.config[page: "More"])
        XCTAssertNil(m.config.general.grid["b"], "the button that led to it goes too")
        XCTAssertEqual(m.pageName, Config.generalName)
        m.undo()
        XCTAssertNotNil(m.config[page: "More"])
        XCTAssertNotNil(m.config.general.grid["b"])
    }

    func testKeyboard() throws {
        let m = try model()
        m.nudge(1, 0, resizing: false)
        XCTAssertEqual(m.selection, "vol", "with nothing selected, the arrows select")
        m.selection = "c"
        m.nudge(1, 0, resizing: false)
        XCTAssertEqual(m.page.grid["c"], .init(column: 2, row: 1))
        m.nudge(0, -1, resizing: false)
        XCTAssertEqual(m.page.grid["c"], .init(column: 2, row: 0))
        XCTAssertEqual(m.page.grid["b"], .init(column: 2, row: 1), "they changed places")
        m.selection = "vol"
        m.nudge(1, 0, resizing: false)
        XCTAssertEqual(m.page.grid["a"], .init(column: 0, row: 0, width: 1, height: 2))
    }

    func testAFileWithMistakesIsNotOverwritten() throws {
        let m = try model()
        let broken = Data("{ \"layout\": [".utf8)
        try broken.write(to: m.file.url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 5)], ofItemAtPath: m.file.url.path)
        m.reload()
        XCTAssertNotNil(m.problem)
        m.update("a") { $0.label = "x" }
        XCTAssertEqual(try Data(contentsOf: m.file.url), broken)
        m.discardFile()
        XCTAssertNil(m.problem)
        XCTAssertEqual(try onDisk(m), m.config)
    }

    func testEditsByHandAreReadAndCanBeUndone() throws {
        let m = try model()
        try Data(text.replacingOccurrences(of: "cmd+c", with: "cmd+v").utf8).write(to: m.file.url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 5)], ofItemAtPath: m.file.url.path)
        m.reload()
        XCTAssertEqual(m.config.general.controls["c"]?.kind, .button(.keys(try KeyCombo("cmd+v"))))
        m.undo()
        XCTAssertEqual(m.config.general.controls["c"]?.kind, .button(.keys(try KeyCombo("cmd+c"))))
    }

    /// The editor asks every second while it is open.
    func testAskingForThePermissionRedrawsNothing() throws {
        let model = try model()
        model.refreshPermission()
        var redraws = 0
        let watcher = model.objectWillChange.sink { redraws += 1 }
        model.refreshPermission()
        XCTAssertEqual(redraws, 0)
        watcher.cancel()
    }

    /// All of it can be added to a page, saved and read again.
    func testTheWholeGalleryFits() throws {
        for item in GalleryItem.all {
            let m = try model()
            XCTAssertTrue(m.add(item), item.title)
            XCTAssertEqual(try onDisk(m).general.controls[m.selection ?? ""], item.control, item.title)
        }
    }

    func testTheFirstConfigHasOnlyTheAppsThereAre() throws {
        let config = try Config(json: Data(text.utf8))
        XCTAssertEqual(ConfigFile.first(from: config) { $0 == "com.apple.Safari" }, config)
        XCTAssertEqual(ConfigFile.first(from: config) { _ in false }.pages.map(\.name), [Config.generalName, "Extra"], "a page without an app stays")
    }

    func testSavingKeepsTheLink() throws {
        let real = folder.appendingPathComponent("repo.json"), link = folder.appendingPathComponent("link.json")
        try Data(text.utf8).write(to: real)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let m = EditorModel(file: try ConfigFile(url: link))
        m.update("a") { $0.label = "New" }
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), real.path)
        XCTAssertTrue(try String(contentsOf: real, encoding: .utf8).contains("New"))
    }
}
