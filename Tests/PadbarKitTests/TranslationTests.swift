import XCTest

/// Reads the source, as the compiler does not say when a text has no translation.
final class TranslationTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath + "/../../..").standardizedFileURL

    func testEveryTextHasSpanish() throws {
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/es.lproj/Localizable.strings"))
        let table = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
        let value = #/\\\((?:[^()]|\([^()]*\))*\)/#, gap = #/%(@|lld)/#
        // A value inside a text is a %@ or a %lld in the table, and the order can change: %2$@.
        for (english, spanish) in table {
            XCTAssertEqual(english.matches(of: gap).count, spanish.matches(of: #/%(\d\$)?(@|lld)/#).count, english)
        }
        let translated = Set(table.keys.map { $0.replacing(gap, with: "%") })
        var used: Set<String> = []
        for file in try XCTUnwrap(FileManager.default.enumerator(at: root.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)) {
            guard let file = file as? URL, file.pathExtension == "swift" else { continue }
            for call in try String(contentsOf: file, encoding: .utf8).matches(of: #/\btr\("((?:[^"\\]|\\\((?:[^()]|\([^()]*\))*\)|\\.)*)"/#) {
                used.insert(String(call.1).replacing(value, with: "%").replacing("\\n", with: "\n").replacing("\\\"", with: "\""))
            }
        }
        XCTAssertGreaterThan(used.count, 200)
        XCTAssertEqual(used.subtracting(translated).sorted(), [], "without Spanish")
        XCTAssertEqual(translated.subtracting(used).sorted(), [], "no longer used")
    }
}
