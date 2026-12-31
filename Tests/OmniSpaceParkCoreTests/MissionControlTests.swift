import CoreGraphics
import Dispatch
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// While Mission Control is open, macOS lists every window in view smaller and at another place, and the applications still report
/// the usual one.
@Suite struct MissionControlTests {
    private let isOpen = "Mission Control is open. Close it, then run the command again. ERR: 1022"
    private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
    private static let nothingLost = "No windows out of reach on the visible Spaces. MSG: 1101"

    private static let left = Display(
        vendor: 3, product: 3, isMain: false, frame: rect(-2160, -1890, 2160, 3840), usable: rect(-2160, -1860, 2160, 3810))
    private static let above = Display(
        vendor: 4, product: 4, isMain: false, frame: rect(0, -1890, 3360, 1890), usable: rect(0, -1860, 3360, 1860))
    /// As it was when 17 good windows were named as invisible.
    private static let four = [center, left, above, right]

    /// 17 windows in reach, of ten applications. The first two have the places that were measured.
    private func crowd() -> FakeMac {
        let counts = [2, 2, 3, 1, 1, 2, 1, 2, 1, 2]
        let applications = counts.indices.map { app(Int32($0 + 1), "App \($0)") }
        let mac = FakeMac(displays: Self.four, applications: applications)
        mac.change(mac.add(applications[0], rect(-1361, -1761, 1680, 1860))) { $0.inMissionControl = rect(-1092, -854, 1074, 1189) }
        mac.change(mac.add(applications[0], rect(0, 30, 1680, 1860))) { $0.inMissionControl = rect(17, 402, 1170, 1295) }
        for (application, count) in zip(applications, counts).dropFirst() {
            for number in 0..<count { mac.add(application, rect(300 + 40 * CGFloat(number), 200, 1200, 900)) }
        }
        return mac
    }

    /// One window of Notes whose places are really apart.
    private func apart() -> FakeMac {
        let mac = FakeMac(displays: Self.four)
        mac.change(mac.add(notes, elsewhere)) { $0.listedAside = CGVector(dx: 716, dy: -1190) }
        return mac
    }

    // MARK: Whether it is open

    private func window(_ layer: Int, _ frame: CGRect) -> ListedWindow { ListedWindow(number: 1, pid: 670, layer: layer, alpha: 1, frame: frame) }

    @Test func onlyAWindowOverAWholeDisplayIsASign() {
        let frames = Self.four.map(\.frame)
        let closed = Self.four.map { window(-2_147_483_624, $0.frame) }
        #expect(!closed.showMissionControl(on: frames) && ![ListedWindow]().showMissionControl(on: frames))
        // Mission Control and App Exposé have the first layer, and Show Desktop the second one.
        for layer in [19, 18] {
            for display in Self.four { #expect((closed + [window(layer, display.frame)]).showMissionControl(on: frames)) }
        }
        // Its small windows, a window of the ordinary layer, and one beside the displays.
        for other in [window(17, rect(4117, 241, 95, 82)), window(14, rect(0, 0, 3360, 96)), window(0, center.frame), window(19, rect(9000, 0, 3360, 1890))] {
            #expect(!(closed + [other]).showMissionControl(on: frames))
        }
    }

    // MARK: At the start

    @Test(arguments: [[], ["--dry-run"], ["--all"], ["--force"], ["--dry-run", "--all"]]) func nothingRunsWhileItIsOpen(arguments: [String]) throws {
        let mac = crowd()
        mac.add(app(1, "App 0"), lost)
        mac.set(.open)
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [isOpen] && report.status == 2 && mac.requests.isEmpty, "\(report.text)")
    }

    @Test func theListOfThePermissionDoesNotOpenOverIt() throws {
        let mac = FakeMac(isTrusted: false)
        mac.set(.open)
        #expect(try gather(on: mac, isAtTerminal: true).lines == [isOpen] && mac.openings == 0)
    }

