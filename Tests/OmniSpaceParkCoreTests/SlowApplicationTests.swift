import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// An application that is slow with every answer gets more time as long as it answers.
@Suite struct SlowApplicationTests {
    /// Every limit is half of the usual one, and so is each answer. Not less: macOS can end each wait of the command 0.1 seconds late, and
    /// that does not get shorter with the limits.
    private static let scale = 2
    private var limits: Limits {
        var limits = Limits(Settings())
        for limit in [
            \Limits.request, \.reading, \.moving, \.whole, \.secondLook, \.settle, \.lastLook, \.missionControl, \.extraTime, \.watchdog,
        ] { limits[keyPath: limit] /= Self.scale }
        return limits
    }

    /// Enough also for a busy Mac, on which each answer takes longer.
    private var longLimits: Limits {
        var limits = limits
        limits.extraTime *= 2
        return limits
    }

    private func add(_ count: Int, to mac: FakeMac) {
        for index in 0..<count { mac.add(notes, lost.offsetBy(dx: 0, dy: CGFloat(index * 10))) }
    }

    private func slowMac(_ count: Int = 90, _ behaviors: [Int32: FakeMac.Behavior] = [:], milliseconds: Double) -> FakeMac {
        let mac = FakeMac(behaviors: behaviors)
        mac.slowDown(by: milliseconds / 1000 / Double(Self.scale)) { $0 == notes.pid }
        add(count, to: mac)
        return mac
    }

    private func movedOnes(_ mac: FakeMac) -> Int { mac.frames.count { mainArea.contains($0) } }

    /// How many windows are named as moved, and as perhaps not moved in time. Some of those have arrived too, but there was no time to look at
    /// them after that. How many depends on how busy the Mac is.
    private func counts(in report: Report) -> (moved: Int, late: Int) {
        func count(_ isTitle: (String) -> Bool) -> Int {
            report.lines.firstIndex(where: isTitle).flatMap { Int(report.lines[$0 + 1].dropFirst("  Notes: ".count)) } ?? 0
        }
        return (count { $0.hasPrefix("Moved ") }, count { $0.contains("may not have moved in time") })
    }

    /// No window may be asked to move once the result is known. Between two rounds, up to a second can pass without a request.
    private func expectNoLateRequest(_ mac: FakeMac) {
        let count = mac.requests.count
        waitExactly(3 / Double(Self.scale))
        #expect(mac.requests.count == count)
    }

    @Test(arguments: [10.0, 20, 40]) func everyWindowIsMoved(milliseconds: Double) throws {
        let mac = slowMac(milliseconds: milliseconds)
        let report = try gather(on: mac, limits: longLimits)
        #expect(report.lines == ["Moved 90 windows to the main display:", "  Notes: 90", "MSG: 1104"] && report.status == 0, "\(report.text)")
        #expect(movedOnes(mac) == 90)
        expectNoLateRequest(mac)
    }

    /// The others are named, and nothing is said about a window that is not known. How much time is left for a last round depends on how
    /// long each answer takes. With most of these, it is too little.
    @Test(arguments: [130.0, 150, 155, 160, 180]) func theExtraTimeHasAnEnd(milliseconds: Double) throws {
        let mac = slowMac(milliseconds: milliseconds)
        let (limits, start) = (limits, ContinuousClock.now)
        let report = try gather(on: mac, limits: limits)
        #expect(.now - start < limits.whole + limits.lastLook + limits.extraTime)
        let (moved, late) = counts(in: report)
        #expect(moved > 0 && moved <= movedOnes(mac) && late > 0 && moved + late == 90 && report.status == 1, "\(report.text)")
        #expect(report.lines.contains("ERR: 1008") && !report.text.contains("ERR: 1011"), "\(report.text)")
        expectNoLateRequest(mac)
    }

    @Test(arguments: [(FakeMac.Behavior.stuckWhenMoved, "ERR: 1008"), (.neverAnswers, "One application did not answer (Safari). ERR: 1009")])
    func aStuckApplicationBesideItIsNamed(behavior: FakeMac.Behavior, line: String) throws {
        let mac = slowMac(90, [2: behavior], milliseconds: 20)
        defer { mac.thaw() }
        mac.add(safari, lost)
        let report = try gather(on: mac, limits: longLimits)
        #expect(report.lines.starts(with: ["Moved 90 windows to the main display:", "  Notes: 90"]) && report.lines.contains(line), "\(report.text)")
        #expect(report.status == 1)
    }

