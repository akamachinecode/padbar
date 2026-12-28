import Foundation
import XCTest
@testable import PadCore

final class ConfigTests: XCTestCase {
    /// The one a new user gets, in each language.
    private func defaultConfig(_ language: String) throws -> (config: Config, text: String) {
        let file = URL(fileURLWithPath: #filePath + "/../../../Resources/\(language).lproj/config.json").standardizedFileURL
        let data = try Data(contentsOf: file)
        return (try Config(json: data), String(decoding: data, as: UTF8.self))
    }

    private func load(_ text: String) throws -> Config { try Config(json: Data(text.utf8)) }

    private func error(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        do {
            _ = try load(text)
            XCTFail("expected an error", file: file, line: line)
            return ""
        } catch { return "\(error)" }
    }

    func testDefaultConfigLoadsAndIsWrittenAsIs() throws {
        for language in ["en", "es"] {
            let (config, text) = try defaultConfig(language)
            let layout = try config.layout(of: config.general)
            XCTAssertEqual(layout["volume"]?.control.kind, .slider(.volume))
            XCTAssertEqual(config.json, text, "the file in the repo is exactly what the editor would save")
            for page in config.pages { XCTAssertNoThrow(try config.layout(of: page)) }
        }
    }

    func testDefaultConfigsOnlyDifferInTheirNames() throws {
        func bare(_ language: String) throws -> [Page] {
            try defaultConfig(language).config.pages.map { page in
                var page = page
                page.name = page.apps.first ?? ""
                for id in page.controls.keys { page.controls[id]?.label = "" }
                return page
            }
        }
        XCTAssertEqual(try bare("en"), try bare("es"))
    }

    func testEverythingSurvivesARoundTrip() throws {
        let config = try load(#"""
        {
          // Comments are fine when it is edited by hand.
          hold: "ctrl+option", holdDelay: 0.3, latch: false, haptics: 0.25, view: "mini", width: 700,
          layout: ["a b c", "d e f", "g h ."],
          controls: {
            a: { slider: { get: "echo \"1\"", set: "x\\y $VALUE" }, label: "Odd \"yes\"", color: "cyan" },
            b: { button: { type: "line\nwith ñ" }, closes: true },
            c: { steps: { back: { system: "desktop" }, forward: { shortcut: "My shortcut" } }, every: 7.5 },
            d: { choose: "apps", icon: "square" },
            e: { draw: [{ shape: "circle", do: { page: "Other" } }, { name: "Mine", samples: [[0, 0, 50, 100, 100, 0]], do: { shell: "ls" } }] },
            f: { slider: "track" }, g: { place: "window" }, h: { button: { open: "~/Desktop" } },
          },
          pages: [
            { name: "Other", layout: ["a x"], controls: { x: { button: { keys: "cmd+shift+4" } } } },
            { name: "Web", apps: ["com.apple.Safari"], layout: ["a b"] },
          ],
        }
        """#)
        XCTAssertEqual(try load(config.json), config)
        XCTAssertEqual(try load(config.json).json, config.json)
        XCTAssertTrue(config.json.contains(#""b": { "button": { "type": "line\nwith ñ" }, "closes": true },"#))
    }

    func testPagesInheritTheGeneralControls() throws {
        let config = try load(#"""
        { layout: ["vol a"], controls: { vol: { slider: "volume" }, a: { button: { media: "next" } } },
          pages: [{ name: "Safari", apps: ["com.apple.Safari"], layout: ["a vol"], controls: { a: { button: { keys: "cmd+t" } } } }] }
        """#)
        let safari = config.page(forApp: "com.apple.Safari")
        XCTAssertEqual(safari.name, "Safari")
        XCTAssertEqual(config.page(forApp: "com.apple.Notes"), config.general)
        XCTAssertEqual(config.page(forApp: nil), config.general)
        let layout = try config.layout(of: safari)
        XCTAssertEqual(layout["vol"]?.control.kind, .slider(.volume))
        XCTAssertEqual(layout["a"]?.control.kind, .button(.keys(try KeyCombo("cmd+t"))))
        XCTAssertEqual(layout["vol"]?.frame, Rect(x: 0.5, y: 0, width: 0.5, height: 1))
    }

    func testMistakesAreExplained() {
        XCTAssertTrue(error(#"{layout: ["a b", "a"], controls: {}}"#).contains("row 2"))
        XCTAssertTrue(error(#"{layout: ["a"], controls: {}}"#).contains("“a” is not in controls"))
        XCTAssertTrue(error(#"{layout: ["a b", "b a"], controls: {a: {slider: "volume"}, b: {slider: "mic"}}}"#).contains("rectangle"))
        XCTAssertTrue(error(#"{layout: ["a"], controls: {a: {slider: "volum"}}}"#).contains("no slider “volum”"))
        XCTAssertTrue(error(#"{layout: ["a"], controls: {a: {button: {keys: "cmd+ñu"}}}}"#).contains("ñu"))
        XCTAssertTrue(error(#"{layout: ["a"], controls: {a: {slider: "volume", button: {open: "x"}}}}"#).contains("only one"))
        XCTAssertTrue(error(#"{layout: ["a"], controls: {a: {slider: "volume", colour: "x"}}}"#).contains("“colour”"))
        XCTAssertTrue(error(#"{layout: ["a"], controls: {a: {slider: "volume", color: "reddish"}}}"#).contains("“reddish” is not a colour"))
        XCTAssertTrue(error(#"{hold: "hyper", layout: ["a"], controls: {a: {slider: "volume"}}}"#).contains("“hyper”"))
        XCTAssertTrue(error(#"{layout: ["a"], controls: {a: {choose: "printer"}}}"#).contains("apps, output, input"))
        XCTAssertTrue(error(#"{layout: ["a"], controls: {a: {place: "dock"}}}"#).contains("“dock”"))
        XCTAssertTrue(error(#"{view: "big", layout: ["a"], controls: {a: {slider: "volume"}}}"#).contains("panel, mini"))
        XCTAssertTrue(error(#"{layout: ["a"], controls: {a: {button: {page: "Nowhere"}}}}"#).contains("“Nowhere”"))
        XCTAssertTrue(error(#"{layout: ["a"], controls: {a: {draw: [{shape: "star", do: {open: "x"}}]}}}"#).contains("“star”"))
        XCTAssertTrue(error(#"{layout: ["a"], controls: {a: {slider: "volume"}}, pages: [{name: "P", layout: ["z"]}]}"#).contains("P: "))
        XCTAssertTrue(error("{layout: [").contains("JSON"))
    }

    func testKeyCombos() throws {
        let shot = try KeyCombo("cmd+shift+4")
        XCTAssertEqual(shot.keyCode, 21)
        XCTAssertEqual(shot.flags, [.command, .shift])
        XCTAssertEqual(shot.symbols, "⇧⌘4")
        XCTAssertEqual(try KeyCombo("ctrl+left").flags, [.control, .fn, .numericPad])
        XCTAssertEqual(try KeyCombo("f5").flags, [.fn])
        XCTAssertEqual(try KeyCombo("cmd+f").flags, [.command])
        XCTAssertThrowsError(try KeyCombo("cmd+shift"))
        XCTAssertThrowsError(try KeyCombo("a+b"))
        for text in ["cmd+shift+4", "ctrl+left", "f5", "option+space", "return", "escape", "cmd+shift+option+ctrl+a"] {
            XCTAssertEqual(try KeyCombo(try KeyCombo(text).text), try KeyCombo(text), text)
        }
        XCTAssertEqual(KeyCombo(keyCode: 123, flags: [.command, .fn, .numericPad]), try KeyCombo("cmd+left"))
        XCTAssertNil(KeyCombo(keyCode: 200, flags: []))
    }
}
