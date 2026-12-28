import AppKit
import PadCore

/// The config on disk. It is read again whenever the file changes, and written by the editor.
@MainActor
final class ConfigFile {
    private(set) var config: Config
    /// Why the last edit made by hand could not be used; the previous config stays in place.
    private(set) var problem: String?
    let url: URL
    private var modified: Date?

    convenience init() throws {
        let environment = ProcessInfo.processInfo.environment["PADBAR_CONFIG"]
        let personal = URL(fileURLWithPath: environment ?? NSHomeDirectory() + "/.config/padbar/config.json")
        let bundled = Bundle.main.url(forResource: "config", withExtension: "json")
        if environment == nil, let bundled, !FileManager.default.fileExists(atPath: personal.path) {
            try FileManager.default.createDirectory(at: personal.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(Self.first(from: Self.read(bundled)).json.utf8).write(to: personal)
        }
        try self.init(url: personal, fallback: bundled)
    }

    /// The first config: the one in the app, without the pages of apps that are not on this Mac.
    static func first(
        from bundled: Config, isInstalled: (String) -> Bool = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
    ) -> Config {
        var config = bundled
        for page in bundled.pages where !page.apps.isEmpty && !page.apps.contains(where: isInstalled) { config[page: page.name] = nil }
        return config
    }

    /// `fallback` keeps the app working, showing what is wrong, when the file cannot be read.
    init(url: URL, fallback: URL? = nil) throws {
        self.url = url
        do {
            config = try Self.read(url)
        } catch {
            guard let fallback else { throw error }
            config = try Self.read(fallback)
            problem = "\(url.lastPathComponent): \(error)"
        }
        modified = modificationDate
    }

    /// Returns true if there is something new.
    @discardableResult
    func reloadIfChanged() -> Bool {
        let date = modificationDate
        guard date != modified else { return false }
        modified = date
        do {
            config = try Self.read(url)
            problem = nil
        } catch {
            problem = "\(url.lastPathComponent): \(error)"
            log(problem!)
        }
        return true
    }

    /// Replaces the file, which also discards an edit by hand that could not be used.
    func save(_ new: Config) throws {
        config = new
        problem = nil
        // Writing over a link would replace it with a copy.
        try Data(new.json.utf8).write(to: target, options: .atomic)
        modified = modificationDate
    }

    private static func read(_ url: URL) throws -> Config { try Config(json: Data(contentsOf: url)) }

    /// The real file: the path in ~/.config can be a link, for example into a repo of dotfiles.
    private var target: URL { url.resolvingSymlinksInPath() }

    private var modificationDate: Date? {
        try? FileManager.default.attributesOfItem(atPath: target.path)[.modificationDate] as? Date
    }
}