    /// Only one that still answers gets more time.
    @Test(arguments: [FakeMac.Behavior.stuckWhenMoved, .neverAnswers]) func aStuckApplicationGetsNoExtraTime(behavior: FakeMac.Behavior) throws {
        let mac = FakeMac(behaviors: [2: behavior])
        defer { mac.thaw() }
        add(1, to: mac)
        mac.add(safari, lost)
        let run = Gather(GatherOptions(), limits: limits, start: .now)
        let report = run.run(on: mac)
        #expect(run.extra.used == .zero && report.lines.contains("  Notes: 1") && report.status == 1, "\(report.text)")
    }

    // MARK: No answer from macOS about Mission Control

    /// Each answer comes too late. The time must be enough for all windows, and a slow application needs the extra time more. On a busy
    /// Mac, each window takes longer.
    @Test(arguments: [(30, 7.5), (60, 20)]) func manyLostWindowsAreMovedWithoutAnAnswer(count: Int, extraTime: Double) throws {
        let mac = FakeMac()
        add(count, to: mac)
        mac.afterMissionControlRead { _, read in if read > 1 { waitExactly(2 / Double(Self.scale)) } }
        var limits = limits
        limits.extraTime = .seconds(extraTime) / Self.scale
        let report = try gather(on: mac, limits: limits)
        #expect(report.lines == ["Moved \(count) windows to the main display:", "  Notes: \(count)", "MSG: 1104"], "\(report.text)")
    }

    // MARK: Reading

    /// 90 windows cannot be read in the usual time.
    private func slowToRead(extraTime: Duration) -> (mac: FakeMac, limits: Limits) {
        var limits = limits
        (limits.reading, limits.extraTime) = (.milliseconds(400), extraTime)
        return (slowMac(milliseconds: 50), limits)
    }

    @Test(arguments: [[], ["--dry-run"]]) func windowsAreReadOnAsLongAsItAnswers(arguments: [String]) throws {
        let (mac, limits) = slowToRead(extraTime: .seconds(20))
        let report = try gather(arguments, on: mac, limits: limits)
        #expect(report.lines.contains("  Notes: 90") && !report.text.contains("ERR"), "\(report.text)")
    }

    /// Nothing is asked once the result is known, also if the application would still answer for many windows.
    @Test(arguments: [[], ["--dry-run"]]) func nothingIsReadAfterTheEndOfTheRun(arguments: [String]) throws {
        var limits = limits
        (limits.reading, limits.moving, limits.whole, limits.extraTime) = (.milliseconds(100), .milliseconds(200), .milliseconds(300), .milliseconds(1))
        let mac = slowMac(milliseconds: 100)
        #expect(try gather(arguments, on: mac, limits: limits).status == 1)
        // One can be on its way.
        let count = mac.windowsRead
        waitExactly(0.3)
        #expect(count < 80 && mac.windowsRead <= count + 1)
    }

    /// Those that were read are moved. The others are not called unknown to their application.
    @Test func whatWasReadInTimeIsMoved() throws {
        let (mac, limits) = slowToRead(extraTime: .milliseconds(100))
        let report = try gather(on: mac, limits: limits)
        let (moved, late) = counts(in: report)
        #expect(moved > 0 && moved <= movedOnes(mac) && moved + late < 90 && report.status == 1, "\(report.text)")
        #expect(report.lines.contains("One application did not answer (Notes). ERR: 1009") && !report.text.contains("ERR: 1011"), "\(report.text)")
        expectNoLateRequest(mac)
        #expect(mac.windowsRead < 90)
    }

    /// The list of macOS has more windows of their size than were read. The application is named for that, and nothing else is said.
    @Test(arguments: [[], ["--dry-run"]]) func windowsWithoutANumberThatWereNotReadAreNoOtherReason(arguments: [String]) throws {
        let mac = FakeMac(givesNumbers: false)
        mac.slowDown(by: 0.05)
        for index in 0..<90 { mac.add(notes, inView.offsetBy(dx: 0, dy: CGFloat(index * 15))) }
        var limits = limits
        (limits.reading, limits.extraTime) = (.milliseconds(400), .milliseconds(100))
        let report = try gather(arguments, on: mac, limits: limits)
        #expect(report.lines == ["One application did not answer (Notes). ERR: 1009"] && mac.windowsRead < 90, "\(report.text)")
    }

