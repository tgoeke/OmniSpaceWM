import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// A window that macOS lists as in view, while its application reports another place.
@Suite struct WrongPositionTests {
    private static let aside = CGVector(dx: 716, dy: -1190)
    private let again = "Choose Window > Center in the menu bar of the application. ERR: 1021"

    /// Both places are in reach, so nothing else would find it.
    private func mac(
        _ behavior: FakeMac.Behavior = .normal, _ frame: CGRect = elsewhere, aside: CGVector = Self.aside,
        displays: [Display] = [center, right, above], canNameApplications: Bool = true
    ) -> FakeMac {
        let mac = FakeMac(displays: displays, behaviors: [1: behavior], canNameApplications: canNameApplications)
        let window = mac.add(notes, frame)
        mac.change(window) { $0.listedAside = aside }
        return mac
    }

    // MARK: Finding it

    @Test func namesItsApplicationAndMovesItToTheMainDisplay() throws {
        let mac = mac()
        let report = try gather(on: mac)
        #expect(report.lines == [
            "Moved one window to the main display:", "  Notes: 1", "MSG: 1104", "One application window (Notes) may have been invisible. MSG: 1105",
        ])
        #expect(report.status == 0)
        // At its size.
        #expect(mac.frames == [rect(0, 30, 900, 700)])
    }

    @Test(arguments: [["--dry-run"], ["--dry-run", "--all"]]) func aDryRunOnlyNamesIt(arguments: [String]) throws {
        let mac = mac()
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [
            "Would move one window to the main display:", "  Notes: 1", "MSG: 1103", "One application window (Notes) may be invisible. MSG: 1105",
        ])
        #expect(report.status == 1 && mac.requests.isEmpty)
    }

    /// One of the two places can be out of reach. The window is still counted once.
    @Test(arguments: [(lost, CGVector(dx: -2000, dy: 0)), (inView, CGVector(dx: 5000, dy: 0)), (lost, CGVector(dx: 500, dy: 0))])
    func countsItOnceWhereverItIs(frame: CGRect, aside: CGVector) throws {
        let looked = try gather(["--dry-run"], on: mac(frame, aside))
        #expect(looked.lines == [
            "Would move one window to the main display:", "  Notes: 1", "MSG: 1103", "One application window (Notes) may be invisible. MSG: 1105",
        ])
        #expect(looked.status == 1)
        let mac = mac(frame, aside)
        let moved = try gather(on: mac)
        #expect(moved.status == 0 && moved.lines.count == 4 && mac.frames[0].origin == CGPoint(x: 0, y: 30), "\(moved.text)")
    }

    private func mac(_ frame: CGRect, _ aside: CGVector) -> FakeMac { mac(.normal, frame, aside: aside) }

    /// Rounding is at most about one point.
    @Test(arguments: [(10.0, 0.0, false), (0, -10, false), (7, 7, false), (10.1, 0, true), (0, -10.1, true), (8, 8, true)])
    func needsMoreThanTenPoints(dx: Double, dy: Double, isFound: Bool) throws {
        let mac = mac(aside: CGVector(dx: dx, dy: dy))
        let report = try gather(on: mac)
        #expect(report.text.contains("MSG: 1105") == isFound && mac.requests.isEmpty == !isFound, "\(report.text)")
    }

    /// Compared by number, so two windows of one application are never mixed up.
    @Test func movesOnlyTheRightOneOfTwo() throws {
        let mac = FakeMac()
        // Each is where the other one says that it is.
        mac.add(notes, elsewhere)
        let wrong = mac.add(notes, inView)
        mac.change(wrong) { $0.listedAside = CGVector(dx: elsewhere.minX - inView.minX, dy: elsewhere.minY - inView.minY) }
        let report = try gather(on: mac)
        #expect(mac.frames == [elsewhere, rect(0, 30, 900, 700)])
        #expect(report.lines.contains("  Notes: 1") && report.status == 0)
    }

    // MARK: Not naming others

    /// The difference stays the same, but the window moves.
    @Test(arguments: [[], ["--dry-run"]]) func aWindowThatIsBeingMovedIsNotNamed(arguments: [String]) throws {
        let mac = mac(aside: CGVector(dx: 40, dy: 0))
        mac.change(0) { $0.movesOn = CGVector(dx: 50, dy: 0) }
        let report = try gather(arguments, on: mac)
        #expect(report.text == "No windows out of reach on the visible Spaces. MSG: 1101" && report.status == 0)
        #expect(mac.requests.isEmpty)
    }

    @Test func aWindowThatHasJustArrivedIsNotNamed() throws {
        let mac = mac()
        // After the first list.
        mac.beforeMoving { $0.change(0) { $0.listedAside = .zero } }
        #expect(try gather(on: mac).text == "No windows out of reach on the visible Spaces. MSG: 1101")
        #expect(mac.requests.isEmpty)
    }

    @Test func leavesHiddenMinimizedAndFullscreenWindowsAndDialogsAlone() throws {
        let mac = FakeMac(applications: [notes, app(3, "Mail", hidden: true)])
        for kind in [AppWindow.Kind.minimized, .fullscreen, .other] { mac.add(notes, inView, kind: kind) }
        mac.add(app(3, "Mail"), inView)
        for window in 0..<4 { mac.change(window) { $0.listedAside = CGVector(dx: -400, dy: 200) } }
        let report = try gather(on: mac)
        #expect(!report.text.contains("invisible") && mac.requests.isEmpty && report.status == 0, "\(report.text)")
    }

    /// Without its number, nobody can say which window of the list it is.
    @Test func doesNotGuessWithoutANumber() throws {
        let mac = FakeMac(givesNumbers: false)
        mac.add(notes, inView)
        mac.change(0) { $0.listedAside = CGVector(dx: -400, dy: 200) }
        #expect(try !gather(on: mac).text.contains("invisible") && mac.requests.isEmpty)
    }

    @Test func rescuesLostWindowsAsBefore() throws {
        let mac = mac()
        mac.add(safari, lost)
        mac.add(safari, inView)
        let report = try gather(on: mac)
        #expect(report.lines == [
            "Moved 2 windows to the main display:", "  Notes: 1", "  Safari: 1", "MSG: 1104",
            "One application window (Notes) may have been invisible. MSG: 1105",
        ])
        #expect(mac.frames[2] == inView && report.status == 0)
    }

    // MARK: After the move

    @Test func saysIfBothPlacesStillDiffer() throws {
        for behavior in [FakeMac.Behavior.normal, .ignoresMoves, .movesBack] {
            let mac = mac(behavior)
            mac.change(0) { $0.staysAside = true }
            let report = try gather(on: mac)
            #expect(report.lines == ["One application window (Notes) still reports a wrong position and may be invisible. " + again], "\(behavior)")
            #expect(report.status == 1)
        }
    }

    /// macOS can list the new place a moment later.
    @Test func looksTwiceAfterTheMoveToo() throws {
        let mac = mac()
        mac.change(0) { $0.staysAside = true }
        mac.beforeLastList { mac in
            Thread.detachNewThread {
                Thread.sleep(forTimeInterval: 0.05)
                mac.change(0) { $0.listedAside = .zero }
            }
        }
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook) = (.zero, .milliseconds(300))
        let report = try gather(on: mac, limits: limits)
        #expect(report.status == 0 && report.text.contains("may have been invisible") && !report.text.contains("ERR"), "\(report.text)")
    }

    /// The person used the menu while the other windows were moved.
    @Test func leavesItAloneIfItWasCenteredMeanwhile() throws {
        let mac = mac()
        mac.afterSecondList { $0.change(0) { window in (window.frame, window.listedAside) = (inView, .zero) } }
        let report = try gather(on: mac)
        #expect(mac.frames == [inView] && mac.requests.isEmpty)
        #expect(report.lines == ["One application window (Notes) may have been invisible. MSG: 1105"] && report.status == 0)
    }

    /// Each window of one application is judged for itself.
    @Test func tellsTheWindowsOfOneApplicationApart() throws {
        let mac = mac()
        let other = mac.add(notes, inView)
        mac.change(other) { ($0.listedAside, $0.staysAside) = (CGVector(dx: -300, dy: 100), true) }
        let report = try gather(on: mac)
        #expect(report.lines == [
            "Moved one window to the main display:", "  Notes: 1", "MSG: 1104", "One application window (Notes) may have been invisible. MSG: 1105",
            "One application window (Notes) still reports a wrong position and may be invisible. " + again,
        ])
        #expect(report.status == 1)
    }

    /// Nothing says that it can be seen again.
    @Test func aWindowThatWasNotMovedMayStillBeInvisible() throws {
        let changed = mac()
        changed.afterSecondList { $0.changeDisplays() }
        for mac in [changed, mac(.givesNoAnswerWhenMoved)] {
            let report = try gather(on: mac)
            #expect(report.lines.contains("One application window (Notes) may be invisible. MSG: 1105"), "\(report.text)")
            #expect(report.text.contains("ERR: 1008") && !report.text.contains("have been") && report.status == 1, "\(report.text)")
        }
    }

    // MARK: Time and answers

    @Test func anApplicationThatQuitDuringThePauseIsNoSilence() throws {
        let mac = mac()
        // After the first list.
        mac.beforeMoving { $0.quit(notes) }
        let report = try gather(on: mac)
        #expect(report.text == "No windows out of reach on the visible Spaces. MSG: 1101" && report.status == 0, "\(report.text)")
    }

    /// With the default times. The other application uses up the time for reading.
    @Test func findsItBesideAFrozenApplication() throws {
        let mac = FakeMac(displays: [center, right, above], behaviors: [2: .neverAnswers])
        defer { mac.thaw() }
        mac.change(mac.add(notes, elsewhere)) { $0.listedAside = Self.aside }
        mac.add(safari, inView)
        let limits = Limits(Settings())
        let start = ContinuousClock.now
        let report = try gather(on: mac, limits: limits)
        #expect(.now - start < limits.whole)
        #expect(report.text.contains("may have been invisible") && report.text.contains("did not answer (Safari). ERR: 1009"), "\(report.text)")
        #expect(mac.frames == [rect(0, 30, 900, 700), inView] && report.status == 1)
    }

    /// It answered at first, and does not hold up the others.
    @Test(arguments: [FakeMac.Behavior.givesNoAnswerWhenReadAgain, .neverAnswersWhenReadAgain])
    func namesAnApplicationThatStopsAnswering(behavior: FakeMac.Behavior) throws {
        let mac = mac(behavior)
        defer { mac.thaw() }
        mac.add(safari, lost)
        var limits = Limits(Settings())
        (limits.request, limits.reading, limits.moving, limits.whole) = (.milliseconds(200), .milliseconds(300), .seconds(1), .milliseconds(1200))
        (limits.settle, limits.secondLook) = (.zero, .milliseconds(100))
        let start = ContinuousClock.now
        let report = try gather(on: mac, limits: limits)
        #expect(.now - start < limits.whole + limits.lastLook)
        #expect(report.lines == ["Moved one window to the main display:", "  Safari: 1", "MSG: 1104", "One application did not answer (Notes). ERR: 1009"])
        #expect(report.status == 1 && mac.frames[1] == rect(0, 30, 800, 600))
    }

    @Test func aPermissionThatWasTakenBackIsNoSilence() throws {
        let report = try gather(on: mac(.forbiddenWhenReadAgain))
        #expect(report.text.contains("ERR: 1010") && !report.text.contains("did not answer") && report.status == 1, "\(report.text)")
    }

    /// Then nothing is known about it, and the time that is left is for the lost windows.
    @Test func saysIfThereWasNoTimeForTheSecondLook() throws {
        let mac = mac()
        mac.add(safari, lost)
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook) = (.zero, .seconds(20))
        let start = ContinuousClock.now
        let report = try gather(on: mac, limits: limits)
        #expect(.now - start < .seconds(5))
        #expect(report.lines == [
            "Moved one window to the main display:", "  Safari: 1", "MSG: 1104", "Some windows could not be checked. Run the command again. ERR: 1015",
        ])
        #expect(report.status == 1 && mac.frames[0] == elsewhere)
    }

    /// A success is claimed only if both places were compared.
    @Test func withoutTimeAfterTheMoveItIsNoSuccess() throws {
        let mac = mac()
        mac.change(0) { $0.staysAside = true }
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook) = (.zero, .milliseconds(300))
        (limits.request, limits.moving, limits.whole) = (.milliseconds(100), .milliseconds(500), .milliseconds(550))
        let report = try gather(on: mac, limits: limits)
        #expect(report.text.contains("ERR: 1021") && report.status == 1, "\(report.text)")
    }

    @Test func theDefaultsLeaveTimeToMove() {
        let limits = Limits(Settings())
        #expect(limits.secondLook == .milliseconds(500))
        #expect(limits.reading + limits.request + limits.secondLook + limits.settle < limits.moving)
    }

    /// Neither the program nor its log has a field for a title. This looks at the log of such a run.
    @Test func theLogHasTheApplicationAndNothingElseAboutTheWindow() throws {
        let log = MemoryLog()
        let runLog = RunLog("gather-windows", pid: 1, to: log, start: Date())
        let logged = LoggedMac(mac(), log: runLog, start: .now)
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook) = (.zero, .zero)
        let report = Gather(GatherOptions(), limits: limits, start: .now).run(on: logged)
        _ = runLog.finish(report.logText, status: report.status)
        #expect(log.text.contains("Notes, window 1000: asked to move to (0, 30)") && log.text.contains("(Notes) may have been invisible. MSG: 1105"))
    }
}

/// Above the main display.
private let above = Display(vendor: 3, product: 3, isMain: false, frame: rect(0, -1890, 3360, 1890), usable: rect(0, -1860, 3360, 1860))
