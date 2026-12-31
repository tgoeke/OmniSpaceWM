import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// A window that macOS lists as in view, while its application reports another place.
@Suite struct WrongPositionTests {
    private static let aside = CGVector(dx: 716, dy: -1190)
    private let stillInvisible = "One application window (Notes) may still be invisible. "
        + "Click Notes in the Dock, then choose Window > Center in the menu bar. ERR: 1021"

    private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"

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

    /// Also one that is moved so slowly that each look finds it only one point further.
    @Test(arguments: [[], ["--dry-run"]]) func aWindowThatMovesSlowlyIsNotNamed(arguments: [String]) throws {
        let mac = mac(aside: CGVector(dx: 40, dy: 0))
        mac.change(0) { $0.movesOn = CGVector(dx: 1, dy: 0) }
        let report = try gather(arguments, on: mac)
        #expect(report.text == "No windows out of reach on the visible Spaces. MSG: 1101" && report.status == 0, "\(report.text)")
        #expect(mac.requests.isEmpty)
    }

    /// Somebody takes it just before the move.
    @Test func aWindowThatStartsToMoveIsLeftAloneAndNotNamed() throws {
        let mac = mac(aside: CGVector(dx: 40, dy: 0))
        mac.afterSecondLook { $0.change(0) { $0.movesOn = CGVector(dx: 1, dy: 0) } }
        let report = try gather(on: mac)
        #expect(report.text == "No windows out of reach on the visible Spaces. MSG: 1101" && report.status == 0, "\(report.text)")
        #expect(mac.requests.isEmpty)
    }

    /// The same for one that is moved anyway: it is out of reach, or `--all` moves it.
    @Test(arguments: [([], lost, CGVector(dx: -2000, dy: 0)), (["--all"], inView, CGVector(dx: 40, dy: 0))])
    func aWindowThatStartsToMoveIsNotNamedIfItIsRescued(arguments: [String], frame: CGRect, aside: CGVector) throws {
        let mac = mac(frame, aside)
        mac.afterSecondLook { $0.change(0) { $0.movesOn = CGVector(dx: 1, dy: 0) } }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"] && report.status == 0, "\(report.text)")
    }

    /// Its application reported the old place at first.
    @Test(arguments: [[], ["--dry-run"]]) func aWindowThatTheSecondLookFindsInReachIsNotNamed(arguments: [String]) throws {
        for isMinimized in [false, true] {
            let mac = mac(.normal, lost, aside: CGVector(dx: elsewhere.minX - lost.minX, dy: elsewhere.minY - lost.minY))
            // After the first list.
            mac.beforeMoving {
                $0.change(0) { window in
                    (window.frame, window.listedAside) = (elsewhere, .zero)
                    if isMinimized { window.kind = .minimized }
                }
            }
            let report = try gather(arguments, on: mac)
            #expect(report.text.hasPrefix("No windows out of reach on the visible Spaces.") && report.status == 0, "\(report.text)")
            #expect(report.text.contains("1 minimized") == isMinimized && mac.requests.isEmpty)
        }
    }

