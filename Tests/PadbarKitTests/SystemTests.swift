import CoreAudio
import CTrackpad
import PadCore
import XCTest
@testable import PadbarKit

/// The messages to other devices and apps, without sending them anywhere.
final class SystemTests: XCTestCase {
    /// Checked against the ones m1ddc and MonitorControl send.
    func testMonitorMessages() {
        var ask = [UInt8](repeating: 0, count: 4), set = [UInt8](repeating: 0, count: 6)
        PBMonitorAskMessage(0x10, &ask)
        XCTAssertEqual(ask, [0x82, 0x01, 0x10, 0x6E ^ 0x51 ^ 0x82 ^ 0x01 ^ 0x10])
        PBMonitorSetMessage(0x10, 300, &set)
        XCTAssertEqual(set, [0x84, 0x03, 0x10, 0x01, 0x2C, 0x6E ^ 0x51 ^ 0x84 ^ 0x03 ^ 0x10 ^ 0x01 ^ 0x2C])
    }

    func testMonitorAnswers() {
        func read(_ bytes: [UInt8]) -> (UInt16, UInt16)? {
            var value: UInt16 = 0, max: UInt16 = 0
            return PBMonitorReadAnswer(bytes, 0x10, &value, &max) ? (value, max) : nil
        }
        var good: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x32, 0]
        good[10] = good.dropLast().reduce(0x50, ^)
        XCTAssertEqual(read(good)?.0, 50)
        XCTAssertEqual(read(good)?.1, 100)
        for (place, wrong) in [(3, 0x01), (4, 0x12), (9, 0x33), (0, 0x00)] as [(Int, UInt8)] {
            var bad = good
            bad[place] = wrong
            XCTAssertNil(read(bad), "byte \(place)")
        }
        XCTAssertNil(read([UInt8](repeating: 0, count: 11)))
    }

    /// Two displays of the same model, one on HDMI and the other on DisplayPort.
    func testTheSoundOfADisplay() {
        let hdmi = "30AEB162-0101-0101-2D20-0103803C2278", port = "30AEB162-0101-0101-2D20-0104A53C2278"
        XCTAssertTrue(Monitor.isSame(hdmi, "30aeb162-0000-0000-2d20-0103803c2278"))
        XCTAssertFalse(Monitor.isSame(port, "30AEB162-0000-0000-2D20-0103803C2278"))
        XCTAssertFalse(Monitor.isSame(hdmi, "BuiltInSpeakerDevice"))
    }

    func testDevicesLookLikeThemselves() {
        func icon(_ name: String, _ transport: UInt32) -> String { AudioDevice.icon(name: name, transport: transport, isInput: false) }
        XCTAssertEqual(icon("Ana’s AirPods Pro", kAudioDeviceTransportTypeBluetooth), "airpods.pro")
        XCTAssertEqual(icon("Bose QC35 II", kAudioDeviceTransportTypeBluetooth), "headphones")
        XCTAssertEqual(icon("JBL Xtreme 2", kAudioDeviceTransportTypeBluetooth), "hifispeaker.fill")
        XCTAssertEqual(icon("LG", kAudioDeviceTransportTypeDisplayPort), "display")
        for name in ["airpods.pro", "airpods.max", "airpods.gen3", "headphones", "hifispeaker.fill", "display", "macbook", "airplay.audio", "waveform", "iphone"] {
            XCTAssertTrue(Symbol.exists(name), name)
        }
        for item in GalleryItem.all { XCTAssertTrue(Symbol.exists(item.control.icon), item.title) }
    }

    /// Sent to this very process, which needs no permission and stands in for the music app.
    @MainActor
    func testMusicVolume() async throws {
        let app = MusicApp()
        let manager = NSAppleEventManager.shared()
        for verb in ["getd", "setd"] {
            manager.setEventHandler(app, andSelector: #selector(MusicApp.answer(_:reply:)), forEventClass: MusicVolume.code("core"), andEventID: MusicVolume.code(verb))
        }
        defer { for verb in ["getd", "setd"] { manager.removeEventHandler(forEventClass: MusicVolume.code("core"), andEventID: MusicVolume.code(verb)) } }
        let me = MusicVolume.Player(pid: getpid(), name: "Me")
        XCTAssertEqual(MusicVolume.read(me), 0.4)
        MusicVolume.write(0.73, to: me)
        let deadline = Date() + 3
        while app.volume == 40, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(app.volume, 73)
        XCTAssertEqual(app.asked, MusicVolume.code("pVol"))
    }

    private final class MusicApp: NSObject {
        var volume: Int32 = 40
        var asked: OSType = 0
        @objc func answer(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
            asked = event.paramDescriptor(forKeyword: MusicVolume.code("----"))?.forKeyword(MusicVolume.code("seld"))?.typeCodeValue ?? 0
            if let new = event.paramDescriptor(forKeyword: MusicVolume.code("data")) { volume = new.int32Value }
            reply.setParam(NSAppleEventDescriptor(int32: volume), forKeyword: MusicVolume.code("----"))
        }
    }
}
