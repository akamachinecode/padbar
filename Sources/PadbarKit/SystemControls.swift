import AppKit
import PadCore

/// The volume of Spotify or Music alone, so a song can go down without touching the rest.
enum MusicVolume {
    struct Player: Equatable, Sendable { let pid: pid_t, name: String }

    static var player: Player? {
        for id in ["com.spotify.client", "com.apple.Music"] {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                return Player(pid: app.processIdentifier, name: app.localizedName ?? tr("Music"))
            }
        }
        return nil
    }

    /// Both wait for the app, so not on the main thread. The first time, macOS asks for permission.
    static func read(_ player: Player) -> Double? {
        (try? event("getd", to: player.pid).sendEvent(options: .waitForReply, timeout: 60))?
            .paramDescriptor(forKeyword: code("----")).map { min(max(Double($0.int32Value) / 100, 0), 1) }
    }

    static func write(_ value: Double, to player: Player) {
        let event = event("setd", to: player.pid)
        event.setParam(NSAppleEventDescriptor(int32: Int32((value * 100).rounded())), forKeyword: code("data"))
        _ = try? event.sendEvent(options: .noReply, timeout: 1)
    }

    /// `get sound volume` or `set sound volume to`, without the cost of a script.
    private static func event(_ verb: String, to pid: pid_t) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: code("core"), eventID: code(verb), targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
        let property = NSAppleEventDescriptor.record()
        property.setDescriptor(NSAppleEventDescriptor(typeCode: code("prop")), forKeyword: code("want"))
        property.setDescriptor(NSAppleEventDescriptor(enumCode: code("prop")), forKeyword: code("form"))
        property.setDescriptor(NSAppleEventDescriptor(typeCode: code("pVol")), forKeyword: code("seld"))
        property.setDescriptor(.null(), forKeyword: code("from"))
        event.setParam(property.coerce(toDescriptorType: code("obj ")) ?? property, forKeyword: code("----"))
        return event
    }

    static func code(_ text: String) -> FourCharCode { text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
}

/// Reads and writes values away from the main thread, one at a time. Setting the volume takes
/// longer than a touch frame, so while one is being written only the newest waits.
final class LatestWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "padbar.writer", qos: .userInteractive)
    private let lock = NSLock()
    private var pending: (() -> Void)?

    func write(_ work: @escaping () -> Void) {
        lock.withLock { pending = work }
        queue.async { [self] in
            let work = lock.withLock { let work = pending; pending = nil; return work }
            work?()
        }
    }

    /// After what is being written, so what is read is up to date.
    func read<T: Sendable>(_ work: @escaping @Sendable () -> T, then finish: @escaping @MainActor (T) -> Void) {
        queue.async {
            let result = work()
            DispatchQueue.main.async { finish(result) }
        }
    }
}

/// Runs a command line with the user's PATH (launchd starts apps with a bare one).
enum Shell {
    private static let path = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    static func run(_ command: String, value: Int? = nil, then finish: (@MainActor (String) -> Void)? = nil) {
        run("/bin/zsh", ["-c", command], value: value, then: finish)
    }

    static func run(_ program: String, _ arguments: [String], value: Int? = nil, then finish: (@MainActor (String) -> Void)? = nil) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = path
        environment["VALUE"] = value.map(String.init)
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardInput = FileHandle.nullDevice
        let name = arguments.last ?? program
        DispatchQueue.global(qos: .userInitiated).async {
            var text = ""
            do {
                try process.run()
                text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                process.waitUntilExit()
                if process.terminationStatus != 0 { log("“\(name)” ended with \(process.terminationStatus)") }
            } catch { log("“\(name)”: \(error.localizedDescription)") }
            if let finish { DispatchQueue.main.async { finish(text) } }
        }
    }

    /// Waits for what a program answers, and gives up on one that takes too long. Not for the main queue.
    static func output(_ program: String, _ arguments: [String], within limit: Double = 3) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [program] + arguments
        process.environment = ProcessInfo.processInfo.environment.merging(["PATH": path]) { $1 }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let end = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + limit, execute: end)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        end.cancel()
        return process.terminationStatus == 0 ? data : nil
    }
}

func log(_ message: String) {
    FileHandle.standardError.write(Data("\(Date().formatted(.iso8601)) \(message)\n".utf8))
}