    /// There was no time to ask for every number. Another window is where the application reports this one, which then has the number of
    /// that one as a guess if it is not reported itself.
    @Test(arguments: [true, false], [0, 0.3]) func withoutTimeForTheNumbersAHiddenWindowIsNoSuccess(isReported: Bool, listTakes: Double) throws {
        // Without the time, its place says enough.
        for numberTakes in [0, 1.2] {
            let mac = FakeMac(applications: [notes], numberTakes: numberTakes, listTakes: listTakes)
            mac.change(mac.add(notes, CGRect(origin: inView.origin, size: CGSize(width: 901, height: 700)))) { $0.listedAside = CGVector(dx: -2000, dy: 0) }
            mac.add(notes, inView, reported: isReported)
            var limits = Limits(Settings())
            (limits.reading, limits.extraTime, limits.settle, limits.secondLook) = (.milliseconds(500), .zero, .zero, .zero)
            let report = try gather(on: mac, limits: limits)
            #expect(report.status == (numberTakes > 0 ? 1 : 0) && report.lines.contains("MSG: 1104") == (numberTakes == 0), "\(report.text)")
            if numberTakes > 0 {
                #expect(report.lines == ["Some windows could not be checked. Run the command again. ERR: 1015"], "\(report.text)")
            }
        }
    }

    // MARK: The end of a round

    /// The answer before the second move comes just after the end of the first round.
    @Test func aWindowThatWasTooLateIsMovedInTheNextRound() throws {
        let mac = FakeMac()
        add(2, to: mac)
        var limits = Limits(Settings())
        (limits.reading, limits.moving, limits.whole) = (.milliseconds(200), .seconds(2), .seconds(2.2))
        (limits.settle, limits.lastLook) = (.zero, .milliseconds(100))
        let start = ContinuousClock.now
        let steps = Shared(0)
        mac.atEachStep { mac, _ in
            // The first one still belongs to the answer about Mission Control, and the second one to that of the application.
            guard mac.missionControlReads == 3, steps.value.withLock({ $0 += 1; return $0 }) == 2 else { return }
            waitExactly(max(0, (start + .seconds(2.3) - .now).inSeconds))
        }
        let report = try gather(on: mac, limits: limits)
        #expect(mac.hiddenReads == 2)
        #expect(report.lines == ["Moved 2 windows to the main display:", "  Notes: 2", "MSG: 1104"], "\(report.text)")
    }

    /// The application answers only once the result is known. There would be time left for another round.
    @Test func noRoundStartsAfterTheEndOfTheRun() throws {
        let mac = FakeMac()
        add(5, to: mac)
        let hasAnswered = Shared(false)
        mac.afterFirstMove { _ in
            waitExactly(6)
            hasAnswered.value.withLock { $0 = true }
        }
        let report = try gather(on: mac, limits: limits)
        #expect(report.status == 1 && report.lines.contains("ERR: 1008") && !hasAnswered.value.withLock { $0 }, "\(report.text)")
        // Without a move, there is no answer either.
        let end = ContinuousClock.now + .seconds(30)
        while !hasAnswered.value.withLock({ $0 }), .now < end { waitExactly(0.1) }
        #expect(hasAnswered.value.withLock { $0 })
        waitExactly(0.3)
        #expect(mac.requests.count == 1)
    }

    @Test func usedExtraTimeIsNeverGivenBack() {
        var limits = limits
        limits.extraTime = .seconds(10)
        let (extra, usual) = (ExtraTime(limits), ContinuousClock.now)
        #expect(extra.extend(usual, to: usual + .seconds(8)) == usual + .seconds(8))
        #expect(extra.extend(usual, to: usual + .seconds(2)) == usual + .seconds(2) && extra.used == .seconds(8))
        #expect(extra.extend(usual, to: usual + .seconds(20)) == usual + .seconds(10) && extra.used == .seconds(10))
    }

    /// The time was extended only for the one that has ended since.
    @Test func nobodyWaitsLongerThanForThoseThatAreLeft() {
        let ice = DispatchSemaphore(value: 0)
        defer { ice.signal() }
        let start = ContinuousClock.now
        let results = runTogether([1, 2], until: start + .milliseconds(50), extend: { $0.contains(1) ? start + .seconds(20) : nil }) { key in
            if key == 2 { ice.wait() } else { waitExactly(0.3) }
            return key
        }
        #expect(results == [1: 1] && .now - start < .seconds(10))
    }

    // MARK: The end of a run that takes too long

    @Test func theWatchdogWaitsForAnExtendedRun() throws {
        let mac = slowMac(milliseconds: 40)
        let (limits, start) = (limits, ContinuousClock.now)
        let run = Gather(GatherOptions(), limits: limits, start: start)
        let ended = Shared<Duration?>(nil)
        Thread.detachNewThread {
            run.waitForWatchdog()
            ended.value.withLock { $0 = .now - start }
        }
        _ = run.run(on: mac)
        #expect(.now - start > limits.watchdog && ended.value.withLock { $0 } == nil)
        waitExactly((start + limits.watchdog + run.extra.used - .now).inSeconds + 0.2)
        #expect(ended.value.withLock { $0 } != nil)
    }

