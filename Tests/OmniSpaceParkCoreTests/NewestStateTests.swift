import CoreGraphics
import Testing

@testable import OmniSpaceParkCore

private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
private let movedOne = ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]

/// After a move, only newer evidence about the window itself counts, and the report uses the newest state.
@Suite struct NewestStateTests {
    /// Somebody drags another window at the first of the last two looks, so that there is a second one.
    private func atTheLastLooks(of mac: FakeMac, _ change: @escaping @Sendable (FakeMac, _ isFirst: Bool) -> Void) {
        let other = mac.add(safari, elsewhere)
        mac.beforeLastList { mac in
            let isFirst = mac.windows[other].looksAgain == 0
            mac.change(other) { ($0.listedAside, $0.movesOn) = isFirst ? (CGVector(dx: 40, dy: 0), CGVector(dx: 1, dy: 0)) : (.zero, .zero) }
            change(mac, isFirst)
        }
    }

    // MARK: A window that left

    /// It misses one answer. A window of Safari is where it was.
    @Test func aWindowOfAnotherApplicationConfirmsNothing() throws {
        let mac = FakeMac(givesNumbers: false)
        // macOS has it a little aside, so its number cannot be found by its place.
        mac.change(mac.add(notes, lost)) { $0.listedAside = CGVector(dx: 5, dy: 0) }
        let other = mac.add(safari, lost, kind: .minimized)
        mac.beforeLastList { mac in
            let place = mac.frames[0]
            mac.change(0) { ($0.isListed, $0.offScreen, $0.missesLook) = (false, .otherSpace, $0.missesLook ?? $0.looksAgain + 1) }
            mac.change(other) { ($0.kind, $0.frame) = (.ordinary, place) }
        }
        let report = try gather(on: mac)
        #expect(report.lines.contains(notChecked) && report.status == 1, "\(report.text)")
    }

    /// It was on another Space at the start, and comes into view before it leaves again.
    @Test(arguments: [true, false]) func aWindowThatWasSeenAfterItsMoveAndLeftIsSaid(isSeenAtTheEnd: Bool) throws {
        let mac = FakeMac()
        mac.add(notes, lost, offScreen: .otherSpace)
        @Sendable func show(_ mac: FakeMac, _ isInView: Bool) { mac.change(0) { ($0.isListed, $0.offScreen) = (isInView, isInView ? nil : .otherSpace) } }
        if !isSeenAtTheEnd { mac.afterFirstLook { show($0, true) } }
        atTheLastLooks(of: mac) { mac, isFirst in show(mac, isFirst && isSeenAtTheEnd) }
        let report = try gather(on: mac)
        #expect(report.lines == movedOne + [notChecked], "\(report.text)")
    }

    /// Nobody has seen it, so it stays where the owner has it.
    @Test func aWindowThatStaysOnAnotherSpaceIsNotSaid() throws {
        let mac = FakeMac()
        mac.add(notes, lost, offScreen: .otherSpace)
        atTheLastLooks(of: mac) { _, _ in }
        let report = try gather(on: mac)
        #expect(report.lines == movedOne, "\(report.text)")
    }

    /// Its application gives no answer at the second look, but macOS says that it is no longer in view.
    @Test func aDryRunMovesNoWindowThatLeft() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        atTheLastLooks(of: mac) { mac, isFirst in
            if !isFirst { mac.change(0) { ($0.isListed, $0.offScreen, $0.missesLook) = (false, .otherSpace, $0.looksAgain + 1) } }
        }
        let report = try gather(["--dry-run"], on: mac)
        #expect(report.lines == ["One application did not answer (Notes). ERR: 1009"], "\(report.text)")
    }
}
