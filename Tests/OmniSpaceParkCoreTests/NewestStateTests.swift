import CoreGraphics
import Testing

@testable import OmniSpaceParkCore

private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
private let movedOne = ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]
private let wasInvisible = "One application window (Notes) may have been invisible. MSG: 1105"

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

    // MARK: Another move

    /// Only its two places were the reason. Its application puts it back at once, and then they agree.
    @Test func aWindowThatIsRightAgainIsNotMovedOnceMore() throws {
        let mac = FakeMac(behaviors: [1: .movesBackAtOnce])
        mac.change(mac.add(notes, inView)) { $0.listedAside = CGVector(dx: -900, dy: 0) }
        let report = try gather(on: mac)
        #expect(mac.requests.count == 1 && mac.frames == [inView], "\(report.text)")
        #expect(report.lines == ["Could not move one window:", "  Notes: 1", "ERR: 1007", wasInvisible], "\(report.text)")
    }

    /// Somebody minimizes it just after that. It keeps its place, as its application says.
    @Test func aWindowThatLeavesTheScreenAfterItsMoveIsNotMovedOnceMore() throws {
        let mac = FakeMac(behaviors: [1: .movesBackAtOnce])
        mac.change(mac.add(notes, inView)) { $0.listedAside = CGVector(dx: 40, dy: 0) }
        mac.afterFirstMove { $0.change(0) { $0.kind = .minimized } }
        let report = try gather(on: mac)
        #expect(mac.requests.count == 1, "\(report.text)")
    }

    /// The first request does nothing, or is undone, and its two places are still apart. macOS does not list one beyond every display.
    @Test(arguments: [-900, 300, 9000]) func aWindowThatIsStillWrongIsMovedOnceMore(offset: Double) throws {
        for isTooHigh in [true, false] {
            let mac = FakeMac(behaviors: isTooHigh ? [1: .refusesUntilItFits] : [:])
            let place = isTooHigh ? rect(3400, 0, 1600, 2400) : inView
            mac.change(mac.add(notes, place, offScreen: offset == 9000 ? .outsideEveryDisplay : nil)) { $0.listedAside = CGVector(dx: offset, dy: 0) }
            if !isTooHigh { mac.afterFirstMove { $0.change(0) { ($0.frame, $0.listedAside) = (place, CGVector(dx: offset, dy: 0)) } } }
            let report = try gather(on: mac)
            #expect(report.lines == movedOne + [wasInvisible] && mac.requests.count == (isTooHigh ? 3 : 2), "\(isTooHigh): \(report.text)")
            #expect(mac.frames == [isTooHigh ? rect(0, 30, 1600, 1860) : rect(0, 30, 900, 700)])
        }
    }

    /// It is where it was sent, and its two places agree, but it became smaller on the way.
    @Test func aWindowThatShrinksOnItsMoveGetsItsSizeBack() throws {
        let mac = FakeMac(behaviors: [1: .shrinksWhenMoved])
        mac.change(mac.add(notes, inView)) { $0.listedAside = CGVector(dx: -900, dy: 0) }
        let report = try gather(on: mac)
        #expect(report.lines == movedOne + [wasInvisible] && mac.frames == [rect(0, 30, 900, 700)], "\(report.text) \(mac.frames)")
    }

    /// With `--all`, it belongs on the main display.
    @Test func withAllAWindowThatIsPutBackIsMovedOnceMore() throws {
        let mac = FakeMac(behaviors: [1: .movesBackAtOnce])
        mac.change(mac.add(notes, inView)) { $0.listedAside = CGVector(dx: -900, dy: 0) }
        let report = try gather(["--all"], on: mac)
        #expect(mac.requests.count == 2 && report.text.contains("ERR: 1007"), "\(report.text)")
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

    // MARK: The permission

    /// The terminal may not control it, and somebody shows it before the last list.
    @Test func anApplicationThatIsShownIsNamedForThePermission() throws {
        let hidden = app(1, "Notes", hidden: true)
        let mac = FakeMac(applications: [hidden], behaviors: [1: .forbidden])
        mac.add(hidden, lost)
        mac.beforeLastList { $0.show(hidden) }
        let report = try gather(on: mac, isAtTerminal: true)
        #expect(report.text.contains("ERR: 1001") && report.text.contains("  Notes") && !report.text.contains("ERR: 1010") && mac.openings == 1, "\(report.text)")
    }

    /// It is a background program that does not answer, so nobody would miss it while it is hidden.
    @Test(arguments: [0, 3]) func aSilentHelperThatIsShownIsNamed(layer: Int) throws {
        // Behind the Dock, only an ordinary window is lost.
        let hidden = app(1, "Notes", hidden: true, background: true)
        let mac = FakeMac(displays: [centerWithDock, right], applications: [hidden], behaviors: [1: .frozen])
        mac.add(hidden, layer == 0 ? behindTheDock : lost, layer: layer)
        mac.beforeLastList { $0.show(hidden) }
        let report = try gather(on: mac)
        #expect(report.text.contains("ERR: 1009"), "\(report.text)")
    }

    /// It has a sheet, which follows its window.
    @Test func aSheetOfAnApplicationThatIsShownIsNamed() throws {
        let hidden = app(1, "Notes", hidden: true)
        let mac = FakeMac(applications: [hidden])
        mac.add(hidden, lost)
        mac.add(hidden, lost.insetBy(dx: 50, dy: 50), reported: false)
        mac.beforeLastList { $0.show(hidden) }
        let report = try gather(on: mac)
        #expect(report.text.contains("ERR: 1014") && report.text.contains("ERR: 1012"), "\(report.text)")
    }

    /// Nobody can add it to the list of the permission.
    @Test(arguments: [[], ["--dry-run"]]) func anApplicationWithoutAnIdentifierThatIsShownIsNamed(arguments: [String]) throws {
        let hidden = Application(pid: 1, name: "Notes", bundleID: nil, isHidden: true, isBackground: false)
        let mac = FakeMac(applications: [hidden], behaviors: [1: .forbidden])
        mac.add(hidden, lost)
        mac.beforeLastList { $0.show(hidden) }
        let report = try gather(arguments, on: mac)
        #expect(report.text.contains("ERR: 1011") && report.status == 1, "\(report.text)")
    }

    // MARK: The size

    /// It gets its size only after the run has read it, or loses it then.
    @Test(arguments: [true, false]) func theSizeAtTheEndCounts(isRightAtTheEnd: Bool) throws {
        let mac = FakeMac(behaviors: [1: isRightAtTheEnd ? .refusesToShrink : .normal])
        mac.add(notes, rect(5051, 200, 4000, 600))
        mac.beforeLastList { $0.change(0) { $0.frame.size.width = isRightAtTheEnd ? 3360 : 4000 } }
        let report = try gather(on: mac)
        let isMoved = report.lines == movedOne && report.status == 0
        #expect(isRightAtTheEnd ? isMoved : report.text.contains("ERR: 1006") && !report.text.contains("MSG: 1104"), "\(report.text)")
    }

    /// Somebody changes its size after its move. It is still wholly in view.
    @Test(arguments: [CGSize(width: 700, height: 500), CGSize(width: 1000, height: 700)]) func aMovedWindowThatIsResizedInViewKeepsItsMessage(size: CGSize) throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.beforeLastList { $0.change(0) { $0.frame.size = size } }
        let report = try gather(on: mac)
        #expect(report.lines == movedOne, "\(report.text)")
    }

    /// Somebody drags it, partly past the edge.
    @Test func aMovedWindowThatIsDraggedKeepsItsMessage() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.beforeLastList { $0.change(0) { $0.frame.origin = CGPoint(x: 4500, y: 400) } }
        let report = try gather(on: mac)
        #expect(report.lines == movedOne, "\(report.text)")
    }
}