    // MARK: Missing answers

    /// Its application gives no answer once, just before the move of the first window.
    @Test(arguments: [1, 5]) func oneMissingAnswerDoesNotEndTheMoves(count: Int) throws {
        let mac = FakeMac()
        add(count, to: mac)
        mac.change(count - 1) { $0.missesLook = 1 }
        #expect(try gather(on: mac).lines.first == "Moved \(count == 1 ? "one window" : "5 windows") to the main display:")
    }

    /// Its place says that it arrived. The second missing answer ends the moves.
    @Test(arguments: [1, 3]) func aWindowThatArrivedWithoutAnAnswerWasMoved(count: Int) throws {
        let mac = FakeMac(behaviors: [1: .movesWithoutAnswer])
        add(count, to: mac)
        let report = try gather(on: mac)
        #expect(report.lines == (count == 1
            ? ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]
            : ["Moved 2 windows to the main display:", "  Notes: 2", "MSG: 1104", "One window may not have moved in time. Run this again:", "  Notes: 1", "ERR: 1008"]), "\(report.text)")
    }

    /// It can still be moved later.
    @Test func aWindowThatDidNotArriveIsNotCalledUnmoved() throws {
        let mac = FakeMac(behaviors: [1: .givesNoAnswerWhenMoved])
        add(1, to: mac)
        let report = try gather(on: mac)
        #expect(report.lines == ["One window may not have moved in time. Run this again:", "  Notes: 1", "ERR: 1008"] && mac.requests.count == 1, "\(report.text)")
    }

    // MARK: Changes between two rounds

    /// `change` comes once the second round has begun. Gives the result and the requests before and after it.
    private func run(_ change: @escaping @Sendable (FakeMac) -> Void) throws -> (report: Report, mac: FakeMac, before: Int, after: Int) {
        let mac = slowMac(milliseconds: 40)
        let before = Shared<Int?>(nil)
        mac.atEachStep { mac, _ in
            guard mac.hiddenReads == 2 else { return }
            let isFirst = before.value.withLock { before in
                defer { before = before ?? mac.requests.count }
                return before == nil
            }
            if isFirst { change(mac) }
        }
        let report = try gather(on: mac, limits: longLimits)
        let count = try #require(before.value.withLock { $0 })
        #expect(count > 0 && count < 90)
        return (report, mac, count, mac.requests.count - count)
    }

    @Test func aDisplayChangeEndsTheMoves() throws {
        let (report, _, before, after) = try run { $0.changeDisplays() }
        #expect(after == 0 && report.lines.first == "The displays may have changed. Run the command again. ERR: 1005", "\(report.text)")
        let (moved, late) = counts(in: report)
        #expect(moved > 0 && moved + late == before && report.status == 1, "\(report.text)")
    }

    @Test func nothingIsMovedWhileMissionControlIsOpen() throws {
        let (report, mac, _, after) = try run { $0.set(.open) }
        #expect(after == 0 && mac.requestsWhileOpen.isEmpty && report.text.contains("ERR: 1015") && report.status == 1, "\(report.text)")
    }

    /// The window in front is the last one.
    @Test func aWindowThatSomebodyBroughtBackStaysThere() throws {
        let (report, mac, _, _) = try run { $0.change(0) { $0.frame = elsewhere } }
        #expect(mac.frames[0] == elsewhere && report.lines == ["Moved 89 windows to the main display:", "  Notes: 89", "MSG: 1104"], "\(report.text)")
    }

    /// The application is asked only at the start of each round, so those of this round are still moved.
    @Test func theWindowsOfAnApplicationThatWasHiddenStay() throws {
        let requests = Shared<Int?>(nil)
        let (report, mac, _, _) = try run { mac in
            mac.hide(notes)
            mac.atEachStep { mac, _ in
                if mac.hiddenReads == 3 { requests.value.withLock { $0 = $0 ?? mac.requests.count } }
            }
        }
        let (moved, late) = counts(in: report)
        let hidden = report.text.firstMatch(of: /0 fullscreen, (\d+) hidden/).flatMap { Int($0.1) } ?? 0
        #expect(moved > 0 && moved <= movedOnes(mac) && hidden > 0 && moved + late + hidden == 90, "\(report.text)")
        // None is asked to move in the third round.
        if let requests = requests.value.withLock({ $0 }) { #expect(mac.requests.count == requests) }
    }
}
