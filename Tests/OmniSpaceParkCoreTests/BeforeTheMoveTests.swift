import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// What happens between the first look at a window and the request to move it.
@Suite struct BeforeTheMoveTests {
    private let nothingLost = "No windows out of reach on the visible Spaces. MSG: 1101"
    private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
    private let displaysChanged = "The displays may have changed. Run the command again. ERR: 1005"
    private let stillInvisible = "One application window (Notes) may still be invisible. "
        + "Click Notes in the Dock, then choose Window > Center in the menu bar. ERR: 1021"
    private let movedOne = ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]

    /// Runs with a change at each step, and gives the steps after which the first window was asked to move.
    private func stepsWithAMoveAfter(
        _ arguments: [String], _ make: () -> FakeMac, change: @escaping @Sendable (FakeMac, Int, Int) -> Void,
        check: (Report, FakeMac, Int) -> Void = { _, _, _ in }
    ) throws -> [Int] {
        var steps: [Int] = []
        for step in 1...80 {
            let mac = make()
            // Those that came before it do not count.
            let earlier = Shared(Int.max)
            mac.atEachStep { mac, now in
                change(mac, step, now)
                if now == step { earlier.value.withLock { $0 = mac.requests.count } }
            }
            let report = try gather(arguments, on: mac)
            if mac.steps < step { return steps }
            if mac.requests.count > earlier.value.withLock({ $0 }) { steps.append(step) }
            check(report, mac, step)
        }
        Issue.record("The run has more steps than were tried")
        return steps
    }

    /// Only the time of the request itself is left, between the last answer and the move.
    @Test(arguments: [[], ["--all"]], [false, true]) func aWindowThatSomebodyBroughtBackStaysThere(arguments: [String], isApart: Bool) throws {
        let steps = try stepsWithAMoveAfter(arguments) {
            let mac = FakeMac(applications: [notes])
            mac.change(mac.add(notes, isApart ? inView : lost)) { if isApart { $0.listedAside = CGVector(dx: -900, dy: 0) } }
            return mac
        } change: { mac, step, now in
            if now == step { mac.change(0) { ($0.frame, $0.listedAside) = (elsewhere, .zero) } }
        }
        #expect(steps.count == 1, "\(steps)")
    }

    /// It is out of reach only while a display is away. Nobody announces that, and it can be over before anyone looks. Only the last
    /// answer before the move can still be from that time.
    @Test(arguments: [[], ["--all"]], [1, 2, 3, 5, 8]) func aWindowThatOnlyLooksLostDuringAChangeIsNotMoved(arguments: [String], length: Int) throws {
        let steps = try stepsWithAMoveAfter(arguments) {
            let mac = FakeMac(applications: [notes])
            mac.add(notes, elsewhere)
            return mac
        } change: { mac, first, now in
            if now == first {
                mac.changeDisplays()
                mac.change(0) { $0.frame = lost }
            } else if now == first + length {
                mac.restoreDisplays()
                mac.change(0) { $0.frame = elsewhere }
            }
        } check: { report, mac, first in
            #expect(mac.requests.isEmpty || report.status == 0 && report.lines == movedOne || report.lines.first == displaysChanged, "\(first): \(report.text)")
        }
        #expect(steps.count <= 1, "\(steps)")
    }

    /// Its application still reports the old place.
    @Test func aWindowThatMacOSAlreadyListsInReachIsNotMoved() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.afterSecondLook { $0.change(0) { $0.listedAside = CGVector(dx: -2000, dy: 0) } }
        let report = try gather(on: mac)
        #expect(report.lines == [notChecked] && report.status == 1 && mac.requests.isEmpty, "\(report.text)")
    }

    /// Both places were out of reach. Its application does not know yet that it is back.
    @Test func aWindowThatMacOSShowsAgainIsNotMoved() throws {
        let mac = FakeMac()
        mac.change(mac.add(notes, lost)) { $0.listedAside = CGVector(dx: 500, dy: 0) }
        mac.afterSecondLook { $0.change(0) { $0.listedAside = CGVector(dx: elsewhere.minX - lost.minX, dy: 0) } }
        let report = try gather(on: mac)
        #expect(mac.requests.isEmpty && report.status == 1, "\(report.text)")
    }

    /// It is as wrong as before, so macOS does not show that somebody brought it back.
    @Test func aMisplacedWindowThatMovedIsStillMoved() throws {
        let mac = FakeMac()
        mac.change(mac.add(notes, lost)) { $0.listedAside = CGVector(dx: -900, dy: 0) }
        mac.afterSecondLook { $0.change(0) { $0.frame = lost.offsetBy(dx: 0, dy: 50) } }
        let report = try gather(on: mac)
        #expect(mac.requests.count == 1 && report.lines.starts(with: movedOne), "\(report.text)")
    }

    /// Nothing changed since the first look, so nobody brought them back.
    @Test func windowsThatAreAsWrongAsBeforeAreMoved() throws {
        let many = FakeMac()
        for index in 0..<4 {
            many.change(many.add(index < 2 ? notes : safari, lost.offsetBy(dx: 0, dy: CGFloat(index * 10)))) { $0.listedAside = CGVector(dx: -900, dy: 0) }
        }
        let report = try gather(on: many)
        #expect(many.requests.count == 4 && many.lostOnes.isEmpty && report.text.contains("MSG: 1104"), "\(report.text)")
        // Its application misses only the second look.
        let busy = FakeMac()
        busy.change(busy.add(notes, lost)) { ($0.listedAside, $0.missesLook) = (CGVector(dx: -900, dy: 0), 1) }
        let other = try gather(on: busy)
        #expect(busy.requests.count == 1 && busy.lostOnes.isEmpty && other.lines.starts(with: movedOne), "\(other.text)")
    }

    /// macOS shows it in reach again only in the answer about Mission Control, and its application does not know that yet.
    @Test(arguments: [0.0, -900]) func aWindowWithTwoPlacesThatComesBackDuringASlowAnswerStays(aside: Double) throws {
        let mac = FakeMac(applications: [notes], lookTakes: 0.1)
        mac.change(mac.add(notes, lost)) { $0.listedAside = CGVector(dx: aside == 0 ? 500 : aside, dy: 0) }
        // After the list for the move, and before the answer that replaces it.
        mac.atEachStep { mac, _ in
            mac.change(0) { if $0.looksAgain == 3 { $0.listedAside = CGVector(dx: elsewhere.minX - lost.minX, dy: elsewhere.minY - lost.minY) } }
        }
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook, limits.missionControl) = (.zero, .zero, .milliseconds(20))
        let report = try gather(on: mac, limits: limits)
        #expect(mac.requests.isEmpty && mac.missionControlReads == 2 && report.status == 1, "\(report.text)")
    }

    /// Its two places agree again, and 100 points of it are in reach for one of them. Both decide that together.
    @Test func aWindowThatIsBackAtTheLimitOfReachStays() throws {
        for isApart in [true, false] {
            let mac = FakeMac()
            mac.change(mac.add(notes, lost)) { if isApart { $0.listedAside = CGVector(dx: 500, dy: 0) } }
            mac.afterSecondLook { $0.change(0) { ($0.frame.origin.x, $0.listedAside) = (4953, CGVector(dx: -1, dy: 0)) } }
            let report = try gather(on: mac)
            #expect(mac.requests.isEmpty && report.status == 0, "\(report.text)")
        }
    }

    /// It is looked at again after the answer about Mission Control.
    @Test func theSecondAnswerDecides() throws {
        let cases: [(change: @Sendable (inout FakeMac.Window) -> Void, lines: [String], requests: Int)] = [
            ({ $0.isClosed = true }, [nothingLost], 0),
            ({ $0.kind = .minimized }, ["No windows out of reach on the visible Spaces. [Skipped: 1 minimized, 0 fullscreen, 0 hidden] MSG: 1101"], 0),
            ({ $0.frame.origin.y += 100 }, movedOne, 1),
            ({ $0.frame.size.width += 1200 }, [nothingLost], 0),
            // No answer.
            ({ $0.answersOnlyLooks = 0 }, movedOne, 1),
        ]
        for (index, (change, lines, requests)) in cases.enumerated() {
            let mac = FakeMac()
            // So far to the left that a wider one comes into reach.
            mac.add(notes, index == 3 ? rect(-1000, 200, 800, 600) : lost)
            mac.afterMissionControlRead { mac, read in if read == 2 { mac.change(0, change) } }
            let report = try gather(on: mac)
            #expect(report.lines == lines && mac.requests.count == requests, "\(index): \(report.text)")
        }
    }

    @Test func onlyALostWindowIsMovedWithoutASecondAnswer() throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.afterMissionControlRead { mac, read in if read == 2 { mac.change(0) { $0.answersOnlyLooks = 0 } } }
        #expect(try gather(["--all"], on: mac).status == 1 && mac.requests.isEmpty)
        // The permission was taken back.
        let forbidden = FakeMac()
        forbidden.add(notes, lost)
        forbidden.afterMissionControlRead { mac, read in if read == 2 { mac.forbid(notes) } }
        let report = try gather(on: forbidden)
        #expect(report.text.contains("ERR: 1001") && report.status == 1 && forbidden.requests.isEmpty, "\(report.text)")
    }

    /// It is opened while a slow application answers for the last time before the move.
    @Test(arguments: [false, true], [0.05, 0.3]) func nothingIsMovedIfMissionControlOpensDuringASlowAnswer(isApart: Bool, pause: Double) throws {
        let mac = FakeMac(applications: [notes], lookTakes: 0.6)
        mac.change(mac.add(notes, isApart ? inView : lost)) { if isApart { $0.listedAside = CGVector(dx: -900, dy: 0) } }
        let open = { @Sendable (mac: FakeMac) in
            Thread.detachNewThread {
                Thread.sleep(forTimeInterval: pause)
                mac.set(.open)
            }
        }
        // The two places of the other one are asked for with a list.
        if isApart {
            mac.beforeLastList { if $0.listReads == 2 { open($0) } }
        } else {
            mac.afterMissionControlRead { mac, read in if read == 2 { open(mac) } }
        }
        let report = try gather(on: mac)
        #expect(mac.requests.isEmpty && report.lines.contains(notChecked) && report.status == 1, "\(report.text)")
    }

    /// Somebody drags it after macOS was asked for its place. So nobody knows that it was ever invisible.
    @Test func aWindowWithTwoPlacesThatIsDraggedJustBeforeItsMoveIsNotNamed() throws {
        let mac = FakeMac(applications: [notes])
        mac.change(mac.add(notes, inView)) { $0.listedAside = CGVector(dx: -900, dy: 0) }
        mac.atEachStep { mac, _ in
            if mac.hiddenReads == 1, mac.listReads == 3 { mac.change(0) { ($0.frame, $0.listedAside) = (elsewhere, .zero) } }
        }
        #expect(try gather(on: mac).lines == [nothingLost] && mac.requests.isEmpty)
    }

    /// macOS agrees with its slow application again when it is asked for the last time before the move, or lists the window somewhere else.
    @Test func aWindowWhoseTwoPlacesAgreeJustBeforeItsMoveStays() throws {
        for aside in [CGVector.zero, CGVector(dx: -600, dy: 0)] {
            let mac = FakeMac(applications: [notes], lookTakes: 0.1)
            mac.change(mac.add(notes, inView)) { $0.listedAside = CGVector(dx: -900, dy: 0) }
            mac.atEachStep { mac, _ in mac.change(0) { if $0.looksAgain == 3 { $0.listedAside = aside } } }
            var limits = Limits(Settings())
            (limits.settle, limits.secondLook, limits.missionControl) = (.zero, .zero, .milliseconds(20))
            let report = try gather(on: mac, limits: limits)
            #expect(mac.requests.isEmpty && mac.frames[0] == inView && mac.missionControlReads == 2, "\(report.text)")
            #expect(report.lines == [aside == .zero ? "One application window (Notes) may have been invisible. MSG: 1105" : stillInvisible], "\(report.text)")
        }
    }

    /// The same, but both say that it is out of reach.
    @Test func aWindowWhoseTwoPlacesAgreeOutOfReachIsMoved() throws {
        let mac = FakeMac(applications: [notes], lookTakes: 0.1)
        mac.change(mac.add(notes, lost)) { $0.listedAside = CGVector(dx: -900, dy: 0) }
        mac.atEachStep { mac, _ in mac.change(0) { if $0.looksAgain == 3 { $0.listedAside = .zero } } }
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook, limits.missionControl) = (.zero, .zero, .milliseconds(20))
        let report = try gather(on: mac, limits: limits)
        #expect(mac.requests.count == 1 && mac.lostOnes.isEmpty && report.lines.starts(with: movedOne), "\(report.text)")
    }

    /// macOS cannot say whether Mission Control is open. So only a lost window is moved, and it is none any more.
    @Test func aWindowThatIsBackInReachIsNotMovedWithoutAnAnswer() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.beforeMoving { $0.set(.notKnown) }
        mac.afterMissionControlRead { mac, read in if read == 2 { mac.change(0) { $0.frame = inView } } }
        let report = try gather(["--all"], on: mac)
        #expect(mac.requests.isEmpty && report.lines.contains(notChecked) && report.status == 1, "\(report.text)")
    }

    // MARK: Late answers about Mission Control

    /// The answer is from before it opened.
    @Test func aSlowAnswerAboutMissionControlIsOld() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.afterMissionControlRead { mac, read in
            guard read == 2 else { return }
            mac.set(.open)
            Thread.sleep(forTimeInterval: 0.35)
        }
        let report = try gather(on: mac)
        #expect(mac.requests.isEmpty && report.lines == [notChecked], "\(report.text)")
    }

    /// The question is repeated once for each window at most. If that took too long, later ones would not be moved.
    @Test func slowAnswersAboutMissionControlHoldUpNoWindow() throws {
        for (count, time) in [(3, 0.35), (20, 0.15)] {
            let mac = FakeMac()
            for index in 0..<count { mac.add(notes, lost.offsetBy(dx: 0, dy: CGFloat(index * 10))) }
            mac.afterMissionControlRead { _, read in if read > 1 { Thread.sleep(forTimeInterval: time) } }
            let report = try gather(on: mac)
            #expect(report.lines == ["Moved \(count) windows to the main display:", "  Notes: \(count)", "MSG: 1104"], "\(report.text)")
            // One is at the start of the run. On a busy Mac, an answer can come too late and is asked for again.
            #expect(mac.missionControlReads <= 1 + 3 * count)
        }
    }

    private var patient: Limits {
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook, limits.request) = (.zero, .zero, .milliseconds(300))
        return limits
    }

    /// It was opened just before the move, and macOS is busy with that.
    @Test func aLateAnswerIsAskedForOnceMore() throws {
        for isOpen in [true, false] {
            let mac = FakeMac()
            mac.add(notes, lost)
            mac.afterMissionControlRead { mac, read in
                guard read == 2 else { return }
                if isOpen { mac.set(.open) }
                Thread.sleep(forTimeInterval: 0.6)
            }
            let report = try gather(on: mac, limits: patient)
            #expect(report.lines == (isOpen ? [notChecked] : movedOne) && mac.requests.count == (isOpen ? 0 : 1), "\(report.text)")
        }
    }

    /// Each window is asked for twice, and then moved if it is lost.
    @Test func withoutAnyAnswerLostWindowsAreStillMoved() throws {
        let mac = FakeMac()
        for _ in 0..<3 { mac.add(notes, lost) }
        mac.afterMissionControlRead { _, read in if read > 1 { Thread.sleep(forTimeInterval: 1) } }
        let report = try gather(on: mac, limits: patient)
        #expect(report.lines == ["Moved 3 windows to the main display:", "  Notes: 3", "MSG: 1104"], "\(report.text)")
        #expect(mac.missionControlReads == 7)
    }

    /// The lost window is asked for twice before the others, which are then not put off any more.
    @Test func aLateLostWindowStillComesBeforeThoseInView() throws {
        let mac = FakeMac()
        for _ in 0..<3 { mac.add(notes, inView) }
        mac.add(notes, lost)
        mac.afterMissionControlRead { _, read in if read > 1 { Thread.sleep(forTimeInterval: 1) } }
        let report = try gather(["--all"], on: mac, limits: patient)
        #expect(report.lines == movedOne + [notChecked] && mac.missionControlReads == 6, "\(mac.missionControlReads): \(report.text)")
    }
}
