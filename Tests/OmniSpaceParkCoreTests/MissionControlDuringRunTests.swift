import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// Mission Control, a similar view or a change of the displays in the middle of a run.
@Suite struct MissionControlDuringRunTests {
    private let isOpen = "Mission Control is open. Close it, then run the command again. ERR: 1022"
    private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
    private let displaysChanged = "The displays may have changed. Run the command again. ERR: 1005"

    /// Good windows that the view lists out of reach: one that stays on the screen, and one that does not.
    private func goodMac(_ behaviors: [Int32: FakeMac.Behavior] = [:]) -> FakeMac {
        let mac = FakeMac(behaviors: behaviors)
        mac.change(mac.add(notes, elsewhere)) { $0.inMissionControl = lost }
        mac.change(mac.add(notes, rect(700, 400, 900, 700))) { ($0.inMissionControl, $0.leavesTheScreen) = (rect(9000, 200, 128, 142), true) }
        return mac
    }

    /// At every step of a run, also in the middle of a list, and for every number of steps.
    @Test(arguments: [[], ["--dry-run"], ["--all"]], [false, true]) func aGoodWindowIsNeverMovedOrNamed(arguments: [String], hasLostOne: Bool) throws {
        func mac() -> FakeMac {
            let mac = goodMac()
            if hasLostOne { mac.add(safari, lost) }
            return mac
        }
        let whole = mac()
        _ = try gather(arguments, on: whole)
        #expect(whole.steps > 8)
        for first in 1...whole.steps {
            for length in [1, 2, 3, 4, 5, 7, 10, 1000] {
                let mac = mac()
                mac.atEachStep { mac, now in
                    if now == first { mac.set(.open) }
                    if now == first + length { mac.set(.closed) }
                }
                let report = try gather(arguments, on: mac)
                let good = mac.requests.filter { if case .position(2, _) = $0 { false } else { true } }
                #expect(good.isEmpty && !report.text.contains("Notes"), "\(first), \(length): \(report.text)")
                if !hasLostOne {
                    #expect(report.status == 0 || [[isOpen], [notChecked]].contains(report.lines), "\(first), \(length): \(report.text)")
                } else if arguments != ["--dry-run"] {
                    // It is rescued, or the run says that something is left to do.
                    #expect(report.status != 0 || mac.requests.count == 1, "\(first), \(length): \(report.text)")
                }
            }
        }
    }

    /// It is not on the screen when the last list is made, and the view opens before the list of the others.
    @Test func theOtherWindowsAreFromTheViewToo() throws {
        let mac = goodMac()
        mac.duringOffScreenList { mac in
            mac.change(0) { $0.isListed = false }
            if mac.listReads == 2 {
                mac.set(.open)
                mac.change(0) { $0.offScreen = .outsideEveryDisplay }
            }
        }
        #expect(try gather(on: mac).lines == [notChecked])
    }

    // MARK: Without an answer

