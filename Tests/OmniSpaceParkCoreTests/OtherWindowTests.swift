import CoreGraphics
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// macOS moves windows that `parktest` did not choose. Window 11 is on the right display, and window 12 on another Space.
@MainActor
@Suite struct OtherWindowTests {
    private let mac = FakeParkingMac()
    private let place = rect(3500, 200, 900, 700)
    private let onParking = rect(5100, 2000, 900, 700)

    init() {
        mac.add(11, safari, place)
        mac.add(12, notes, rect(100, 100, 600, 400), listed: false)
    }

    private func run(_ command: ParkingCommand = .testWindows(putBack: true)) throws -> ParkingReport {
        let report = try #require(ParkingTest(command, on: mac, settings: Settings())).run()
        // They are only reported.
        #expect(mac.movedWindows.isDisjoint(with: [11, 12]) || command != .testWindows(putBack: true))
        return report
    }

    private func move(_ number: Int, to frame: CGRect) {
        mac.windowsByNumber[number]?.frame = frame
        mac.windowsByNumber[number]?.isListed = true
    }

    private func isReported(_ report: ParkingReport) -> Bool { report.logText.contains("ERR: 2076") }

    /// As seen on a real desk.
    @Test func reportsWindowsThatWentToTheParkingDisplay() throws {
        mac.onCreate = { [self] in
            move(11, to: onParking)
            move(12, to: onParking.offsetBy(dx: 30, dy: 30))
        }
        mac.onRemove = { [self] in
            move(11, to: rect(50, 50, 900, 700))
            mac.windowsByNumber[12]?.isListed = false
        }
        let report = try run()
        #expect(report.status == 1)
        #expect(report.lines == [
            "Windows of 2 other applications moved during the test (Notes, Safari). Check where they are now. ERR: 2076"
        ])
        #expect(report.details.contains("These windows moved, and parktest did not choose them:"))
        #expect(report.details.contains("  Safari, window 11: at the start at (3500, 200), 900 x 700 points, then on the parking display "
            + "at (5100, 2000), 900 x 700 points, at the end at (50, 50), 900 x 700 points"), "\(report.logText)")
        #expect(report.details.contains { $0.hasPrefix("  Notes, window 12: at the start at (100, 100)") })
    }

    /// It was hidden from the owner meanwhile, so they should know.
    @Test func reportsOneThatWentBackFromTheParkingDisplay() throws {
        mac.onCreate = { [self] in move(11, to: onParking) }
        mac.onRemove = { [self] in move(11, to: place) }
        #expect(try run().lines == [
            "A window of another application moved during the test (Safari). Check where it is now. ERR: 2076"
        ])
    }

    enum Time: CaseIterable { case adding, hidden, removing }
    private func at(_ time: Time, _ change: @escaping () -> Void) {
        switch time {
        case .adding: mac.onCreate = change
        case .hidden: mac.at(.seconds(10), change)
        case .removing: mac.onRemove = change
        }
    }

    /// With a click or a key press at that time, the owner may have done it.
    @Test(arguments: Time.allCases, [false, true])
    func reportsAnotherPlaceAtTheEnd(_ time: Time, isUsed: Bool) throws {
        at(time) { [self] in
            if isUsed { mac.lastInput = mac.awake }
            move(11, to: place.offsetBy(dx: 0, dy: 90))
        }
        let report = try run()
        #expect(isReported(report) != isUsed, "\(report.logText)")
        #expect(report.status == (isUsed ? 0 : 1))
    }

    @Test func reportsAnotherSizeAtTheEnd() throws {
        mac.onRemove = { [self] in move(11, to: rect(3500, 200, 900, 500)) }
        #expect(try isReported(run()))
    }

    /// A click at another time does not excuse macOS.
    @Test func aClickWhileTheWindowsAreHiddenChangesNothing() throws {
        mac.onCreate = { [self] in move(11, to: place.offsetBy(dx: 0, dy: 90)) }
        mac.at(.seconds(10)) { [mac] in mac.lastInput = mac.awake }
        #expect(try isReported(run()))
    }

    /// A display that is put back takes its windows with it, and one can arrive a moment later.
    @Test func doesNotReportAWindowThatMovedWithItsDisplay() throws {
        move(11, to: rect(-2000, 0, 800, 600))
        func shift(_ x: CGFloat) {
            mac.move(3, to: CGPoint(x: x, y: -1890))
            move(11, to: rect(x + 160, 0, 800, 600))
        }
        mac.onCreate = { shift(-4080) }
        mac.placing = { [self] _, origins in
            if origins[3] != nil { move(11, to: rect(-2000, 0, 800, 600)) }
            return origins
        }
        mac.onRemove = { shift(-4080) }
        let report = try run()
        #expect(report.lines.last?.contains("U32J59x moved and was put back") == true && !isReported(report), "\(report.logText)")
    }

    /// The output names the display, and its windows are where they were on it.
    @Test func doesNotReportAWindowOfADisplayThatIsNotBack() throws {
        move(11, to: rect(-2000, 0, 800, 600))
        mac.onCreate = { [self] in
            mac.move(3, to: CGPoint(x: -4080, y: -1890))
            move(11, to: rect(-3920, 0, 800, 600))
        }
        let report = try run(.testWindows(putBack: false))
        #expect(report.logText.contains("ERR: 2043") && !isReported(report), "\(report.logText)")
    }

    /// While the displays change, a window can be on the parking display for a moment.
    @Test func doesNotReportOneThatWasOnlyPassing() throws {
        mac.onCreate = { [self] in
            move(11, to: onParking)
            mac.stopWasRequested = true
        }
        mac.onRemove = { [self] in move(11, to: place) }
        let report = try run()
        #expect(report.lines == ["The test was stopped early. MSG: 2104"], "\(report.logText)")
    }

    @Test func doesNotGuessIfMacOSListsNoDisplaysAtTheEnd() throws {
        mac.onRemove = { [self] in
            move(11, to: place.offsetBy(dx: 0, dy: 90))
            mac.cannotListDisplays = true
        }
        let report = try run()
        #expect(report.logText.contains("ERR: 2046") && !isReported(report), "\(report.logText)")
    }

    /// The first look at the end can come too early for one that is on its way back.
    @Test func waitsForAWindowOnItsWayBack() throws {
        mac.onRemove = { [self] in
            move(11, to: place.offsetBy(dx: 0, dy: 90))
            mac.after(limit(.parkingDisplaysSettle) + .milliseconds(200)) { move(11, to: place) }
        }
        let report = try run()
        #expect(report.status == 0 && !isReported(report), "\(report.logText)")
    }

    enum Late: CaseIterable { case nothing, displayForAMoment, chosenWindow }

    /// `parktest` still waits for window 11 then, and Notes was back already.
    @Test(arguments: Late.allCases) func aLateChangeKeepsTheSavedPlace(_ late: Late) throws {
        move(12, to: rect(100, 100, 600, 400))
        mac.onRemove = { [self] in
            move(11, to: place.offsetBy(dx: 0, dy: 90))
            mac.after(limit(.parkingDisplaysSettle) + .milliseconds(500)) {
                switch late {
                case .nothing: break
                case .displayForAMoment:
                    mac.move(2, to: CGPoint(x: 100, y: -1890))
                    mac.move(2, to: CGPoint(x: 0, y: -1890))
                case .chosenWindow: move(12, to: rect(700, 700, 600, 400))
                }
            }
        }
        let report = try run(.apps(["Notes"], putBack: true))
        let left = mac.saved.flatMap(SavedWindows.init)?.windows.map(\.number)
        #expect(left == (late == .nothing ? nil : [12]), "\(report.logText)")
        #expect(report.logText.contains("ERR: 2059") == (late == .displayForAMoment))
        #expect(isReported(report) == (late != .displayForAMoment), "\(report.logText)")
    }

    /// The comparison of the other windows must be over before the last check of the chosen ones.
    @Test func aMoveDuringTheLastComparisonKeepsTheSavedPlace() throws {
        func start() -> FakeParkingMac {
            let mac = FakeParkingMac()
            mac.add(12, notes, rect(100, 100, 600, 400))
            return mac
        }
        func run(_ mac: FakeParkingMac) throws {
            _ = try #require(ParkingTest(.apps(["Notes"], putBack: true), on: mac, settings: Settings())).run()
        }
        let first = start()
        var count = 0
        first.onApplications = { count += 1 }
        try run(first)
        #expect(first.saved == nil)

        let mac = start()
        var reads = 0
        mac.onApplications = {
            reads += 1
            if reads == count { mac.windowsByNumber[12]?.frame.origin = CGPoint(x: 700, y: 700) }
        }
        try run(mac)
        #expect(reads == count && mac.saved.flatMap(SavedWindows.init)?.windows.map(\.number) == [12])
    }

    /// The report must not say that it is missing.
    @Test func seesADisplayThatIsBackDuringTheLastCheck() throws {
        move(12, to: rect(100, 100, 600, 400))
        var isUnplugged = false
        mac.onRemove = { [self] in
            move(11, to: place.offsetBy(dx: 0, dy: 90))
            mac.after(limit(.parkingDisplaysSettle) + .milliseconds(500)) { [mac] in
                mac.unplug(4)
                isUnplugged = true
            }
        }
        // The first time that Notes is asked after that is in the last check.
        mac.onAsk = { [mac] in
            if isUnplugged, !mac.displays.contains(where: { $0.id == 4 }) { mac.displays.append(deskDisplays[3]) }
        }
        let report = try run(.apps(["Notes"], putBack: true))
        #expect(isUnplugged && report.logText.contains("ERR: 2059") && !report.logText.contains("ERR: 2044"), "\(report.logText)")
    }

    @Test func seesADisplayThatIsBackWhenTheTestWindowsClose() throws {
        var isUnplugged = false
        mac.onRemove = { [self] in
            move(11, to: place.offsetBy(dx: 0, dy: 90))
            mac.after(limit(.parkingDisplaysSettle) + .milliseconds(500)) { [mac] in
                mac.unplug(4)
                isUnplugged = true
            }
        }
        mac.onClose = { [mac] in
            if isUnplugged, !mac.displays.contains(where: { $0.id == 4 }) { mac.displays.append(deskDisplays[3]) }
        }
        let report = try run()
        #expect(isUnplugged && !report.logText.contains("ERR: 2044"), "\(report.logText)")
    }

    /// Another window of the application fills the lower display. The first two are across its upper edge and wholly above it.
    @Test(arguments: [
        (rect(0, -300, 3360, 1400), rect(0, 30, 3360, 1400)), (rect(0, -1400, 3360, 1400), rect(0, 30, 3360, 1400)),
        (rect(0, -40, 3360, 400), rect(0, 30, 3360, 400)), (rect(0, -115, 3360, 115), rect(0, 700, 3360, 115)),
        (rect(0, -400, 3360, 400), rect(0, -900, 3360, 400)),
    ])
    func reportsAWideWindowThatIsNoToolbar(start: CGRect, end: CGRect) throws {
        mac.add(13, safari, rect(0, 30, 3360, 1860))
        mac.add(14, safari, start)
        mac.onRemove = { [self] in move(14, to: end) }
        let report = try run()
        #expect(isReported(report), "\(report.logText)")
    }

    private func limit(_ setting: Setting) -> Duration { Settings().time(setting) }

    /// Then it is the owner's change that moved the windows.
    @Test func doesNotReportWindowsAfterADisplayWasUnplugged() throws {
        mac.at(.seconds(10)) { [self] in
            mac.unplug(4)
            move(11, to: rect(50, 50, 900, 700))
        }
        let report = try run()
        #expect(report.logText.contains("ERR: 2044") && !isReported(report), "\(report.logText)")
    }

    /// It is seen as a part of the removal, and not as somebody's change.
    @Test(arguments: [false, true]) func aDisplayUnpluggedDuringTheRemovalExcusesOtherPlaces(wasParked: Bool) throws {
        if wasParked { mac.onCreate = { [self] in move(11, to: onParking) } }
        mac.onRemove = { [self] in
            mac.unplug(4)
            move(11, to: rect(50, 50, 900, 700))
        }
        let report = try run()
        #expect(isReported(report) == wasParked, "\(report.logText)")
    }

    /// Chrome shows the toolbar of a fullscreen window when the pointer is at the top edge.
    @Test(arguments: [true, false], [true, false]) func doesNotReportTheToolbarOfAFullscreenWindow(hides: Bool, isFullscreen: Bool) throws {
        let (shown, hidden) = (rect(0, -1890, 3360, 115), rect(0, -2005, 3360, 115))
        mac.add(13, safari, isFullscreen ? rect(0, -1890, 3360, 1890) : rect(0, -1890, 3360, 1200))
        mac.add(14, safari, hides ? shown : hidden)
        mac.onRemove = { [self] in move(14, to: hides ? hidden : shown) }
        let report = try run()
        #expect(isReported(report) != isFullscreen, "\(report.logText)")
    }

    enum Ending: CaseIterable { case closed, noList }

    @Test(arguments: Ending.allCases) func saysClosedOnlyIfTheWindowIsGone(_ ending: Ending) throws {
        mac.onCreate = { [self] in move(11, to: onParking) }
        mac.onRemove = { [mac] in
            if ending == .closed { mac.windowsByNumber[11] = nil } else { mac.givesList = false }
        }
        let report = try run()
        let text = ending == .closed ? "closed" : "not known"
        #expect(report.details.contains { $0.hasPrefix("  Safari, window 11: ") && $0.hasSuffix(", at the end \(text)") }, "\(report.logText)")
    }

    @Test func doesNotReportWhatIsNoOrdinaryWindow() throws {
        mac.applications = [notes, Application(pid: safari.pid, name: "Safari", bundleID: nil, isHidden: false, isBackground: true)]
        mac.add(13, notes, rect(300, 300, 30, 10))
        mac.add(14, app(888, "Unknown"), rect(300, 300, 600, 400))
        mac.onCreate = { [self] in
            for number in [11, 13, 14] { mac.windowsByNumber[number]?.frame.origin = onParking.origin }
            // Opened meanwhile, so macOS did not move it.
            mac.add(15, notes, onParking)
        }
        let report = try run()
        #expect(report.status == 0 && !isReported(report), "\(report.logText)")
    }

    /// Nobody sees it, and an application can keep such a window for itself.
    @Test func doesNotReportAWindowThatStaysOutOfView() throws {
        mac.onRemove = { [mac] in mac.windowsByNumber[12]?.frame.origin.x += 500 }
        #expect(try !isReported(run()))
    }

    /// A lost window can be where the parking display goes.
    @Test func doesNotReportAWindowThatWasThereBefore() throws {
        move(11, to: onParking)
        #expect(try !isReported(run()))
    }

    /// `apps` says what happens to the windows that it chose.
    @Test func reportsOnlyWindowsThatWereNotChosen() throws {
        mac.add(16, safari, rect(300, 300, 700, 500))
        mac.onCreate = { [self] in move(11, to: onParking) }
        mac.onRemove = { [self] in for number in [11, 16] { mac.windowsByNumber[number]?.frame.origin.y += 90 } }
        let report = try run(.apps(["Safari"], putBack: true))
        #expect(report.logText.contains("Safari, window 16") && !report.logText.contains("Safari, window 11: at the start"), "\(report.logText)")
        #expect(isReported(report))
    }

    @Test func saysNothingWithoutAWindowList() throws {
        mac.givesList = false
        mac.onCreate = { [self] in move(11, to: onParking) }
        #expect(try !isReported(run()))
    }
}