    @Test(arguments: [[], ["--dry-run"], ["--all"]]) func goodWindowsAreNoProblemWhileItIsClosed(arguments: [String]) throws {
        #expect(try gather(arguments, on: crowd()).status == 0)
    }

    /// The rescue of a lost window does not need it.
    @Test(arguments: [[], ["--dry-run"]]) func withoutAnAnswerNoPlacesAreCompared(arguments: [String]) throws {
        let mac = apart()
        mac.add(safari, lost)
        mac.set(.notKnown)
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [
            arguments.isEmpty ? "Moved one window to the main display:" : "Would move one window to the main display:", "  Safari: 1",
            arguments.isEmpty ? "MSG: 1104" : "MSG: 1103", notChecked,
        ])
        #expect(mac.frames[0] == elsewhere && report.status == 1)
    }

    // MARK: During a run

    /// At every moment when it can open, and whether or not it closes again.
    @Test(arguments: [[], ["--dry-run"]]) func goodWindowsAreNeverNamedOrMoved(arguments: [String]) throws {
        for read in 1...12 {
            for length in [1, 2, 3, 4, 100] {
                let mac = crowd()
                mac.afterMissionControlRead { mac, now in
                    if now == read { mac.set(.open) }
                    if now == read + length { mac.set(.closed) }
                }
                let report = try gather(arguments, on: mac)
                #expect([Self.nothingLost, notChecked].contains(report.text) && mac.requests.isEmpty, "\(read), \(length): \(report.text)")
            }
        }
    }

    /// The same between two questions, while macOS makes its list.
    @Test func goodWindowsAreNotNamedIfItOpensWithAList() throws {
        for (arguments, isLast) in [([], false), ([], true), (["--dry-run"], false), (["--dry-run"], true)] as [([String], Bool)] {
            let mac = crowd()
            if isLast { mac.beforeLastList { $0.set(.open) } } else { mac.beforeMoving { $0.set(.open) } }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [notChecked] && report.status == 1 && mac.requests.isEmpty, "\(report.text)")
        }
    }

    /// Or if macOS stops saying whether it is open.
    @Test func aWindowIsNotMovedBecauseOfItsPlacesIfItOpensBeforeTheMove() throws {
        for state in [FakeMac.MissionControl.open, .notKnown] {
            let mac = apart()
            mac.afterSecondLook { $0.set(state) }
            let report = try gather(on: mac)
            // Both looks were good ones.
            #expect(report.lines == ["One application window (Notes) may be invisible. MSG: 1105", notChecked], "\(report.text)")
            #expect(mac.requests.isEmpty && report.status == 1)
        }
    }

    /// Asked once at the start, twice around each of the three lists, and once more. Only that last time is without an answer.
    @Test func aWindowIsNotMovedBecauseOfItsPlacesWithoutTheLastAnswer() throws {
        let mac = apart()
        mac.afterMissionControlRead { mac, read in if read == 7 { mac.set(.notKnown) } }
        let report = try gather(on: mac)
        #expect(mac.frames[0] == elsewhere && report.lines.last == notChecked && report.status == 1, "\(report.text)")
    }

    @Test(arguments: [[], ["--all"]]) func nothingElseIsMovedWhileItIsOpen(arguments: [String]) throws {
        for closesAgain in [false, true] {
            let mac = FakeMac(displays: Self.four)
            mac.add(notes, lost)
            mac.afterSecondLook { $0.set(.open) }
            // Asked once at the start, twice for the first list and once before the move.
            if closesAgain { mac.afterMissionControlRead { mac, read in if read == 4 { mac.set(.closed) } } }
            let report = try gather(arguments, on: mac)
            // It was out of reach from the start, so nobody says that it is now.
            #expect(report.lines == [notChecked] && report.status == 1 && mac.requests.isEmpty, "\(report.text)")
        }
    }

    /// The end is not compared, so nobody says that a moved window is still wrong.
    @Test func aMovedWindowIsNotCalledWrongIfItOpensAfterTheMove() throws {
        let one = apart()
        one.afterFirstMove { $0.set(.open) }
        let first = try gather(on: one)
        #expect(first.lines == [
            "Moved one window to the main display:", "  Notes: 1", "MSG: 1104", "One application window (Notes) may be invisible. MSG: 1105", notChecked,
        ])
        let rescued = FakeMac(displays: Self.four)
        rescued.add(notes, lost)
        rescued.afterFirstMove { $0.set(.open) }
        let second = try gather(on: rescued)
        #expect(second.lines == ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104", notChecked], "\(second.text)")
    }

    /// Asked once at the start, twice for the first list, and then before each move.
    @Test(arguments: [[], ["--all"]]) func itIsAskedAgainAfterOneMissingAnswer(arguments: [String]) throws {
        let mac = FakeMac(displays: Self.four)
        for _ in 0..<3 { mac.add(notes, arguments.isEmpty ? lost : inView) }
        mac.afterMissionControlRead { mac, read in
            if read == 3 { mac.set(.notKnown) }
            if read == 4 { mac.set(.open) }
        }
        let report = try gather(arguments, on: mac)
        #expect(mac.requests.count == 1 && report.lines.first == "Moved one window to the main display:", "\(report.text)")
        #expect(report.lines.last == notChecked && report.status == 1)
    }

    /// The other windows do not wait for a late answer. But once it is there, the next one is asked for.
    @Test(arguments: [false, true]) func aLateAnswerHoldsUpOnlyOneWindow(comesDuringTheRun: Bool) throws {
        var limits = Limits(Settings())
        (limits.settle, limits.request) = (.zero, .milliseconds(100))
        let mac = FakeMac(displays: Self.four, lookTakes: 0.05)
        for _ in 0..<3 { mac.add(notes, lost) }
        let isThere = DispatchSemaphore(value: 0)
        mac.afterMissionControlRead { mac, read in
            guard read == 4 else { return }
            _ = isThere.wait(timeout: .now() + 5)
            if comesDuringTheRun { mac.set(.open) }
        }
        if comesDuringTheRun { mac.afterFirstMove { _ in isThere.signal() } }
        let report = try gather(on: mac, limits: limits)
        isThere.signal()
        #expect(mac.requests.count == (comesDuringTheRun ? 1 : 3), "\(report.text)")
        // Twice more for the last list.
        if !comesDuringTheRun { #expect(mac.missionControlReads == 6 && report.status == 0) }
    }

    /// No old display lies inside the new one.
    @Test func itIsAlsoSeenAfterADisplayGotSmaller() throws {
        let laptop = Display(vendor: 5, product: 5, isMain: true, frame: rect(0, 0, 2056, 1329), usable: rect(0, 38, 2056, 1291))
        let smaller = rect(0, 0, 1728, 1117)
        func laptopMac() -> FakeMac {
            let mac = FakeMac(displays: [laptop])
            mac.add(safari, rect(100, 100, 900, 700))
            return mac
        }
        let atStart = laptopMac()
        atStart.changeDisplays(to: [smaller])
        atStart.set(.open)
        #expect(try gather(["--dry-run"], on: atStart).lines == [isOpen])
        let later = laptopMac()
        later.add(notes, rect(2055, 200, 800, 600))
        later.afterFirstMove {
            $0.changeDisplays(to: [smaller])
            $0.set(.open)
        }
        let report = try gather(on: later)
        #expect(!report.text.contains("invisible") && report.lines.last == notChecked && report.status == 1, "\(report.text)")
    }

    /// Many never answer. Only one that has a window can have lost it.
    @Test(arguments: [FakeMac.MissionControl.open, .notKnown]) func silentHelpersWithoutAWindowAreNotNamed(state: FakeMac.MissionControl) throws {
        let (helper, menu) = (app(3, "Helper", background: true), app(4, "Menu", background: true))
        for hasWindow in [false, true] {
            let mac = FakeMac(displays: Self.four, applications: [notes, helper, menu], behaviors: [3: .frozen, 4: .frozen])
            mac.add(notes, inView)
            if hasWindow { mac.add(menu, inView) }
            mac.afterMissionControlRead { mac, read in
                if read == 1 { mac.set(state) }
                if read == 2 { mac.set(.closed) }
            }
            let report = try gather(["--dry-run"], on: mac)
            #expect(report.lines == (hasWindow ? ["One application did not answer (Menu). ERR: 1009"] : []) + [notChecked], "\(report.text)")
        }
    }

    // MARK: Another view of macOS

    /// Nothing shows that it is open, but nearly every window is apart at once.
    @Test(arguments: [[], ["--dry-run"], ["--all", "--dry-run"]]) func mostWindowsOfSeveralApplicationsAreNotMoved(arguments: [String]) throws {
        let mac = crowd()
        mac.set(.anotherView)
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1 && report.lines.last == notChecked, "\(report.text)")
        #expect(mac.requests.isEmpty)
    }

    /// They can really be invisible too. So they are named, and `--all` moves those on other displays as always.
    @Test func manyWindowsThatAreApartAreNamed() throws {
        func broken(_ place: CGRect) -> FakeMac {
            let mac = FakeMac(displays: Self.four)
            for application in [notes, notes, safari] { mac.change(mac.add(application, place)) { $0.listedAside = CGVector(dx: -900, dy: 0) } }
            return mac
        }
        let real = broken(inView)
        #expect(try gather(on: real).lines == [
            "3 application windows (Notes, Safari) may still be invisible. "
                + "Click each application in the Dock, then choose Window > Center in the menu bar. ERR: 1021", notChecked,
        ])
        #expect(real.requests.isEmpty)
        let names = ["2 application windows (Notes) may be invisible. MSG: 1105", "One application window (Safari) may be invisible. MSG: 1105"]
        #expect(try gather(["--dry-run"], on: broken(inView)).lines == names + [notChecked])
        #expect(try gather(["--dry-run", "--all"], on: broken(inView)).lines == [
            "Would move 3 windows to the main display:", "  Notes: 2", "  Safari: 1", "MSG: 1103",
        ] + names + [notChecked])
        let all = broken(inView)
        #expect(try gather(["--all"], on: all).lines == [
            "Moved 3 windows to the main display:", "  Notes: 2", "  Safari: 1", "MSG: 1104", notChecked,
        ])
        // One that macOS lists out of reach has no second message.
        let outside = FakeMac(displays: Self.four)
        for application in [notes, notes, safari] { outside.change(outside.add(application, inView)) { $0.listedAside = CGVector(dx: 3000, dy: 0) } }
        #expect(try gather(["--dry-run"], on: outside).lines == names + [notChecked])
    }

    @Test func aLostWindowIsStillRescuedInAnotherView() throws {
        let mac = crowd()
        let window = mac.add(app(4, "App 3"), lost)
        mac.set(.anotherView)
        mac.afterFirstMove { $0.set(.closed) }
        let report = try gather(on: mac)
        #expect(report.lines == ["Moved one window to the main display:", "  App 3: 1", "MSG: 1104", notChecked], "\(report.text)")
        #expect(mac.frames[window].origin == CGPoint(x: 0, y: 30))
    }

    /// These can really be broken: one application, two windows, or not most of them.
    @Test func aFewWindowsAreStillMoved() throws {
        for (applications, good) in [([1, 1, 1], 0), ([1, 2], 0), ([1, 1, 2], 3)] as [([Int32], Int)] {
            let mac = FakeMac(displays: Self.four)
            for pid in applications { mac.change(mac.add(app(pid, "App"), elsewhere)) { $0.listedAside = CGVector(dx: 700, dy: 0) } }
            for _ in 0..<good { mac.add(notes, inView) }
            let report = try gather(on: mac)
            #expect(report.lines.first == "Moved \(applications.count) windows to the main display:" && report.status == 0, "\(report.text)")
        }
    }
}
