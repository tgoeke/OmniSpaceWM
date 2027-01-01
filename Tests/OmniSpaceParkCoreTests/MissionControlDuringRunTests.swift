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

    /// The first one is in reach after its move, only smaller. The second one refuses its place until it is smaller.
    @Test func withoutAnAnswerOnlyAWindowThatIsStillLostIsCorrected() throws {
        for (behavior, size, requests) in [
            (FakeMac.Behavior.shrinksWhenMoved, lost.size, 1), (.shrinksLater, lost.size, 1),
            (.refusesUntilItFits, CGSize(width: 4000, height: 1000), 3),
        ] {
            let mac = FakeMac(behaviors: [1: behavior])
            mac.add(notes, CGRect(origin: lost.origin, size: size))
            mac.afterFirstMove { $0.set(.notKnown) }
            let report = try gather(on: mac)
            #expect(mac.requests.count == requests && report.lines.last == notChecked, "\(mac.requests) \(report.text)")
        }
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

    /// macOS answers at once, but the application is so slow that most of the time for moves is over.
    @Test(arguments: [[], ["--all"]]) func nothingIsAskedWhileItIsOpenHoweverLateItIs(arguments: [String]) throws {
        var limits = Limits(Settings())
        // Many tests run at once.
        limits.missionControl = .seconds(1)
        for lastRequest in [1, 7] {
            let mac = FakeMac(behaviors: [1: .shrinksWhenMoved], lookTakes: 0.6)
            for number in 0..<9 { mac.add(notes, (arguments.isEmpty ? lost : inView).offsetBy(dx: 0, dy: 60 * CGFloat(number))) }
            mac.atEachStep { mac, _ in if mac.requests.count >= lastRequest { mac.set(.open) } }
            let report = try gather(arguments, on: mac, limits: limits)
            #expect(mac.requests.count >= lastRequest && mac.requestsWhileOpen.isEmpty, "\(mac.requestsWhileOpen)")
            #expect(report.lines.last == notChecked && report.status == 1, "\(report.text)")
        }
    }

    /// Whatever the window did after the first request, the run says that not everything was done.
    @Test(arguments: [(FakeMac.Behavior.refusesUntilItFits, "Could not move one window:", "ERR: 1007"),
        (.shrinksWhenMoved, "Moved one window, but it's not fully visible or has the wrong size:", "ERR: 1006")])
    func aCorrectionThatWasLeftOutIsSaid(behavior: FakeMac.Behavior, message: String, code: String) throws {
        let mac = FakeMac(behaviors: [1: behavior])
        mac.add(notes, rect(5051, 0, 4000, 1000))
        mac.afterFirstMove { $0.set(.open) }
        mac.beforeLastList { if !$0.requests.isEmpty { $0.set(.closed) } }
        let report = try gather(on: mac)
        #expect(mac.requests.count == 1 && report.lines == [message, "  Notes: 1", code, notChecked], "\(report.text)")
    }

    /// The first correction is left out, but the one after the pause is made.
    @Test func aCorrectionThatWasMadeLaterIsNotCalledLeftOut() throws {
        let mac = FakeMac(behaviors: [1: .staysSmall])
        mac.add(notes, rect(5051, 0, 4000, 1000))
        mac.afterMissionControlRead { mac, read in mac.set(read == 2 ? .open : .closed) }
        let report = try gather(on: mac)
        #expect(mac.requests.count == 3 && report.lines == [
            "Moved one window, but it's not fully visible or has the wrong size:", "  Notes: 1", "ERR: 1006",
        ], "\(report.text)")
    }

    /// The answer of macOS can take long before a correction, and the user moves the windows meanwhile.
    @Test(arguments: [FakeMac.Behavior.shrinksLater, .refusesUntilItFits]) func aWindowThatTheUserMovedIsNotCorrected(behavior: FakeMac.Behavior) throws {
        let mac = FakeMac(behaviors: [1: behavior])
        let isLate = behavior == .shrinksLater
        for _ in 0..<(isLate ? 2 : 1) { mac.add(notes, isLate ? lost : rect(5051, 0, 4000, 1000)) }
        // One answer at the start, and one before each move.
        mac.afterMissionControlRead { mac, read in
            guard read == mac.frames.count + 2 else { return }
            for id in mac.frames.indices { mac.change(id) { $0.frame.origin = elsewhere.origin } }
        }
        let report = try gather(on: mac)
        #expect(mac.requests.count == mac.frames.count && mac.frames.allSatisfy { $0.origin == elsewhere.origin }, "\(mac.requests) \(report.text)")
    }

    // MARK: An application that stops answering

    /// It moved one window before that.
    @Test func aMovedWindowIsConfirmedAlthoughTheNextOneGivesNoAnswer() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.change(mac.add(notes, inView)) { $0.answersOnlyLooks = 0 }
        #expect(try gather(["--all"], on: mac).lines == [
            "Moved one window to the main display:", "  Notes: 1", "MSG: 1104",
            "One window may not have moved in time. Run this again:", "  Notes: 1", "ERR: 1008",
        ])
    }

    /// The one behind is corrected first.
    @Test func aCorrectedWindowIsConfirmedAlthoughTheNextOneGivesNoAnswer() throws {
        let mac = FakeMac(behaviors: [1: .shrinksLater])
        mac.change(mac.add(notes, lost)) { $0.answersOnlyPlaces = 2 }
        mac.add(notes, lost)
        #expect(try gather(on: mac).lines == [
            "Moved one window to the main display:", "  Notes: 1", "MSG: 1104",
            "Moved one window, but it's not fully visible or has the wrong size:", "  Notes: 1", "ERR: 1006",
        ])
    }

    /// It was seen after its move, but not after the pause.
    @Test func aWindowThatWasNotReadAfterThePauseIsNotConfirmed() throws {
        let mac = FakeMac(behaviors: [1: .shrinksWhenMoved])
        mac.change(mac.add(notes, lost)) { $0.answersOnlyPlaces = 2 }
        mac.afterFirstMove { $0.set(.open) }
        mac.beforeLastList { if !$0.requests.isEmpty { $0.set(.closed) } }
        let report = try gather(on: mac)
        #expect(report.lines == ["One window may not have moved in time. Run this again:", "  Notes: 1", "ERR: 1008"], "\(report.text)")
    }

    // MARK: Displays

    /// macOS needs time for the name of the terminal and to open System Settings. The advice to allow Safari stays if the list is open.
    @Test func aChangeOfTheDisplaysWhileTheMessageIsMadeCounts() throws {
        func mac() -> FakeMac {
            let mac = FakeMac(behaviors: [2: .forbidden])
            mac.add(notes, lost, kind: .other)
            mac.add(safari, lost)
            return mac
        }
        let whole = mac()
        #expect(try gather(on: whole, isAtTerminal: true).text.contains("ERR: 1013") && whole.openings == 1)
        for first in 1...whole.steps {
            let mac = mac()
            mac.atEachStep { mac, now in if now == first { mac.changeDisplays() } }
            let report = try gather(on: mac, isAtTerminal: true)
            #expect(report.lines.first == displaysChanged && !report.text.contains("1013"), "\(first): \(report.text)")
            #expect(report.text.contains("ERR: 1001") == (mac.openings == 1), "\(first): \(report.text)")
        }
    }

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

    /// macOS needs time to say whether the terminal may control Safari, and the displays change meanwhile.
    @Test func aChangeOfTheDisplaysAtTheVeryEndCounts() throws {
        let mac = FakeMac(behaviors: [2: .frozen])
        mac.add(notes, lost, kind: .other)
        mac.atEachStep { mac, _ in if !mac.checked.isEmpty { mac.changeDisplays() } }
        #expect(try gather(on: mac).lines == [displaysChanged, "One application did not answer (Safari). ERR: 1009"])
    }

    @Test func aMoveWithoutAnAnswerIsSaidToo() throws {
        let mac = FakeMac(behaviors: [1: .givesNoAnswerWhenMoved])
        mac.add(notes, lost)
        mac.beforeLastList { $0.changeDisplays() }
        let report = try gather(on: mac)
        #expect(report.lines == [displaysChanged, "One window may not have moved in time. Run this again:", "  Notes: 1", "ERR: 1008"], "\(report.text)")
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

    /// The same for a window that was no ordinary one in view at the start.
    @Test(arguments: [AppWindow.Kind.minimized, .fullscreen, .other, .ordinary], [false, true])
    func itsApplicationMustSayThatAWindowIsLost(kind: AppWindow.Kind, isHidden: Bool) throws {
        let mac = FakeMac(applications: [app(1, "Notes", hidden: isHidden)])
        // Where a minimized or hidden window was before says nothing.
        let window = mac.add(notes, kind == .minimized || isHidden ? lost : elsewhere, kind: kind)
        mac.beforeLastList { mac in
            mac.show(notes)
            mac.change(window) { $0.frame = elsewhere; $0.inMissionControl = lost; if kind == .minimized { $0.kind = .ordinary } }
            mac.set(.anotherView)
        }
        let report = try gather(on: mac)
        #expect(!report.text.contains("Notes") && report.lines.contains(notChecked), "\(report.text)")
    }

    /// If both say so, it is named. A fullscreen one is not, because it can only be one that was not checked.
    @Test func aWindowThatIsReallyLostIsNamedUnlessItIsFullscreen() throws {
        for (kind, text) in [(AppWindow.Kind.minimized, "ERR: 1014"), (.fullscreen, notChecked), (.other, "ERR: 1013")] {
            let mac = FakeMac()
            mac.add(notes, elsewhere, kind: kind)
            mac.beforeLastList { $0.change(0) { $0.frame = lost; if kind == .minimized { $0.kind = .ordinary } } }
            let report = try gather(on: mac)
            let isNamed = kind != .fullscreen
            #expect(report.text.contains(text) && report.text.contains("(Notes)") == isNamed && report.lines.contains(notChecked) != isNamed, "\(report.text)")
        }
    }

    /// Its application calls it a dialog at the end.
    @Test func anOrdinaryWindowThatBecameALostDialogIsNamed() throws {
        let mac = FakeMac()
        mac.add(notes, elsewhere)
        mac.beforeLastList { $0.change(0) { ($0.frame, $0.kind) = (lost, .other) } }
        #expect(try gather(on: mac).lines == ["Could not move one application dialog or panel (Notes). ERR: 1013"])
    }

    /// The other way round. A dialog is not moved, but an ordinary window is, so another run helps.
    @Test(arguments: [[], ["--dry-run"]]) func aDialogThatBecameALostOrdinaryWindowIsNotCalledADialog(arguments: [String]) throws {
        for (place, line) in [
            (elsewhere, "One application window (Notes) is now out of reach. Run the command again. ERR: 1014"), (lost, notChecked),
        ] {
            let mac = FakeMac()
            mac.add(notes, place, kind: .other)
            mac.beforeLastList { $0.change(0) { ($0.frame, $0.kind) = (lost, .ordinary) } }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [line], "\(report.text)")
        }
    }

    /// Its two places are apart, but both are out of reach.
    @Test func aLostWindowWithTwoPlacesIsNamed() throws {
        for (kind, text) in [(AppWindow.Kind.other, "ERR: 1013"), (.minimized, "ERR: 1014")] {
            let mac = FakeMac()
            mac.change(mac.add(notes, lost, kind: kind)) { $0.listedAside = CGVector(dx: 25, dy: 0) }
            mac.beforeLastList { $0.change(0) { if kind == .minimized { $0.kind = .ordinary } } }
            let report = try gather(on: mac)
            #expect(report.text.contains(text) && !report.lines.contains(notChecked), "\(report.text)")
        }
    }

    /// 101 points of it are in reach as its application says, and 97 as macOS says. The two places agree.
    @Test func aWindowJustWithinReachIsNotNamed() throws {
        for kind in [AppWindow.Kind.ordinary, .other] {
            let mac = FakeMac()
            mac.change(mac.add(notes, rect(4951, 200, 800, 600), kind: kind)) { $0.listedAside = CGVector(dx: 4, dy: 0) }
            let report = try gather(on: mac)
            #expect(report.status == 0 && mac.requests.isEmpty, "\(report.text)")
        }
    }

    /// The same without its number. No other window can be meant, unless there is another one a few points aside. Nobody has to quit Notes for that.
    @Test(arguments: [false, true], [false, true]) func aWindowJustWithinReachWithoutANumberIsNotCalledUnreported(isSlow: Bool, hasOther: Bool) throws {
        let mac = FakeMac(applications: [notes], givesNumbers: isSlow, numberTakes: isSlow ? 4 : 0)
        mac.change(mac.add(notes, rect(4951, 200, 800, 600))) { $0.listedAside = CGVector(dx: 4, dy: 0) }
        if hasOther { mac.add(notes, rect(4955, 203, 800, 600), reported: false) }
        var limits = Limits(Settings())
        limits.reading = .seconds(1)
        let report = try gather(on: mac, limits: limits)
        #expect((hasOther ? report.lines == [notChecked] : report.status == 0) && mac.requests.isEmpty, "\(report.text)")
    }

    /// The other dialog closed just before the first list, so its application still gave both.
    @Test func aLostDialogIsNamedIfAnotherOneAtItsPlaceCloses() throws {
        let mac = FakeMac(applications: [notes], givesNumbers: false)
        for _ in 0..<2 { mac.add(notes, lost, kind: .other) }
        mac.atEachStep { mac, now in if now == 4 { mac.change(0) { $0.isClosed = true } } }
        #expect(try gather(on: mac).lines == ["Could not move one application dialog or panel (Notes). ERR: 1013"])
    }

    /// macOS lists it out of reach at the end, and it is still moving.
    @Test(arguments: [[], ["--dry-run"]]) func aWindowThatMovesOutOfReachIsNotLeftOut(arguments: [String]) throws {
        let mac = FakeMac()
        mac.change(mac.add(notes, elsewhere)) { $0.listedAside = CGVector(dx: 700, dy: 0) }
        mac.atEachStep { mac, _ in mac.change(0) { $0.listedAside.dx += 1 } }
        mac.beforeLastList { mac in if mac.listReads > 1 { mac.change(0) { $0.listedAside.dx = max($0.listedAside.dx, 6000) } } }
        #expect(try gather(arguments, on: mac).lines == [notChecked] && mac.requests.isEmpty)
        // It stood still until just before its move.
        let late = FakeMac()
        late.change(late.add(notes, elsewhere)) { $0.listedAside = CGVector(dx: 700, dy: 0) }
        late.afterSecondLook { mac in
            mac.change(0) { $0.listedAside.dx = 6000 }
            mac.atEachStep { mac, _ in mac.change(0) { $0.listedAside.dx += 1 } }
        }
        let report = try gather(on: late)
        #expect(report.lines == [notChecked] && report.status == 1 && late.requests.isEmpty, "\(report.text)")
    }

    /// The view is open only around the moves, so the last list shows nothing of it.
    @Test func aWindowThatWasNotMovedIsSaid() throws {
        // The second one is out of reach for its application only.
        for (arguments, place, offScreen) in [(["--all"], inView, nil), ([], lost, .tab)] as [([String], CGRect, FakeMac.OffScreen?)] {
            let mac = FakeMac()
            mac.add(notes, place, offScreen: offScreen)
            mac.afterSecondLook { $0.set(.open) }
            mac.beforeLastList { $0.set(.closed) }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [notChecked] && report.status == 1 && mac.requests.isEmpty, "\(report.text)")
        }
    }

    /// The first list showed a window to move, but the view hides whether it is still there. So nobody is sent to System Settings.
    @Test func anApplicationToAllowIsNotNamedByAnOldPlace() throws {
        let mac = FakeMac(behaviors: [2: .forbidden])
        mac.add(safari, lost)
        mac.beforeLastList { $0.set(.open) }
        let report = try gather(on: mac, isAtTerminal: true)
        #expect(report.lines.contains("ERR: 1010") && report.lines.last == notChecked && report.lines.count == 4, "\(report.text)")
        #expect(report.status == 1 && mac.openings == 0)
    }

    // MARK: Without the permission

    @Test func withoutThePermissionTheViewIsSeenInTheListToo() throws {
        let mac = FakeMac(isTrusted: false)
        mac.add(notes, elsewhere)
        mac.afterMissionControlRead { mac, _ in mac.set(.open) }
        let report = try gather(on: mac, isAtTerminal: true)
        #expect(report.lines == [isOpen] && report.status == 2 && mac.openings == 0, "\(report.text)")
    }

    @Test func withoutThePermissionNoApplicationIsNamedOnceTheDisplaysChanged() throws {
        for hasChanged in [false, true] {
            let mac = FakeMac(isTrusted: false)
            mac.add(notes, lost)
            if hasChanged { mac.changeDisplays() }
            let report = try gather(on: mac)
            #expect(report.text.contains("ERR: 1001") && report.text.contains("Notes") != hasChanged, "\(report.text)")
        }
    }

    // MARK: Dry run

    /// What the first look found stays true.
    @Test func aDryRunStillNamesALostWindowIfTheViewOpensLater() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.beforeLastList { $0.set(.open) }
        #expect(try gather(["--dry-run"], on: mac).lines == ["Would move one window to the main display:", "  Notes: 1", "MSG: 1103", notChecked])
    }

    // MARK: Time

    /// The first answer of macOS and the application are slow, but in time.
    @Test func aSlowStartLeavesTimeForTheNumbers() throws {
        let mac = FakeMac(applications: [notes])
        mac.change(mac.add(notes, elsewhere)) { $0.listedAside = CGVector(dx: 100, dy: 0) }
        // The third step is the question for the windows.
        mac.atEachStep { _, now in if [1, 3].contains(now) { Thread.sleep(forTimeInterval: 0.6) } }
        var limits = Limits(Settings())
        limits.reading = .seconds(2)
        let report = try gather(on: mac, limits: limits)
        #expect(report.text.contains("MSG: 1104") && report.text.contains("MSG: 1105"), "\(report.text)")
    }

    /// There are more windows than there is time for. Those that were moved must still be confirmed.
    @Test func movedWindowsAreConfirmedInTime() throws {
        let mac = FakeMac()
        for _ in 0..<60 { mac.add(notes, lost) }
        mac.afterMissionControlRead { mac, _ in if mac.hiddenReads > 0 { Thread.sleep(forTimeInterval: 0.09) } }
        var limits = Limits(Settings())
        (limits.moving, limits.whole) = (.seconds(4), .seconds(5))
        let report = try gather(on: mac, limits: limits)
        #expect(report.lines.first == "Moved \(mac.requests.count) windows to the main display:" && report.text.contains("ERR: 1008"), "\(report.text)")
    }

    /// With `--all`, there is one pause for the lost windows and the others.
    @Test func aLongPauseIsNotNeededTwice() throws {
        let mac = FakeMac(behaviors: [1: .shrinksLater])
        mac.add(notes, lost)
        mac.add(notes, inView)
        var limits = Limits(Settings())
        limits.settle = .seconds(2)
        let report = try gather(["--all"], on: mac, limits: limits)
        #expect(report.lines == ["Moved 2 windows to the main display:", "  Notes: 2", "MSG: 1104"] && mac.requests.count == 6, "\(report.text)")
    }

    @Test func slowAnswersLeaveTimeForTheMoves() throws {
        let mac = FakeMac()
        for _ in 0..<10 { mac.add(notes, lost) }
        mac.afterMissionControlRead { mac, _ in if mac.hiddenReads > 0 { Thread.sleep(forTimeInterval: 0.8) } }
        let report = try gather(on: mac, limits: Limits(Settings()))
        #expect(report.lines == ["Moved 10 windows to the main display:", "  Notes: 10", "MSG: 1104"], "\(report.text)")
    }

    /// The lost window is in front, so it would be the last one.
    @Test(arguments: [0.9, 3]) func aLostWindowDoesNotWaitForThoseInView(answerTakes: Double) throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        for _ in 0..<8 { mac.add(notes, inView) }
        mac.afterMissionControlRead { mac, _ in if mac.hiddenReads > 0 { Thread.sleep(forTimeInterval: answerTakes) } }
        let report = try gather(["--all"], on: mac, limits: Limits(Settings()))
        #expect(mac.requests.first.map { if case .position(0, _) = $0 { true } else { false } } == true)
        #expect(report.lines.first?.hasPrefix("Moved") == true && report.lines.last == notChecked && !report.text.contains("1008"), "\(report.text)")
    }

    /// Reading the applications and displays took all the time for reading.
    @Test func aLateStartStillSeesThatItIsOpen() throws {
        let mac = goodMac()
        mac.set(.open)
        let report = Gather(try GatherOptions([]), limits: Limits(Settings()), start: .now - .seconds(4.1)).run(on: mac)
        #expect(report.lines == [isOpen] && report.status == 2, "\(report.text)")
    }
}