    @Test(arguments: [[], ["--dry-run"]]) func aWindowThatClosedDuringThePauseIsNotNamed(arguments: [String]) throws {
        let mac = mac(.normal, lost, aside: CGVector(dx: -2000, dy: 0))
        // After the first list.
        mac.beforeMoving { $0.change(0) { $0.isClosed = true } }
        let report = try gather(arguments, on: mac)
        #expect(report.text == "No windows out of reach on the visible Spaces. MSG: 1101" && report.status == 0, "\(report.text)")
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

    /// Without its number, nobody can say which window of the list it is. So it was not compared.
    @Test(arguments: [[], ["--dry-run"]]) func doesNotGuessWithoutANumber(arguments: [String]) throws {
        let mac = FakeMac(givesNumbers: false)
        mac.add(notes, inView)
        mac.change(0) { $0.listedAside = CGVector(dx: -400, dy: 200) }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notChecked] && report.status == 1 && mac.requests.isEmpty, "\(report.text)")
    }

    /// The same after its move, if it was out of reach.
    @Test(arguments: [true, false]) func comparesAWindowWithoutANumberAfterItsMove(staysAside: Bool) throws {
        let mac = FakeMac(givesNumbers: false)
        mac.add(notes, lost)
        mac.change(0) { ($0.listedAside, $0.staysAside) = (CGVector(dx: -2000, dy: 0), staysAside) }
        if staysAside { mac.afterFirstMove { $0.change(0) { $0.listedAside = CGVector(dx: 500, dy: 0) } } }
        let report = try gather(on: mac)
        #expect(report.lines == ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"] + (staysAside ? [notChecked] : []), "\(report.text)")
        #expect(report.status == (staysAside ? 1 : 0))
    }

    /// One is behind a tab, so macOS does not list it, and the other one is where its application says.
    @Test func aWindowWithoutANumberThatIsNotListedIsNoProblem() throws {
        let mac = FakeMac(givesNumbers: false)
        mac.add(notes, inView)
        mac.add(notes, elsewhere, offScreen: .tab)
        let report = try gather(on: mac)
        #expect(report.text == "No windows out of reach on the visible Spaces. MSG: 1101" && report.status == 0, "\(report.text)")
    }

    /// The same beside a helper window that the application does not report. Its size shows that it is another window.
    @Test func aHelperWindowIsNotTakenForAWindowBehindATab() throws {
        let mac = FakeMac(givesNumbers: false)
        mac.add(notes, inView)
        mac.add(notes, elsewhere, offScreen: .tab)
        mac.add(notes, rect(1500, 900, 300, 200), reported: false)
        let report = try gather(on: mac)
        #expect(report.text == "No windows out of reach on the visible Spaces. MSG: 1101" && report.status == 0, "\(report.text)")
    }

    /// It moved only for a moment, and its places are still apart at the end.
    @Test(arguments: [[], ["--dry-run"]]) func comparesAWindowThatMovedBetweenTheTwoLooks(arguments: [String]) throws {
        let mac = mac(aside: CGVector(dx: 100, dy: 0))
        // After the first list.
        mac.beforeMoving { $0.change(0) { $0.frame.origin.x += 1 } }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [arguments.isEmpty ? stillInvisible : notChecked] && report.status == 1, "\(report.text)")
        #expect(mac.requests.isEmpty)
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
            #expect(report.lines == [stillInvisible], "\(behavior)")
            #expect(report.status == 1)
        }
    }

    /// The two places agreed at first.
    @Test func findsAWindowWhosePlacesAreApartOnlyAfterTheMove() throws {
        let mac = mac(.normal, inView, aside: .zero)
        mac.afterFirstMove { $0.change(0) { $0.listedAside = CGVector(dx: 40, dy: 0) } }
        let report = try gather(["--all"], on: mac)
        #expect(!mac.requests.isEmpty && report.lines == [stillInvisible] && report.status == 1, "\(report.text)")
    }

    /// macOS can list the new place a moment later.
    @Test func looksTwiceAfterTheMoveToo() throws {
        let mac = mac()
        mac.change(0) { $0.staysAside = true }
        mac.afterFirstMove { mac in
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
        mac.afterSecondLook { $0.change(0) { window in (window.frame, window.listedAside) = (inView, .zero) } }
        let report = try gather(on: mac)
        #expect(mac.frames == [inView] && mac.requests.isEmpty)
        #expect(report.lines == ["One application window (Notes) may have been invisible. MSG: 1105"] && report.status == 0)
    }

    /// The application still reports the same place, but macOS lists the window there now.
    @Test func leavesItAloneIfMacOSHasCaughtUp() throws {
        let mac = mac()
        mac.afterSecondLook { $0.change(0) { $0.listedAside = .zero } }
        let report = try gather(on: mac)
        #expect(mac.frames == [elsewhere] && mac.requests.isEmpty)
        #expect(report.lines == ["One application window (Notes) may have been invisible. MSG: 1105"] && report.status == 0, "\(report.text)")
    }

    /// Then nobody knows whether the two places still differ.
    @Test func doesNotMoveItIfMacOSGivesNoListBeforeTheMove() throws {
        let mac = mac()
        mac.afterSecondLook { $0.loseLists() }
        let report = try gather(on: mac)
        #expect(mac.requests.isEmpty)
        #expect(report.lines == [
            "One application window (Notes) may be invisible. MSG: 1105", "Some windows could not be checked. Run the command again. ERR: 1015",
        ])
        #expect(report.status == 1)
    }

    /// It was not moved, so nothing can have moved late. The last look compares its places after all.
    @Test func saysWhatTheLastLookFoundIfMacOSGaveNoListBeforeTheMove() throws {
        for agrees in [false, true] {
            let mac = mac()
            mac.afterSecondLook { mac in
                mac.loseNextList()
                if agrees { mac.change(0) { $0.listedAside = .zero } }
            }
            let report = try gather(on: mac)
            #expect(mac.requests.isEmpty && report.status == (agrees ? 0 : 1))
            #expect(report.lines == [
                agrees ? "One application window (Notes) may have been invisible. MSG: 1105"
                    : stillInvisible,
            ])
        }
    }

    /// macOS catches up while it is asked for the windows that are not on the screen. Its list of those on the screen would be
    /// old by then, so the move must not wait for the other one.
    @Test func neverMovesItBecauseOfAnOldList() throws {
        let mac = mac()
        mac.afterSecondLook {
            $0.duringOffScreenList { mac in
                guard mac.requests.isEmpty else { return }
                mac.change(0) { $0.listedAside = .zero }
                mac.afterFirstMove { _ in Issue.record("A window whose places agreed was moved") }
            }
        }
        #expect(try gather(on: mac).status == 0)
    }

    /// It stood still again after a short movement just before it was moved.
    @Test(arguments: [([], lost, CGVector(dx: -2000, dy: 0)), (["--all"], inView, CGVector(dx: 40, dy: 0))])
    func comparesAWindowThatStartedToMoveAfterItsRescueToo(arguments: [String], frame: CGRect, aside: CGVector) throws {
        let mac = mac(frame, aside)
        mac.change(0) { $0.staysAside = true }
        mac.afterSecondLook { $0.change(0) { $0.frame.origin.x += 1 } }
        mac.afterFirstMove { $0.change(0) { $0.listedAside = CGVector(dx: 40, dy: 0) } }
        let report = try gather(arguments, on: mac)
        #expect(!mac.requests.isEmpty)
        #expect(report.lines == [stillInvisible] && report.status == 1)
    }

    /// The same for one that was left alone because of the movement.
    @Test func comparesAWindowThatWasLeftAloneInMotionToo() throws {
        for agrees in [false, true] {
            let mac = mac()
            mac.afterSecondLook { mac in
                mac.change(0) { $0.frame.origin.x += 1 }
                if agrees { mac.duringOffScreenList { $0.change(0) { $0.listedAside = .zero } } }
            }
            let report = try gather(on: mac)
            #expect(mac.requests.isEmpty)
            #expect(report.text.contains("ERR: 1021") == !agrees && report.status == (agrees ? 0 : 1), "\(report.text)")
        }
    }

    // MARK: Another Space

    /// Its application reports a place out of reach then.
    @Test(arguments: [[], ["--all"], ["--dry-run"], ["--dry-run", "--all"]])
    func leavesAWindowAloneThatWentToAnotherSpace(arguments: [String]) throws {
        let leave: @Sendable (FakeMac) -> Void = {
            $0.change(0) { ($0.frame, $0.listedAside, $0.isListed, $0.offScreen) = (lost, .zero, false, .otherSpace) }
        }
        // During the pause, after the first list.
        let mac = mac()
        mac.beforeMoving(leave)
        let report = try gather(arguments, on: mac)
        #expect(mac.requests.isEmpty && report.status == 0 && !report.text.contains("invisible") && !report.text.contains("MSG: 1103"), "\(report.text)")
        // Just before the move.
        let later = self.mac()
        later.afterSecondLook(leave)
        let last = try gather(arguments, on: later)
        #expect(later.requests.isEmpty && last.status == (arguments.contains("--dry-run") ? 1 : 0), "\(last.text)")
    }

    /// The same, but macOS does not say whether the window is still here. It was in reach before, so nothing shows that it is lost.
    @Test(arguments: [[], ["--all"], ["--dry-run"], ["--dry-run", "--all"]])
    func leavesAWindowAloneThatMayHaveGoneToAnotherSpace(arguments: [String]) throws {
        let leave: @Sendable (FakeMac) -> Void = {
            $0.change(0) { ($0.frame, $0.listedAside, $0.isListed, $0.offScreen) = (lost, .zero, false, .refused) }
        }
        let mac = mac()
        mac.beforeMoving(leave)
        let report = try gather(arguments, on: mac)
        #expect(mac.requests.isEmpty && report.status == 1)
        #expect(report.lines == ["Some windows could not be checked. Run the command again. ERR: 1015"])
        if arguments.contains("--dry-run") { return }
        // Just before the move.
        let later = self.mac()
        later.afterSecondLook(leave)
        let last = try gather(arguments, on: later)
        #expect(later.requests.isEmpty && last.status == 1)
        #expect(last.lines == [
            "One application window (Notes) may be invisible. MSG: 1105", "Some windows could not be checked. Run the command again. ERR: 1015",
        ])
    }

    /// One that was out of reach from the start is lost, whatever macOS says.
    @Test func rescuesALostWindowEvenIfItCannotBeCompared() throws {
        let mac = mac(lost, CGVector(dx: -2000, dy: 0))
        mac.afterSecondLook { $0.loseNextList() }
        let report = try gather(on: mac)
        #expect(mac.frames[0].origin == CGPoint(x: 0, y: 30) && report.status == 0, "\(report.text)")
    }

    /// It was in reach at first, so it is not lost for sure, whatever its application says later.
    @Test func leavesAWindowAloneThatOnlyTheSecondLookFindsOutOfReach() throws {
        let mac = mac()
        mac.beforeMoving { $0.change(0) { ($0.frame, $0.listedAside) = (lost, CGVector(dx: -2000, dy: 0)) } }
        mac.afterSecondLook { $0.change(0) { ($0.isListed, $0.offScreen) = (false, .refused) } }
        let report = try gather(on: mac)
        #expect(mac.requests.isEmpty && report.lines == [notChecked] && report.status == 1, "\(report.text)")
    }

    /// Its application gives no answer after the pause, but does just before the move.
    @Test(arguments: [(inView, CGVector(dx: 40, dy: 0), FakeMac.OffScreen.otherSpace), (inView, CGVector(dx: 40, dy: 0), .refused),
        (lost, CGVector(dx: -2000, dy: 0), .otherSpace)])
    func leavesItAloneOnAnotherSpaceEvenIfItsApplicationWasSilent(frame: CGRect, aside: CGVector, offScreen: FakeMac.OffScreen) throws {
        for arguments in [["--all"], ["--dry-run", "--all"]] {
            let mac = mac(frame, aside)
            mac.beforeMoving { $0.change(0) { ($0.isListed, $0.offScreen, $0.answersOnlyLooks) = (false, offScreen, 0) } }
            mac.afterSecondLook { $0.change(0) { $0.answersOnlyLooks = .max } }
            let report = try gather(arguments, on: mac)
            #expect(mac.requests.isEmpty && report.status == 1)
            #expect(report.text.contains("ERR: 1009") && !report.text.contains("MSG: 1103"), "\(report.text)")
        }
    }

    /// The same, but macOS still listed it here while its application was silent.
    @Test(arguments: [(["--all"], inView, CGVector(dx: 40, dy: 0)), ([], lost, CGVector(dx: -2000, dy: 0))])
    func leavesItAloneIfItWentToAnotherSpaceAfterItsApplicationWasSilent(arguments: [String], frame: CGRect, aside: CGVector) throws {
        let mac = mac(frame, aside)
        mac.beforeMoving { $0.change(0) { $0.answersOnlyLooks = 0 } }
        mac.afterSecondLook { $0.change(0) { ($0.isListed, $0.offScreen, $0.answersOnlyLooks) = (false, .otherSpace, .max) } }
        let report = try gather(arguments, on: mac)
        #expect(mac.requests.isEmpty && report.text.contains("ERR: 1009") && !report.text.contains("1104") && report.status == 1, "\(report.text)")
        // The same if there was no time for the second look.
        let later = self.mac(frame, aside)
        later.afterSecondLook { $0.change(0) { ($0.isListed, $0.offScreen) = (false, .otherSpace) } }
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook) = (.zero, .seconds(20))
        let last = try gather(arguments, on: later, limits: limits)
        #expect(later.requests.isEmpty && last.lines == [notChecked] && last.status == 1, "\(last.text)")
    }

    // MARK: Without an answer from macOS

    /// With `--all`, it still had to go to the main display.
    @Test func aWindowThatAllDidNotMoveIsNoSuccess() throws {
        let mac = mac(inView, CGVector(dx: 40, dy: 0))
        mac.afterSecondLook { mac in
            mac.loseNextList()
            mac.change(0) { $0.listedAside = .zero }
        }
        let report = try gather(["--all"], on: mac)
        #expect(mac.requests.isEmpty && report.status == 1 && report.text.contains("ERR: 1015"), "\(report.text)")
    }

    /// Nor is one a problem that went to another Space after that, or that somebody minimized.
    @Test(arguments: [true, false]) func aWindowThatAllDidNotMoveIsNoProblemIfItIsGone(isMinimized: Bool) throws {
        let mac = mac(inView, CGVector(dx: 40, dy: 0))
        mac.afterSecondLook { mac in
            mac.loseNextList()
            mac.beforeLastList {
                $0.change(0) { window in
                    if isMinimized { window.kind = .minimized } else { (window.isListed, window.offScreen) = (false, .otherSpace) }
                }
            }
        }
        let report = try gather(["--all"], on: mac)
        #expect(mac.requests.isEmpty && report.status == 0, "\(report.text)")
        #expect(report.lines == ["One application window (Notes) may have been invisible. MSG: 1105"])
    }

    /// With `--all`, its application takes it back to another display while the run still goes on. If it is at a third place,
    /// somebody took it there.
    @Test(arguments: [true, false]) func aWindowThatGoesBackAtTheEndWasNotMoved(isBack: Bool) throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.beforeLastList { $0.change(0) { $0.frame = isBack ? inView : inView.offsetBy(dx: 100, dy: 300) } }
        let report = try gather(["--all"], on: mac)
        #expect(!mac.requests.isEmpty)
        #expect(report.text.contains("ERR: 1007") == isBack && report.text.contains("MSG: 1104") == !isBack, "\(report.text)")
        #expect(report.status == (isBack ? 1 : 0))
        // The same for one whose two places were apart, which is moved without `--all` too.
        for arguments in [[], ["--all"]] {
            let mac = self.mac(inView, CGVector(dx: 40, dy: 0))
            mac.beforeLastList { mac in
                if !mac.requests.isEmpty { mac.change(0) { $0.frame = isBack ? inView : inView.offsetBy(dx: 100, dy: 300) } }
            }
            let report = try gather(arguments, on: mac)
            #expect(!mac.requests.isEmpty)
            #expect(report.text.contains("ERR: 1007") == isBack && report.text.contains("MSG: 1104") == !isBack, "\(report.text)")
            #expect(report.text.contains("(Notes) may have been invisible") && report.status == (isBack ? 1 : 0), "\(report.text)")
        }
    }

    /// Its application reported this place before the move too, but only the move made it true.
    @Test(arguments: [[], ["--all"]]) func aWindowThatWasToStayWhereItWasIsASuccess(arguments: [String]) throws {
        let mac = mac(rect(0, 30, 900, 700), CGVector(dx: 716, dy: 300))
        let report = try gather(arguments, on: mac)
        #expect(!mac.requests.isEmpty && report.text.contains("MSG: 1104") && report.status == 0, "\(report.text)")
    }

    /// It is on the main display already, so there was nothing to do.
    @Test func aWindowThatAllDidNotHaveToMoveIsASuccess() throws {
        let mac = mac(elsewhere, CGVector(dx: 40, dy: 0))
        mac.afterSecondLook { mac in
            mac.loseNextList()
            mac.change(0) { $0.listedAside = .zero }
        }
        let report = try gather(["--all"], on: mac)
        #expect(mac.requests.isEmpty && report.status == 0, "\(report.text)")
        #expect(report.lines == ["One application window (Notes) may have been invisible. MSG: 1105"])
    }

    /// The last list shows it out of reach, but then it closes, or somebody minimizes it.
    @Test(arguments: [false, true]) func aWindowThatIsGoneAfterTheLastListIsNotOutOfReach(isMinimized: Bool) throws {
        let mac = mac()
        mac.afterFirstMove { $0.change(0) { $0.listedAside = CGVector(dx: 5051, dy: 0) } }
        mac.duringOffScreenList { mac in
            guard !mac.requests.isEmpty else { return }
            mac.change(0) { if isMinimized { $0.kind = .minimized } else { $0.isClosed = true } }
        }
        let report = try gather(on: mac)
        #expect(!report.text.contains("ERR") && report.status == 0, "\(report.text)")
    }

    /// The last list does not show it, and the last look finds it out of reach.
    @Test func aWindowThatOnlyTheLastLookFindsIsJudged() throws {
        let mac = mac()
        mac.beforeLastList { mac in
            if !mac.requests.isEmpty { mac.change(0) { $0.isListed = false } }
        }
        mac.duringOffScreenList { mac in
            guard !mac.requests.isEmpty else { return }
            mac.beforeLastList { _ in }
            mac.change(0) { ($0.frame, $0.listedAside, $0.isListed) = (lost, .zero, true) }
        }
        let report = try gather(on: mac)
        #expect(report.text.contains("(Notes) is now out of reach") && report.status == 1, "\(report.text)")
    }

    /// The displays change while the last list is read, also if no places are to compare.
    @Test func noticesDisplaysThatChangeAtTheEnd() throws {
        let ordinary = FakeMac()
        ordinary.add(notes, lost)
        for mac in [mac(), ordinary] {
            mac.beforeLastList { mac in
                if !mac.requests.isEmpty { mac.changeDisplays() }
            }
            let report = try gather(on: mac)
            #expect(report.text.contains("ERR: 1005") && report.status == 1, "\(report.text)")
        }
    }

    /// The second look found it in reach. Without a new list at the end, its place in the first one says nothing.
    @Test(arguments: [true, false]) func anOldPlaceIsNotReportedAsTheNewOne(isListed: Bool) throws {
        let mac = FakeMac(displays: [center, right, above], givesOffScreenList: false)
        mac.change(mac.add(notes, lost)) { $0.listedAside = CGVector(dx: 500, dy: 0) }
        mac.beforeMoving { $0.change(0) { ($0.frame, $0.listedAside, $0.isListed) = (elsewhere, .zero, isListed) } }
        // After the second look.
        mac.beforeLastList { $0.loseLists() }
        let report = try gather(on: mac)
        #expect(report.lines == ["Some windows could not be checked. Run the command again. ERR: 1015"] && report.status == 1, "\(report.text)")
    }

    /// One list at the start, and one at the end.
    @Test(arguments: [[], ["--dry-run"]]) func asksForNoListIfNothingIsToCompare(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        #expect(try gather(arguments, on: mac).status == 0 && mac.listReads == 2)
    }

    /// The application finds it in reach, but macOS does not say where it is.
    @Test(arguments: [[], ["--dry-run"]]) func usesTheNewPlaceEvenIfItCannotBeCompared(arguments: [String]) throws {
        let mac = mac(lost, CGVector(dx: -2000, dy: 0))
        mac.beforeMoving {
            $0.change(0) { ($0.frame, $0.listedAside, $0.isListed, $0.offScreen) = (elsewhere, .zero, false, .refused) }
        }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == ["Some windows could not be checked. Run the command again. ERR: 1015"] && report.status == 1)
        #expect(mac.requests.isEmpty)
    }

    /// The place is in reach, but macOS does not say whether the window is open here, or says that it is not.
    @Test(arguments: [FakeMac.OffScreen.refused, .otherSpace]) func aWindowThatIsNotSeenAfterTheMoveIsNoSuccess(offScreen: FakeMac.OffScreen) throws {
        let mac = mac()
        mac.afterFirstMove { $0.change(0) { ($0.isListed, $0.offScreen) = (false, offScreen) } }
        let report = try gather(on: mac)
        #expect(report.lines == [
            "Moved one window to the main display:", "  Notes: 1", "MSG: 1104", "One application window (Notes) may be invisible. MSG: 1105",
            "Some windows could not be checked. Run the command again. ERR: 1015",
        ])
        #expect(report.status == 1)
    }

    /// The application goes back to the wrong place after the last request, while macOS still lists the new one.
    @Test func readsBothPlacesAgainAfterTheMove() throws {
        let mac = mac()
        mac.beforeLastList { mac in
            guard !mac.requests.isEmpty else { return }
            mac.change(0) { window in
                (window.frame, window.listedAside) = (elsewhere, CGVector(dx: -elsewhere.minX, dy: 30 - elsewhere.minY))
            }
        }
        let report = try gather(on: mac)
        #expect(report.text.contains("ERR: 1021") && !report.text.contains("have been") && report.status == 1, "\(report.text)")
    }

    /// Somebody drags it after the move. That is no wrong position, but nobody can compare its places.
    @Test func aWindowThatMovesAfterTheMoveDoesNotReportAWrongPosition() throws {
        let mac = mac()
        mac.change(0) { $0.staysAside = true }
        mac.afterFirstMove { $0.change(0) { $0.movesOn = CGVector(dx: 1, dy: 0) } }
        let report = try gather(on: mac)
        #expect(report.lines == [
            "Moved one window to the main display:", "  Notes: 1", "MSG: 1104", "Some windows could not be checked. Run the command again. ERR: 1015",
        ])
        #expect(report.status == 1)
    }

    /// macOS gives no complete last list, and the window is not in it.
    @Test func aWindowThatTheLastListDoesNotShowIsNoSuccess() throws {
        let mac = FakeMac(displays: [center, right, above], givesOffScreenList: false)
        mac.change(mac.add(notes, elsewhere)) { $0.listedAside = Self.aside }
        mac.afterFirstMove { $0.change(0) { $0.isListed = false } }
        let report = try gather(on: mac)
        #expect(report.text.contains("may be invisible. MSG: 1105") && report.text.contains("ERR: 1015") && report.status == 1, "\(report.text)")
    }

    /// Each window of one application is judged for itself.
    @Test func tellsTheWindowsOfOneApplicationApart() throws {
        let mac = mac()
        let other = mac.add(notes, inView)
        mac.change(other) { ($0.listedAside, $0.staysAside) = (CGVector(dx: -300, dy: 100), true) }
        let report = try gather(on: mac)
        #expect(report.lines == [
            "Moved one window to the main display:", "  Notes: 1", "MSG: 1104", "One application window (Notes) may have been invisible. MSG: 1105",
            stillInvisible,
        ])
        #expect(report.status == 1)
    }

    /// Nothing says that it can be seen again.
    @Test func aWindowThatWasNotMovedMayStillBeInvisible() throws {
        let report = try gather(on: mac(.givesNoAnswerWhenMoved))
        #expect(report.lines.contains("One application window (Notes) may be invisible. MSG: 1105"), "\(report.text)")
        #expect(report.text.contains("ERR: 1008") && !report.text.contains("have been") && report.status == 1, "\(report.text)")
        // Its places were compared with displays that are others now.
        let changed = mac()
        changed.afterSecondLook { $0.changeDisplays() }
        #expect(try gather(on: changed).lines == ["The displays may have changed. Run the command again. ERR: 1005"])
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

    /// With the default times. One application uses up the time for reading, and another one the time for moving. So nobody
    /// is asked at the last look, which is no silence.
    @Test func anApplicationThatWasNotAskedIsNotNamed() throws {
        let mail = app(3, "Mail")
        let mac = FakeMac(
            displays: [center, right, above], applications: [notes, safari, mail], behaviors: [2: .stuckWhenMoved, 3: .neverAnswers])
        defer { mac.thaw() }
        mac.change(mac.add(notes, elsewhere)) { $0.listedAside = Self.aside }
        mac.add(safari, lost)
        mac.add(mail, inView)
        let report = try gather(on: mac, limits: Limits(Settings()))
        #expect(report.lines.starts(with: ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]), "\(report.text)")
        #expect(report.lines.contains("One application did not answer (Mail). ERR: 1009") && mac.checked == ["Mail"], "\(report.text)")
        #expect(report.lines.last == notChecked && report.status == 1, "\(report.text)")
    }

    /// Both windows have two places, and one application freezes during the pause.
    @Test func findsItBesideAnApplicationThatFreezesDuringThePause() throws {
        let mac = mac()
        defer { mac.thaw() }
        mac.change(mac.add(safari, elsewhere)) { $0.listedAside = Self.aside }
        // After the first list.
        mac.beforeMoving { $0.freeze(notes) }
        var limits = quick
        let start = ContinuousClock.now
        let report = try gather(on: mac, limits: limits)
        #expect(.now - start < limits.whole)
        #expect(mac.frames == [elsewhere, rect(0, 30, 900, 700)])
        #expect(report.lines == [
            "Moved one window to the main display:", "  Safari: 1", "MSG: 1104", "One application did not answer (Notes). ERR: 1009",
            "One application window (Safari) may have been invisible. MSG: 1105",
        ])
        // The same after the move.
        limits.whole = .milliseconds(2500)
        let later = self.mac()
        defer { later.thaw() }
        later.change(later.add(safari, elsewhere)) { $0.listedAside = Self.aside }
        later.beforeLastList { if $0.requests.count == 2 { $0.freeze(notes) } }
        let last = try gather(on: later, limits: limits)
        #expect(last.text.contains("window (Safari) may have been invisible") && last.text.contains("window (Notes) may be invisible"), "\(last.text)")
        #expect(last.text.contains("ERR: 1015") && !last.text.contains("ERR: 1021") && last.status == 1)
        // It is named, and could be silent because of the permission.
        #expect(last.text.contains("did not answer (Notes). ERR: 1009") && later.checked == ["Notes"], "\(last.text)")
    }

    private var quick: Limits {
        var limits = Limits(Settings())
        (limits.request, limits.reading, limits.moving, limits.whole) = (.milliseconds(400), .milliseconds(500), .milliseconds(1500), .milliseconds(1800))
        (limits.settle, limits.secondLook, limits.lastLook) = (.zero, .milliseconds(100), .milliseconds(200))
        return limits
    }

    /// One application freezes at the last look, and macOS is slow to say whether the terminal may control another one.
    @Test func theLastLookLeavesTimeForTheMessage() throws {
        let mac = FakeMac(displays: [center, right, above], behaviors: [2: .frozen], mayControlTakes: 3)
        defer { mac.thaw() }
        mac.change(mac.add(notes, elsewhere)) { $0.listedAside = Self.aside }
        mac.change(0) { $0.staysAside = true }
        mac.afterFirstMove { $0.freeze(notes) }
        var limits = Limits(Settings())
        (limits.request, limits.reading, limits.moving, limits.whole) = (.seconds(2), .milliseconds(2100), .seconds(3), .milliseconds(3100))
        (limits.settle, limits.secondLook, limits.lastLook) = (.zero, .milliseconds(600), .milliseconds(800))
        let start = ContinuousClock.now
        let report = try gather(on: mac, limits: limits)
        #expect(.now - start < limits.whole + .milliseconds(200))
        #expect(report.text.contains("2 applications did not answer (Notes, Safari). ERR: 1009") && report.text.contains("ERR: 1015"), "\(report.text)")
    }

    /// Then no places were compared at the start, and nobody did it later.
    @Test(arguments: [[], ["--dry-run"]]) func withoutTheFirstListItIsNoSuccess(arguments: [String]) throws {
        let mac = mac()
        mac.loseNextList()
        let report = try gather(arguments, on: mac)
        #expect(report.lines == ["Some windows could not be checked. Run the command again. ERR: 1015"] && report.status == 1, "\(report.text)")
        // Nothing was to compare.
        let empty = FakeMac()
        empty.add(notes, inView, kind: .minimized)
        empty.loseNextList()
        #expect(try gather(arguments, on: empty).status == 0)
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
        #expect(.now - start < limits.whole)
        #expect(report.lines == ["Moved one window to the main display:", "  Safari: 1", "MSG: 1104", "One application did not answer (Notes). ERR: 1009"])
        #expect(report.status == 1 && mac.frames[1] == rect(0, 30, 800, 600))
    }

    @Test func aPermissionThatWasTakenBackIsNoSilence() throws {
        let report = try gather(on: mac(.forbiddenWhenReadAgain))
        #expect(report.text.contains("ERR: 1010") && !report.text.contains("did not answer") && report.status == 1, "\(report.text)")
    }

    /// The same after the move.
    @Test func aPermissionThatWasTakenBackAtTheEndIsNamed() throws {
        let mac = mac()
        mac.beforeLastList { mac in
            if !mac.requests.isEmpty { mac.forbid(notes) }
        }
        let report = try gather(on: mac)
        #expect(report.text.contains("ERR: 1010") && report.text.contains("ERR: 1015") && report.status == 1, "\(report.text)")
    }

    /// Nobody can add this one to the list of the permission, so no other message would say it.
    @Test func aRefusalOfAnApplicationThatCannotBeAllowedIsNoSuccess() throws {
        let tool = Application(pid: 1, name: "Tool", bundleID: nil, isHidden: false, isBackground: false)
        let mac = FakeMac(applications: [tool], behaviors: [1: .forbiddenWhenReadAgain])
        mac.change(mac.add(tool, inView)) { $0.listedAside = CGVector(dx: 100, dy: 0) }
        let report = try gather(on: mac)
        #expect(report.lines == [notChecked] && report.status == 1, "\(report.text)")
    }

    /// Its answers for both windows take longer together than one request may.
    @Test func waitsForEachWindowOfASlowApplication() throws {
        let mac = FakeMac(displays: [center, right, above], lookTakes: 0.6)
        for _ in 0..<2 { mac.change(mac.add(notes, elsewhere)) { $0.listedAside = Self.aside } }
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook, limits.moving, limits.whole) = (.zero, .zero, .seconds(20), .seconds(24))
        let report = try gather(on: mac, limits: limits)
        #expect(report.text.contains("2 application windows (Notes) may have been invisible") && report.status == 0, "\(report.text)")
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
        #expect(report.lines.suffix(2) == [
            "One application window (Notes) may be invisible. MSG: 1105", "Some windows could not be checked. Run the command again. ERR: 1015",
        ])
        #expect(report.status == 1)
    }

    /// Each answer fits into the limit of one request, but not both one after the other.
    @Test func waitsForBothPlacesAtTheSameTime() throws {
        let mac = FakeMac(displays: [center, right, above], listTakes: 0.6, lookTakes: 0.6)
        mac.change(mac.add(notes, elsewhere)) { $0.listedAside = Self.aside }
        let report = try gather(on: mac)
        #expect(report.status == 0 && report.text.contains("may have been invisible"), "\(report.text)")
    }

    /// The application stops answering at its second window.
    @Test func keepsTheAnswerForAWindowBesideOneWithoutAnAnswer() throws {
        let mac = mac()
        mac.change(mac.add(notes, elsewhere)) { $0.listedAside = Self.aside }
        // Each was read again after the pause and before its move.
        mac.change(1) { $0.answersOnlyLooks = 2 }
        let report = try gather(on: mac)
        #expect(report.lines.suffix(3) == [
            "One application window (Notes) may have been invisible. MSG: 1105", "One application window (Notes) may be invisible. MSG: 1105",
            "Some windows could not be checked. Run the command again. ERR: 1015",
        ], "\(report.text)")
    }

    @Test func theDefaultsLeaveTimeToMove() {
        let limits = Limits(Settings())
        #expect(limits.secondLook == .milliseconds(500))
        #expect(limits.reading + limits.request + limits.secondLook + limits.settle < limits.moving)
    }

    /// Neither the program nor its log has a field for a title. So this compares every line of such a run: a title that
    /// somebody adds later would be one text more.
    @Test func theLogHasTheApplicationAndNothingElseAboutTheWindow() throws {
        let log = MemoryLog()
        let start = Date()
        let runLog = RunLog("gather-windows", pid: 1, to: log, start: start)
        let logged = LoggedMac(mac(), log: runLog, start: .now)
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook) = (.zero, .zero)
        let report = Gather(GatherOptions(), limits: limits, start: .now).run(on: logged)
        _ = runLog.finish(report.logText, status: report.status)
        let result = ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104", "One application window (Notes) may have been invisible. MSG: 1105"]
        #expect(report.lines == result)
        #expect(log.lines.first == RunLog.marker + "gather-windows, process 1, started " + start.formatted(date: .long, time: .standard))
        // Without the times.
        #expect(log.lines.dropFirst().map { $0.replacing(#/^[0-9:.]+ +/#, with: "").replacing(/[0-9.]+ seconds/, with: "N seconds") } == [
            "Notes, window 1000: asked to move to (0, 30). It was last seen at (500, 300), 900 x 700 points",
            "Notes, window 1000: the request took N seconds", "Notes, window 1000: it is at (0, 30), 900 x 700 points",
            "Result, with exit status 0:",
        ] + result + ["End of the log"])
    }
}

/// Above the main display.
private let above = Display(vendor: 3, product: 3, isMain: false, frame: rect(0, -1890, 3360, 1890), usable: rect(0, -1860, 3360, 1860))
