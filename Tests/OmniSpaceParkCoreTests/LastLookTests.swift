import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

private let bothRuns = [[], ["--dry-run"]]
private let nothingLost = "No windows out of reach on the visible Spaces. MSG: 1101"
private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
private let farAway = rect(9000, 0, 800, 600)
private let farAside = CGVector(dx: 9000, dy: 0)

/// What comes apart or goes out of reach only late, or is easy to overlook.
@Suite struct LastLookTests {
    // MARK: Applications that were opened during the run

    /// macOS says at no look whether the window is open.
    @Test(arguments: bothRuns) func saysIfMacOSRefusesForAWindowOfANewApplication(arguments: [String]) throws {
        let new = app(77, "New")
        for isApplication in [true, false] {
            let mac = FakeMac()
            if isApplication { mac.open(new) }
            mac.add(new, farAway, reported: false, offScreen: .refused)
            #expect(try gather(arguments, on: mac).lines == [isApplication ? notChecked : nothingLost])
        }
    }

    /// macOS does not say in time what kind of program it is. The run must still end before the watchdog.
    @Test func aMissingAnswerAboutANewApplicationHoldsUpNothing() throws {
        let mac = FakeMac()
        defer { mac.thaw() }
        mac.add(notes, lost)
        mac.add(app(77, "New"), lost, reported: false)
        mac.hangWhenAskedForAnApplication()
        // Otherwise a fault would never end.
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: 12)
            mac.thaw()
        }
        let (limits, start) = (Limits(Settings()), ContinuousClock.now)
        let report = try gather(on: mac, limits: limits)
        #expect(.now - start < limits.watchdog)
        #expect(report.lines == ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104", notChecked], "\(report.text)")
    }

    // MARK: Mission Control

    /// The window can be back already, so its application is not to be allowed for that.
    @Test func missionControlBetweenTheLastTwoListsNamesNoApplicationToAllow() throws {
        let mac = FakeMac(behaviors: [2: .forbidden])
        mac.add(safari, lost)
        let reads = Shared(0)
        mac.duringOffScreenList { mac in
            let read = reads.value.withLock { $0 += 1; return $0 }
            if read == 2 { mac.set(.open) }
        }
        let report = try gather(on: mac, isAtTerminal: true)
        #expect(!report.text.contains("ERR: 1001") && report.text.contains("1010") && report.lines.contains(notChecked) && mac.openings == 0, "\(report.text)")
    }
}
