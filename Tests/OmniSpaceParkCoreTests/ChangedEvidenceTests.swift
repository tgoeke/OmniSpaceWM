import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

private let bothRuns = [[], ["--dry-run"]]
private let nothingLost = "No windows out of reach on the visible Spaces. MSG: 1101"
private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
private let movedOne = ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]
private let new = app(77, "New")

/// What was known about a window from an older answer no longer counts once a newer one says something else.
@Suite struct ChangedEvidenceTests {
    /// Changes the windows between the last two looks, and maybe before. Somebody drags another window, which is the reason for the second look.
    private func changeBetweenTheLooks(
        of mac: FakeMac, before: @escaping @Sendable (FakeMac) -> Void = { _ in }, _ change: @escaping @Sendable (FakeMac) -> Void
    ) {
        let other = mac.add(safari, elsewhere)
        mac.beforeLastList { mac in
            let isFirst = mac.listReads == 1
            mac.change(other) { ($0.listedAside, $0.movesOn) = isFirst ? (CGVector(dx: 40, dy: 0), CGVector(dx: 1, dy: 0)) : (.zero, .zero) }
            if isFirst { before(mac) } else { change(mac) }
        }
    }

    // MARK: Between the last two looks

    @Test func aMovedWindowThatLeavesIsSaid() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        changeBetweenTheLooks(of: mac) { $0.change(0) { ($0.isListed, $0.offScreen) = (false, .otherSpace) } }
        let report = try gather(on: mac)
        #expect(report.lines == movedOne + [notChecked] && mac.listReads == 3, "\(report.text)")
    }

    /// Its application reports the same place as before.
    @Test(arguments: [AppWindow.Kind.ordinary, .other], bothRuns) func aGoodWindowThatComesApartIsSaid(kind: AppWindow.Kind, arguments: [String]) throws {
        for givesNumbers in [true, false] {
            let mac = FakeMac(givesNumbers: givesNumbers)
            mac.add(notes, inView, kind: kind)
            changeBetweenTheLooks(of: mac) { $0.change(0) { $0.listedAside = CGVector(dx: -900, dy: 0) } }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [notChecked] && mac.requests.isEmpty && mac.listReads == 3, "\(givesNumbers): \(report.text)")
        }
    }

    /// Its places were apart before, but macOS has it somewhere else now. Only its application can say that somebody moves it.
    @Test(arguments: bothRuns) func aWindowWithTwoPlacesThatOnlyMacOSMovesIsSaid(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.beforeLastList { mac in
            let aside = mac.listReads == 1 ? -900.0 : -600
            mac.change(0) { $0.listedAside = CGVector(dx: aside, dy: 0) }
        }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notChecked] && mac.listReads == 3, "\(report.text)")
    }

    /// macOS does not say whether it is open.
    @Test(arguments: [0, 3], bothRuns) func aRestoredWindowThatIsRefusedIsSaid(layer: Int, arguments: [String]) throws {
        for givesNumbers in [true, false] {
            let mac = FakeMac(givesNumbers: givesNumbers)
            mac.add(notes, lost, kind: .minimized, layer: layer)
            changeBetweenTheLooks(of: mac) { $0.change(0) { ($0.kind, $0.isListed, $0.offScreen) = (.ordinary, false, .refused) } }
            let report = try gather(arguments, on: mac)
            #expect(report.lines.contains(notChecked) && report.status == 1, "\(givesNumbers): \(report.text)")
        }
    }

    /// It was lost at the first of the two looks.
    @Test(arguments: [AppWindow.Kind.ordinary, .other], bothRuns) func aWindowThatIsBackIsNotNamed(kind: AppWindow.Kind, arguments: [String]) throws {
        for givesNumbers in [true, false] {
            let mac = FakeMac(givesNumbers: givesNumbers)
            mac.add(notes, arguments.isEmpty ? inView : lost, kind: kind)
            changeBetweenTheLooks(of: mac) { $0.change(0) { $0.frame = lost } } _: { $0.change(0) { $0.frame = inView } }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [nothingLost] && mac.requests.isEmpty && mac.listReads == 3, "\(givesNumbers): \(report.text)")
        }
    }

    /// macOS still lists it out of reach, maybe only for a moment. So nobody knows whether it can be seen.
    @Test(arguments: bothRuns) func aWindowThatGoesAwayBetweenTheLooksIsNotNamed(arguments: [String]) throws {
        let changes: [@Sendable (inout FakeMac.Window) -> Void] = [{ $0.kind = .minimized }, { $0.isClosedForApplication = true }]
        for (index, change) in changes.enumerated() {
            let mac = FakeMac()
            mac.add(notes, inView, offScreen: .outsideEveryDisplay)
            changeBetweenTheLooks(of: mac) { $0.change(0) { $0.frame = lost } } _: {
                $0.change(0) { $0.frame = lost.offsetBy(dx: 0, dy: 50) }
                $0.change(0, change)
            }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [notChecked] && mac.listReads == 3, "\(index): \(report.text)")
        }
    }

    /// The first of the two lists still counts for it.
    @Test(arguments: bothRuns) func withoutASecondListALostWindowIsStillNamed(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        changeBetweenTheLooks(of: mac) {
            $0.change(0) { $0.frame = lost }
            $0.loseLists()
        } _: { _ in }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == ["One application window (Notes) is now out of reach. Run the command again. ERR: 1014", notChecked], "\(report.text)")
    }

    /// The toolbar stays hidden past the edge, but its window is no longer fullscreen.
    @Test(arguments: bothRuns) func aBarWithoutItsFullscreenWindowIsNamed(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, right.frame, kind: .fullscreen)
        mac.add(notes, rect(right.frame.minX, right.frame.minY - 41, right.frame.width, 41), kind: .other, layer: 3)
        changeBetweenTheLooks(of: mac) { $0.change(0) { ($0.kind, $0.frame) = (.ordinary, inView) } }
        let report = try gather(arguments, on: mac)
        #expect(report.text.contains("ERR: 1013") && report.status == 1, "\(report.text)")
    }

    // MARK: The newest answer about a number

    /// Another window makes macOS ask once more. This one was on another Space until then.
    @Test(arguments: [AppWindow.Kind.ordinary, .other], bothRuns) func anOlderAnswerAboutTheSpaceHidesNoNewPlace(kind: AppWindow.Kind, arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, inView, kind: kind, offScreen: .otherSpace, layer: kind == .other ? 3 : 0)
        mac.add(safari, inView, kind: .other, offScreen: .openButRefusedAtLook(2), layer: 3)
        mac.duringOffScreenList { if $0.offScreenReads == 2 { $0.change(0) { ($0.frame, $0.offScreen) = (lost, .refused) } } }
        let report = try gather(arguments, on: mac)
        #expect(mac.offScreenReads == 3 && report.lines == [notChecked], "\(report.text)")
    }

    /// The terminal may not control Notes, whose window closes during the run.
    @Test func aRefusalForAnotherWindowIsNoReasonToAllowAnApplication() throws {
        let mac = FakeMac(behaviors: [1: .forbidden])
        mac.add(notes, lost)
        let panel = mac.add(safari, inView, reported: false)
        mac.beforeLastList { mac in
            mac.change(0) { $0.isClosed = true }
            mac.change(panel) { ($0.frame, $0.isListed, $0.offScreen) = (lost, false, .refused) }
        }
        let report = try gather(on: mac, isAtTerminal: true)
        #expect(!report.text.contains("ERR: 1001") && mac.openings == 0 && report.lines.contains(notChecked), "\(report.text)")
    }

    /// It closes the lost one, as it says itself. macOS gives no list of all windows. Then the permission is taken back.
    @Test func aWindowThatItsApplicationClosedIsNoReasonToAllowIt() throws {
        let mac = FakeMac(givesOffScreenList: false)
        mac.add(notes, lost)
        mac.add(notes, inView)
        mac.beforeLastList { $0.change(0) { $0.isClosed = true } }
        mac.atEachStep { mac, _ in if mac.windows[0].looksAgain == 1 { mac.forbid(notes) } }
        let report = try gather(["--dry-run"], on: mac)
        #expect(!report.text.contains("ERR: 1001") && report.lines.contains(notChecked) && mac.looksAgain == 2, "\(report.text)")
    }

    /// macOS does not say whether its window is still open, but has it out of reach.
    @Test func aRefusedWindowIsStillAReasonToAllowItsApplication() throws {
        for (start, isNamed) in [(lost, true), (inView, true)] {
            let mac = FakeMac(behaviors: [1: .forbidden])
            mac.add(notes, start)
            mac.beforeLastList { $0.change(0) { ($0.frame, $0.isListed, $0.offScreen) = (lost.offsetBy(dx: 0, dy: 50), false, .refused) } }
            let report = try gather(on: mac)
            #expect(report.text.contains("ERR: 1001") == isNamed && report.lines.contains(notChecked), "\(report.text)")
        }
    }

    /// It opens while macOS is asked once more, so nobody knows what the last list says.
    @Test(arguments: [FakeMac.MissionControl.open, .notKnown], bothRuns) func missionControlAtTheRepeatedQuestionIsSaid(state: FakeMac.MissionControl, arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, inView, kind: .other, layer: 3)
        mac.change(0) { ($0.isListed, $0.offScreen) = (false, .openButRefusedAtLook(2)) }
        mac.duringOffScreenList { if $0.offScreenReads == 2 { $0.set(state) } }
        let report = try gather(arguments, on: mac)
        #expect(mac.offScreenReads == 3 && report.lines.contains(notChecked) && report.status == 1, "\(report.text)")
    }

    // MARK: Before a request

    /// Its application has it far out of reach. macOS has it in reach again after a small step, by 103 instead of 95 points.
    @Test func aSmallStepIntoReachCounts() throws {
        for aside in [0.1, 0] {
            let mac = FakeMac(applications: [notes], lookTakes: aside)
            mac.change(mac.add(notes, rect(6000, 200, 800, 600))) { $0.listedAside = CGVector(dx: 4957 - 6000, dy: 0) }
            // In the list for the move, or in the answer about Mission Control after it.
            mac.atEachStep { mac, _ in mac.change(0) { if $0.looksAgain == (aside > 0 ? 3 : 2) { $0.listedAside.dx = 4949 - 6000 } } }
            var limits = Limits(Settings())
            (limits.settle, limits.secondLook, limits.missionControl) = (.zero, .zero, .milliseconds(20))
            let report = try gather(on: mac, limits: limits)
            #expect(mac.requests.isEmpty && report.status == 1, "\(report.text)")
        }
    }

    /// Its application puts it back two points beside its old place, which is enough to reach it.
    @Test func aWindowThatIsPutBackIntoReachIsNotCorrected() throws {
        let mac = FakeMac()
        mac.add(notes, rect(4953, 200, 800, 600))
        mac.afterFirstMove { $0.change(0) { $0.frame.origin = CGPoint(x: 4951, y: 200) } }
        let report = try gather(on: mac)
        #expect(mac.requests.count == 1, "\(report.text)")
    }

    /// The application is slow after the answer that Mission Control was closed, and somebody opens it then. Its window got smaller at the
    /// move, so its size and place are to be corrected.
    @Test(arguments: [false, true]) func noCorrectionWhileMissionControlIsOpen(isAfterTheSize: Bool) throws {
        let mac = FakeMac(behaviors: [1: .shrinksWhenMoved])
        mac.add(notes, lost)
        mac.afterMissionControlRead { mac, _ in
            guard mac.requests.count == 1 else { return }
            mac.slowDown(by: 0.35)
            if !isAfterTheSize { mac.set(.open) }
        }
        mac.atEachStep { mac, _ in if isAfterTheSize, mac.requests.count == 1, mac.windows[0].looks == 2 { mac.set(.closed) } }
        mac.afterSizeChange { if isAfterTheSize { $0.set(.open) } }
        let report = try gather(on: mac)
        #expect(mac.requestsWhileOpen.isEmpty && mac.requests.count == (isAfterTheSize ? 2 : 1), "\(report.text)")
        #expect(report.lines.contains(notChecked) && report.status == 1, "\(report.text)")
    }

    /// It gets its size, and then somebody opens Mission Control for a moment. So it is not moved, and nobody knows whether that would work.
    @Test func aPlaceThatIsNotCorrectedBecauseOfMissionControlIsSaid() throws {
        let mac = FakeMac(behaviors: [1: .refusesUntilItFits])
        mac.add(notes, rect(5051, 200, 4000, 2500))
        mac.afterMissionControlRead { mac, _ in if mac.requests.count == 1 { mac.slowDown(by: 0.15) } }
        mac.afterSizeChange { $0.set(.open) }
        mac.beforeLastList { $0.set(.closed) }
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook, limits.missionControl) = (.zero, .zero, .milliseconds(20))
        let report = try gather(on: mac, limits: limits)
        #expect(mac.requests.count == 2 && report.text.contains("ERR: 1007") && report.lines.contains(notChecked), "\(report.text)")
    }

    /// Each answer about Mission Control takes longer than it may be old. Another one would not be newer, so it would only cost time.
    @Test func slowAnswersAboutMissionControlAreNotRepeatedForACorrection() throws {
        let mac = FakeMac(applications: [notes], behaviors: [1: .shrinksWhenMoved])
        for index in 0..<2 { mac.add(notes, lost.offsetBy(dx: 0, dy: CGFloat(index * 10))) }
        mac.afterMissionControlRead { _, _ in Thread.sleep(forTimeInterval: 0.25) }
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook, limits.missionControl) = (.zero, .zero, .milliseconds(200))
        let report = try gather(on: mac, limits: limits)
        #expect(report.status == 0 && mac.frames.allSatisfy { $0.size == lost.size }, "\(report.text)")
        // Once for the run. Then, for each window, twice before its move and once before its correction.
        #expect(mac.missionControlReads == 1 + 2 * 3)
    }

    // MARK: Fullscreen

    /// Its two places were apart at the start, and it was moved because of that.
    @Test func aMovedWindowThatIsFullscreenIsNotNamedForItsPlace() throws {
        for (reported, listed) in [(0.0, 9000.0), (9000, 0), (9000, 7000)] {
            let mac = FakeMac()
            mac.change(mac.add(notes, inView)) { $0.listedAside = CGVector(dx: -900, dy: 0) }
            mac.beforeLastList { mac in
                guard !mac.requests.isEmpty else { return }
                mac.change(0) { ($0.kind, $0.frame, $0.listedAside) = (.fullscreen, right.frame.offsetBy(dx: reported, dy: 0), CGVector(dx: listed - reported, dy: 0)) }
            }
            let report = try gather(on: mac)
            #expect(mac.requests.count == 1 && !report.text.contains("ERR: 1021") && report.lines.contains(notChecked), "\(report.text)")
        }
    }

    /// The same places as at the start, but it can no longer be moved.
    @Test func aDryRunDoesNotWantToMoveAFullscreenWindow() throws {
        let mac = FakeMac()
        mac.change(mac.add(notes, lost)) { $0.listedAside = CGVector(dx: -900, dy: 0) }
        mac.beforeLastList { if $0.listReads == 2 { $0.change(0) { $0.kind = .fullscreen } } }
        let report = try gather(["--dry-run"], on: mac)
        #expect(!report.text.contains("MSG: 1103") && !report.text.contains("ERR: 1021") && report.lines.contains(notChecked), "\(report.text)")
    }

    // MARK: Applications that were opened during the run

    /// Only 20 points of it are above the Dock.
    private let behindTheDock = rect(500, 1870 - 80, 440, 100)
    private let withDock = Display(vendor: 1, product: 1, isMain: true, frame: rect(0, 0, 3360, 1890), usable: rect(0, 30, 3360, 1780))

    @Test(arguments: bothRuns) func aWindowOfANewApplicationBehindTheDockIsSaid(arguments: [String]) throws {
        for (isReported, kind, isSaid) in [(true, AppWindow.Kind.ordinary, true), (false, .ordinary, true), (true, .other, false)] {
            for offScreen in [nil, FakeMac.OffScreen.refused] {
                let mac = FakeMac(displays: [withDock, right])
                mac.open(new)
                mac.add(new, behindTheDock, kind: kind, reported: isReported, offScreen: offScreen)
                let report = try gather(arguments, on: mac)
                #expect(report.lines == [isSaid ? notChecked : nothingLost], "\(isReported) \(kind): \(report.text)")
            }
        }
    }

    /// Both places of the bar are within a display.
    @Test(arguments: bothRuns) func aBarOfANewApplicationWithTwoPlacesIsSaid(arguments: [String]) throws {
        let mac = FakeMac(displays: [withDock, right])
        mac.open(new)
        mac.change(mac.add(new, behindTheDock, kind: .other)) { $0.listedAside = CGVector(dx: 400, dy: 0) }
        #expect(try gather(arguments, on: mac).lines == [notChecked])
    }

    /// One that was running already opens it, or it was on another Space. Nobody asked about it before.
    @Test(arguments: [FakeMac.OffScreen.tab, .otherSpace], bothRuns) func aNewWindowBehindTheDockIsSaid(from place: FakeMac.OffScreen, arguments: [String]) throws {
        for (isReported, kind, isSaid) in [(true, AppWindow.Kind.ordinary, true), (false, .ordinary, true), (true, .other, false)] {
            for givesNumbers in [true, false] {
                let mac = FakeMac(displays: [withDock, right], givesNumbers: givesNumbers)
                mac.add(notes, rect(300, 300, 800, 600))
                let new = mac.add(notes, behindTheDock, kind: kind, reported: false, offScreen: place)
                mac.beforeLastList { $0.change(new) { ($0.isListed, $0.isReported, $0.offScreen) = (true, isReported, nil) } }
                let report = try gather(arguments, on: mac)
                #expect(report.lines == [isSaid ? notChecked : nothingLost], "\(isReported) \(kind) \(givesNumbers): \(report.text)")
            }
        }
    }

    /// The report names it, or its application, already.
    @Test(arguments: bothRuns) func aNewWindowThatIsNamedIsSaidOnce(arguments: [String]) throws {
        for (behavior, frame, line) in [
            (FakeMac.Behavior.normal, lost, "One application window (Notes) is now out of reach. Run the command again. ERR: 1014"),
            (.givesNoAnswerWhenReadAgain, behindTheDock, "One application did not answer (Notes). ERR: 1009"),
        ] {
            let mac = FakeMac(displays: [withDock, right], behaviors: [1: behavior])
            mac.add(notes, rect(300, 300, 800, 600))
            let new = mac.add(notes, frame, reported: false, offScreen: .tab)
            mac.beforeLastList { $0.change(new) { ($0.isListed, $0.offScreen) = (true, nil) } }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [line], "\(report.text)")
        }
    }

    /// Its application was hidden at the start. The bar has two places within a display.
    @Test(arguments: bothRuns) func aNewBarOfAnApplicationThatIsShownIsCompared(arguments: [String]) throws {
        let hidden = app(1, "Notes", hidden: true)
        for (aside, isSaid) in [(400.0, true), (0, false)] {
            let mac = FakeMac(displays: [withDock, right], applications: [hidden])
            mac.add(hidden, behindTheDock, kind: .other, reported: false)
            mac.beforeLastList {
                $0.show(hidden)
                $0.change(0) { ($0.isReported, $0.listedAside) = (true, CGVector(dx: aside, dy: 0)) }
            }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [isSaid ? notChecked : nothingLost], "\(report.text)")
        }
    }

    /// Only its application could say what it is, and nobody asks for one that was there from the start.
    @Test(arguments: bothRuns) func anOldWindowBehindTheDockCausesNoQuestion(arguments: [String]) throws {
        let mac = FakeMac(displays: [withDock, right])
        mac.add(notes, behindTheDock, reported: false)
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [nothingLost] && mac.asked.sorted() == ["Notes", "Safari"], "\(report.text)")
    }

    /// Every application has one, as wide as the display. macOS may not say whether it is open.
    @Test(arguments: bothRuns) func theMenuBarOfANewApplicationIsNoReason(arguments: [String]) throws {
        for offScreen in [nil, FakeMac.OffScreen.refused, .tab] {
            let mac = FakeMac(behaviors: [new.pid: .frozen])
            mac.open(new)
            mac.add(new, rect(0, 0, 3360, 30), reported: false, offScreen: offScreen)
            #expect(try gather(arguments, on: mac).lines == [nothingLost])
        }
    }

    /// It is asked only if the terminal may control it, and only until the run ends.
    @Test func aNewApplicationWithoutAnAnswerHoldsUpNothing() throws {
        for behavior in [FakeMac.Behavior.silentlyForbidden, .frozen, .neverAnswers, .normal] {
            let mac = FakeMac(displays: [withDock, right], behaviors: [new.pid: behavior])
            defer { mac.thaw() }
            mac.open(new)
            for _ in 0..<50 { mac.add(new, behindTheDock, kind: .other) }
            mac.slowDown(by: 0.05)
            let (limits, start) = (Limits(Settings()), ContinuousClock.now)
            let report = try gather(on: mac, limits: limits)
            #expect(report.lines == [notChecked] && .now - start < .seconds(3), "\(report.text)")
            #expect(mac.asked.contains("New") == (behavior != .silentlyForbidden))
            let count = mac.windowsRead
            Thread.sleep(forTimeInterval: 0.2)
            #expect(mac.windowsRead <= count + 1)
        }
    }
}
