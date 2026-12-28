import XCTest
@testable import PadCore

final class HoldDetectorTests: XCTestCase {
    private func detector(_ keys: String, latches: Bool = false) throws -> HoldDetector {
        HoldDetector(keys: try HoldKeys(keys), latches: latches)
    }

    func testHoldOpensAndReleaseCloses() throws {
        var d = try detector("fn", latches: true)
        d.flagsChanged(.fn, at: 0)
        XCTAssertEqual(d.state, .armed)
        XCTAssertTrue(d.delayPassed())
        XCTAssertTrue(d.isOpen)
        d.flagsChanged([], at: 0.2)
        XCTAssertEqual(d.state, .idle)
        d.flagsChanged(.fn, at: 0.3)
        d.flagsChanged([], at: 0.35)
        XCTAssertEqual(d.state, .idle, "a hold does not count as the first tap")
    }

    func testShortcutDoesNotOpen() throws {
        var d = try detector("cmd")
        d.flagsChanged([.command, .leftCommand], at: 0)
        d.interrupted()
        XCTAssertFalse(d.delayPassed())
        d.flagsChanged([], at: 1)
        d.flagsChanged([.command, .leftCommand], at: 2)
        XCTAssertTrue(d.delayPassed())
    }

    func testExtraModifierWaitsForFullRelease() throws {
        var d = try detector("fn")
        d.flagsChanged(.fn, at: 0)
        _ = d.delayPassed()
        d.flagsChanged([.fn, .shift], at: 1)
        XCTAssertEqual(d.state, .spent)
        d.flagsChanged(.fn, at: 2)
        XCTAssertEqual(d.state, .spent)
        d.flagsChanged([], at: 3)
        XCTAssertEqual(d.state, .idle)
    }

    func testReleasingAnotherShortcutDoesNotArm() throws {
        var d = try detector("fn")
        d.flagsChanged([.fn, .command], at: 0)
        d.flagsChanged(.fn, at: 1)
        XCTAssertEqual(d.state, .spent)
    }

    func testCombinationPressedOneByOne() throws {
        var d = try detector("ctrl+option")
        d.flagsChanged([.control, .leftControl], at: 0)
        XCTAssertEqual(d.state, .idle)
        d.flagsChanged([.control, .leftControl, .option, .leftOption], at: 1)
        XCTAssertEqual(d.state, .armed)
        XCTAssertTrue(d.delayPassed())
        d.flagsChanged([.option, .leftOption], at: 2)
        XCTAssertFalse(d.isOpen)
    }

    func testTwoTapsKeepItOpenUntilTheNextOne() throws {
        var d = try detector("fn", latches: true)
        for time in [0.0, 0.2] { d.flagsChanged(.fn, at: time); d.flagsChanged([], at: time + 0.05) }
        XCTAssertEqual(d.state, .latched)
        d.interrupted()
        XCTAssertEqual(d.state, .latched, "typing does not close it")
        d.flagsChanged(.shift, at: 1); d.flagsChanged([], at: 1.1)
        XCTAssertEqual(d.state, .latched)
        d.flagsChanged(.fn, at: 2)
        XCTAssertFalse(d.isOpen)
        d.flagsChanged([], at: 2.05)
        XCTAssertEqual(d.state, .idle)
        d.flagsChanged(.fn, at: 2.1); d.flagsChanged([], at: 2.15)
        XCTAssertEqual(d.state, .idle, "the closing tap is not the first of the next pair")
    }

    func testTapsThatDoNotCount() throws {
        var d = try detector("fn", latches: true)
        d.flagsChanged(.fn, at: 0); d.flagsChanged([], at: 0.05)
        d.flagsChanged(.fn, at: 1); d.flagsChanged([], at: 1.05)
        XCTAssertEqual(d.state, .idle, "too far apart")
        d.interrupted()
        d.flagsChanged(.fn, at: 1.2); d.flagsChanged([], at: 1.25)
        XCTAssertEqual(d.state, .idle, "something was pressed in between")

        var off = try detector("fn")
        for time in [0.0, 0.2] { off.flagsChanged(.fn, at: time); off.flagsChanged([], at: time + 0.05) }
        XCTAssertEqual(off.state, .idle)
    }

    func testCloseWorksFromEveryState() throws {
        var d = try detector("fn", latches: true)
        for time in [0.0, 0.2] { d.flagsChanged(.fn, at: time); d.flagsChanged([], at: time + 0.05) }
        d.close()
        XCTAssertEqual(d.state, .idle)
        d.flagsChanged(.fn, at: 3)
        _ = d.delayPassed()
        d.close()
        XCTAssertEqual(d.state, .spent)
    }

    func testSides() throws {
        let right = try HoldKeys("rightCmd")
        XCTAssertTrue(right.matches([.command, .rightCommand]))
        XCTAssertFalse(right.matches([.command, .leftCommand]))
        // Caps lock (0x10000) and the non-coalesced bit (0x100) are always around.
        XCTAssertTrue(try HoldKeys("fn").matches(KeyFlags(rawValue: 0x810100)))
    }
}
