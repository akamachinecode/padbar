import CTrackpad
import Foundation
import PadCore

/// What is playing, in any app.
struct NowPlaying: Equatable, Sendable {
    let title: String?
    let artist: String?
    /// Nil in a live stream, which has no end.
    let duration: Double?
    /// Of the moment in `time`: it goes on by itself while it plays.
    private(set) var position: Double
    private(set) var time = Trackpad.now
    private(set) var isPlaying: Bool
    /// A single video has neither.
    let hasNext: Bool, hasPrevious: Bool

    /// Where it is now.
    var elapsed: Double { min(position + (isPlaying ? Trackpad.now - time : 0), duration ?? .infinity) }

    /// Since macOS 15.4 only Apple's own programs may ask, so `osascript` does it. Takes about 0.15 s.
    static func read() async -> NowPlaying? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: ask()) }
        }
    }

    mutating func seek(to seconds: Double) {
        position = min(max(seconds, 0), duration ?? .infinity)
        time = Trackpad.now
        _ = PBSeek(position)
    }

    /// Goes only to what is playing. The keys of the keyboard would open Music when nothing is.
    /// Returns false if the player has nothing to do.
    mutating func press(_ key: Action.MediaKey) -> Bool {
        switch key {
        case .playPause:
            (position, time) = (elapsed, Trackpad.now)
            isPlaying.toggle()
            return PBMediaCommand(2)
        case .next where hasNext: return PBMediaCommand(4)
        case .previous where hasPrevious: return PBMediaCommand(5)
        case .next, .previous:
            guard duration != nil else { return false }
            seek(to: elapsed + (key == .next ? Self.skip : -Self.skip))
            return true
        }
    }

    /// What next and previous do in a single video, in seconds. The same as in YouTube.
    static let skip = 10.0

    private struct Answer: Decodable { let title, artist: String?; let duration, elapsed, rate, age: Double?; let isPlaying: Bool?; let commands: [Int]? }

    private static func ask() -> NowPlaying? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return NowPlaying(data)
    }

    /// From what the script prints. Nil when nothing is playing.
    init?(_ data: Data) {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        title = answer.title
        artist = answer.artist
        duration = answer.duration.flatMap { $0 > 0 ? $0 : nil }
        guard title != nil || duration != nil else { return nil }
        // The position is the one of the last time the player reported it.
        let now = (answer.elapsed ?? 0) + (answer.age ?? 0) * (answer.rate ?? 0)
        position = min(max(now, 0), duration ?? .infinity)
        isPlaying = answer.isPlaying ?? false
        hasNext = answer.commands?.contains(4) == true
        hasPrevious = answer.commands?.contains(5) == true
    }

    /// Short on purpose: some security software does not let a command run when an argument is too long
    /// for it to check, somewhere over a thousand characters.
    static let script = """
        ObjC.import('Foundation');
        function run() {
          $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
          const request = $.NSClassFromString('MRNowPlayingRequest'), item = request.localNowPlayingItem;
          if (!item || item.isNil() || item.nowPlayingInfo.isNil()) return '{}';
          const get = key => ObjC.unwrap(item.nowPlayingInfo.valueForKey('kMRMediaRemoteNowPlayingInfo' + key));
          const since = get('Timestamp'), commands = ObjC.unwrap(request.localSupportedCommands) || [];
          return JSON.stringify({
            title: get('Title'), artist: get('Artist'), duration: get('Duration'), elapsed: get('ElapsedTime'), rate: get('PlaybackRate'),
            age: since ? (Date.now() - since) / 1000 : 0, isPlaying: request.localIsPlaying,
            commands: commands.filter(one => one.isEnabled).map(one => one.command),
          });
        }
        """
}