    @Test func withoutAnAnswerOnlyALostWindowIsMoved() throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.add(safari, lost)
        mac.afterSecondLook { $0.set(.notKnown) }
        let report = try gather(["--all"], on: mac)
        #expect(mac.frames[0] == inView && mac.frames[1] != lost, "\(report.text)")
        #expect(report.lines == ["Moved one window to the main display:", "  Safari: 1", "MSG: 1104", notChecked], "\(report.text)")
    }

    // MARK: Later requests for a window

    @Test func aWindowIsNotCorrectedWhileItIsOpen() throws {
        let mac = FakeMac(behaviors: [1: .shrinksWhenMoved])
        mac.add(notes, lost)
        mac.afterFirstMove { $0.set(.open) }
        let report = try gather(on: mac)
        #expect(mac.requests == [.position(0, CGPoint(x: 0, y: 30))], "\(mac.requests)")
        #expect(report.lines == [
            "Moved one window, but it's not fully visible or has the wrong size:", "  Notes: 1", "ERR: 1006", notChecked,
        ], "\(report.text)")
    }

    /// Or it would be smaller and still out of reach.
    @Test func aWindowIsNotLeftWithOnlyANewSize() throws {
        let whole = FakeMac(behaviors: [1: .refusesUntilItFits])
        whole.add(notes, rect(5051, 0, 4000, 1000))
        _ = try gather(on: whole)
        for first in 1...whole.steps {
            let mac = FakeMac(behaviors: [1: .refusesUntilItFits])
            let window = mac.add(notes, rect(5051, 0, 4000, 1000))
            mac.atEachStep { mac, now in if now == first { mac.set(.open) } }
            let report = try gather(on: mac)
            #expect(mac.frames[window].size == CGSize(width: 4000, height: 1000) || mac.frames[window].minX == 0, "\(first): \(report.text)")
        }
    }

    // MARK: Displays

    /// It went to a display that was connected during the run.
    @Test(arguments: [[], ["--dry-run"], ["--all"]]) func aWindowOnANewDisplayIsNotNamed(arguments: [String]) throws {
        for isBeforeTheFirstList in [true, false] {
            let mac = FakeMac(displays: [center])
            mac.add(notes, isBeforeTheFirstList ? inView : elsewhere)
            if isBeforeTheFirstList {
                mac.changeDisplays()
            } else {
                mac.beforeLastList { mac in
                    mac.changeDisplays()
                    mac.change(0) { $0.frame = inView }
                }
            }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [displaysChanged] && mac.requests.isEmpty, "\(report.text)")
        }
    }

    /// At every step of a run, macOS takes the window to a display that was not there at the start.
    @Test(arguments: [[], ["--dry-run"], ["--all"]]) func aChangeOfTheDisplaysNamesNoGoodWindow(arguments: [String]) throws {
        func mac() -> FakeMac {
            let mac = FakeMac(displays: [center])
            mac.add(notes, elsewhere)
            return mac
        }
        let whole = mac()
        _ = try gather(arguments, on: whole)
        for first in 1...whole.steps {
            let mac = mac()
            mac.atEachStep { mac, now in
                guard now == first else { return }
                mac.changeDisplays()
                mac.change(0) { $0.frame = inView }
            }
            let report = try gather(arguments, on: mac)
            #expect((report.status == 0 || report.lines == [displaysChanged]) && mac.requests.isEmpty, "\(first): \(report.text)")
        }
    }

    /// What was done is still said.
    @Test func aWindowThatWasMovedBeforeTheDisplaysChangedIsNamed() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.add(safari, elsewhere)
        mac.beforeLastList { mac in
            mac.changeDisplays()
            mac.change(1) { $0.frame = lost }
        }
        #expect(try gather(on: mac).lines == [displaysChanged, "Moved one window to the main display:", "  Notes: 1", "MSG: 1104"])
        let early = FakeMac()
        early.add(notes, lost)
        early.afterFirstMove { $0.changeDisplays() }
        let report = try gather(on: early)
        #expect(report.lines.first == displaysChanged && !report.text.contains("1007") && report.text.contains("  Notes: 1"), "\(report.text)")
    }

    @Test(arguments: [[], ["--dry-run"]]) func nothingIsSaidAboutPlacesOnceTheDisplaysChanged(arguments: [String]) throws {
        let mac = FakeMac(isTrusted: true)
        mac.change(mac.add(notes, elsewhere)) { $0.listedAside = CGVector(dx: 700, dy: 0) }
        mac.add(notes, lost, kind: .other)
        mac.add(safari, lost, reported: false)
        mac.beforeMoving { $0.changeDisplaysForAMoment() }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [displaysChanged] && mac.requests.isEmpty, "\(report.text)")
    }

    // MARK: What the last look may say

    @Test func anOldPlaceIsNoReasonToQuitAnApplication() throws {
        for kind in [AppWindow.Kind.ordinary, .other] {
            let mac = FakeMac()
            mac.add(notes, lost, kind: kind, reported: kind == .other)
            mac.beforeLastList { mac in
                mac.change(0) { $0.frame = elsewhere }
                mac.set(.open)
            }
            let report = try gather(on: mac)
            #expect(report.lines == [notChecked], "\(report.text)")
        }
    }

    @Test func aWindowThatWasLostFromTheStartIsNotLostNow() throws {
        let mac = FakeMac()
        mac.change(mac.add(notes, lost)) { $0.listedAside = CGVector(dx: 100, dy: 0) }
        mac.afterSecondLook { $0.set(.open) }
        mac.atEachStep { mac, _ in
            // After the look before the move.
            guard mac.hiddenReads > 0, mac.listReads > 2 else { return }
            mac.change(0) { $0.listedAside = .zero }
            mac.set(.closed)
        }
        let report = try gather(on: mac)
        #expect(report.lines == ["One application window (Notes) may have been invisible. MSG: 1105", notChecked] && mac.requests.isEmpty, "\(report.text)")
    }

    /// Nothing shows that the view is open, and its windows are still moving.
    @Test func aWindowThatMovesInAnotherViewIsNotLostNow() throws {
        for arguments in [[], ["--dry-run"]] {
            let mac = FakeMac()
            for application in [notes, notes, safari] {
                mac.change(mac.add(application, elsewhere)) { $0.listedAside = CGVector(dx: 6000, dy: 0) }
            }
            mac.atEachStep { mac, _ in for id in 0..<3 { mac.change(id) { $0.listedAside.dx += 20 } } }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [notChecked] && mac.requests.isEmpty, "\(report.text)")
        }
    }

    /// The same, but it opens at the end. Its application says that the window is in reach.
    @Test(arguments: [[], ["--dry-run"]]) func bothPlacesMustSayThatAWindowIsLostNow(arguments: [String]) throws {
        let mac = goodMac()
        mac.beforeLastList { $0.set(.anotherView) }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notChecked], "\(report.text)")
    }

    // MARK: Dry run

    @Test func aDryRunNamesOnlyWhatARunWouldMove() throws {
        for arguments in [[], ["--dry-run"], ["--dry-run", "--all"]] {
            let mac = FakeMac()
            mac.add(notes, lost)
            mac.add(safari, inView)
            // The first look is over.
            if arguments.isEmpty { mac.afterSecondLook { $0.set(.open) } } else { mac.beforeLastList { $0.set(.open) } }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [notChecked] && report.status == 1 && mac.requests.isEmpty, "\(report.text)")
        }
        // Without an answer, a run moves only the lost one.
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.add(safari, inView)
        mac.beforeMoving { $0.set(.notKnown) }
        #expect(try gather(["--dry-run", "--all"], on: mac).lines == [
            "Would move one window to the main display:", "  Notes: 1", "MSG: 1103", notChecked,
        ])
    }

    // MARK: Time

    /// macOS needs longer than the time for reading to say whether Mission Control is open.
    @Test func aSlowAnswerAtTheStartLeavesTimeForTheApplications() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.afterMissionControlRead { _, read in if read == 1 { Thread.sleep(forTimeInterval: 1.1) } }
        var limits = Limits(Settings())
        limits.reading = .seconds(1)
        let report = try gather(on: mac, limits: limits)
        #expect(report.lines.first == "Moved one window to the main display:" && !report.text.contains("1009"), "\(report.text)")
    }

    @Test func slowAnswersLeaveTimeForTheMoves() throws {
        let mac = FakeMac()
        for _ in 0..<10 { mac.add(notes, lost) }
        mac.afterMissionControlRead { mac, _ in if mac.hiddenReads > 0 { Thread.sleep(forTimeInterval: 0.8) } }
        let report = try gather(on: mac, limits: Limits(Settings()))
        #expect(report.lines == ["Moved 10 windows to the main display:", "  Notes: 10", "MSG: 1104"], "\(report.text)")
    }

    /// Reading the applications and displays took all the time for reading.
    @Test func aLateStartStillSeesThatItIsOpen() throws {
        let mac = goodMac()
        mac.set(.open)
        let report = Gather(try GatherOptions([]), limits: Limits(Settings()), start: .now - .seconds(4.1)).run(on: mac)
        #expect(report.lines == [isOpen] && report.status == 2, "\(report.text)")
    }
}
