import CoreGraphics
import OmniSpaceParkSettings
import Testing

@testable import CheckCore
@testable import OmniSpaceParkCore

/// With what the two tools really print. If a line of theirs changes, this says which one the check must learn.
@Suite struct KnownLinesTests {
    private static let program = "/tools/gather-windows"
    private let known = KnownLines(names: ["Notes", "Mail (Beta)", "Main", "LG Ultra HD", program, "/saved.json"], lines: [])
    private let notes = Application(pid: 1, name: "Notes", bundleID: "notes", isHidden: false, isBackground: false)
    private let mail = Application(pid: 2, name: "Mail (Beta)", bundleID: "mail", isHidden: false, isBackground: false)
    private let place = CGRect(x: -10.5, y: 20, width: 300, height: 200)

    private func unknown(_ lines: [String]) -> [String] {
        lines.flatMap { $0.split(separator: "\n").map(String.init) }.filter { !known.contains($0) }
    }

    @Test func c8_knowsWhatGatherWindowsPrints() {
        for applications in [[notes], [notes, notes, mail]] {
            var findings = Findings()
            (findings.lost, findings[.toMove], findings[.moved], findings[.misfit]) = (1, applications, applications, applications)
            (findings[.stuck], findings[.unconfirmed], findings.unchecked) = (applications, applications, applications)
            (findings[.notReported], findings[.maybeSheet]) = (applications, applications)
            (findings[.dialog], findings[.nowLost]) = (applications, applications)
            (findings.misplaced, findings.wereMisplaced, findings[.wrongPosition]) = (applications, applications, applications)
            (findings.hasWindowList, findings.displaysChanged) = (false, true)
            #expect(unknown(Report(findings, options: GatherOptions(), targetIsMain: true).lines) == [])
            findings.forbidden = Set(applications)
            findings.terminal = applications.count == 1 ? nil : "Notes"
            for isDryRun in [false, true] {
                var options = GatherOptions()
                options.dryRun = isDryRun
                for isMain in [false, true] {
                    #expect(unknown(Report(findings, options: options, targetIsMain: isMain).lines) == [])
                    #expect(unknown(Report(Findings(), options: options, targetIsMain: isMain).lines) == [])
                }
            }
        }
        for canName in [true, false] {
            let lines = ["Notes", nil].flatMap { Report.noPermission(terminal: $0, canNameApplications: canName).lines }
            #expect(unknown(lines) == [])
        }
        #expect(unknown(Report.areRunning(WindowManager.allCases).lines + Report.noDisplay.lines + Report.missionControlIsOpen.lines) == [])
        var all = GatherOptions()
        all.all = true
        #expect(unknown(Report(Findings(), options: all, targetIsMain: false).lines) == [])
        for applications in [[mail], [mail, Application(pid: 9, name: "Notes", bundleID: nil, isHidden: false, isBackground: false)]] {
            for (terminal, isTrusted) in [("Notes", true), ("Notes", false), (nil, true), (nil, false)] {
                let lines = Messages.noPermission(terminal, for: applications, isTrusted: isTrusted)
                let answer = GatherAnswer(lines.joined(separator: "\n"))
                #expect(unknown(lines) == [] && answer.areListsComplete && answer.problems.map { "  " + $0.text } == lines.filter { $0.hasPrefix(" ") })
            }
        }
        #expect(unknown([
            Messages.noAnswerFromMacOS, Messages.log("The log of this run is not complete: /saved.json/20261225T101112.123Z-gather-windows-4.log"),
            Messages.log("The log could not be written in /saved.json"), Messages.defaultsWereUsed,
        ]) == [])
    }

    /// The check reads the same lines, and shares no code with the program.
    @Test(arguments: [1, 2, 12]) func theCheckUnderstandsWhatGatherWindowsPrints(count: Int) {
        let several = (0..<count).map { pid in
            Application(pid: Int32(pid), name: "Notes", bundleID: nil, isHidden: false, isBackground: false)
        }
        var findings = Findings()
        (findings.lost, findings[.toMove], findings[.moved], findings[.misfit]) = (count, several, several, several)
        (findings[.stuck], findings[.unconfirmed]) = (several, several)
        findings.unchecked = several + [mail]
        (findings.forbidden, findings.terminal) = ([mail], "Terminal")
        (findings[.notReported], findings[.maybeSheet]) = (several, several)
        (findings[.dialog], findings[.nowLost], findings[.mayHaveMoved]) = (several, several, several)
        (findings.misplaced, findings.wereMisplaced, findings[.wrongPosition]) = (several, several, several)
        (findings.hasWindowList, findings.displaysChanged) = (false, true)
        (findings.minimized, findings.fullscreen, findings.inHiddenApplications) = (3, 2, 1)
        var dryRun = GatherOptions()
        dryRun.dryRun = true
        for (options, first) in [(GatherOptions(), GatherAnswer.List.moved), (dryRun, .wouldMove)] {
            findings.mayBeSaved.toggle()
            let answer = GatherAnswer(Report(findings, options: options, targetIsMain: count == 1).text)
            #expect(answer.rows.map(\.list) == [first, .notFullyVisible, .notMoved, .notInTime])
            #expect(answer.rows.allSatisfy { $0.name == "Notes" && $0.count == count } && answer.areListsComplete)
            #expect(answer.problems.map(\.cause) == [.noAnswer, .wrongPosition, .mayHaveMoved, .notReported, .stillOutOfReach, .dialog, .nowOutOfReach])
            #expect(answer.forbiddenApplications == 1)
            #expect(answer.problems.map(\.windows) == [0, count, count, count, count, count, count])
            #expect(answer.problems.map { $0.names(among: ["Notes", "Mail (Beta)"]) } == Array(repeating: ["Notes"], count: 7))
            #expect(answer.mayDisplaysHaveChanged && !answer.wereAllWindowsChecked && answer.didMacOSAnswer)
            #expect(answer.skipped.map { [$0.minimized, $0.fullscreen, $0.hidden] } == [3, 2, 1])
        }
        #expect(!GatherAnswer(Messages.noAnswerFromMacOS).didMacOSAnswer)
        var all = GatherOptions()
        all.all = true
        for options in [GatherOptions(), all] {
            #expect(GatherAnswer(Report(Findings(), options: options, targetIsMain: true).text).skipped?.hidden == 0)
        }
    }

    private func display(_ name: String, _ x: CGFloat, rate: Double = 59.95) -> ConnectedDisplay {
        ConnectedDisplay(
            id: 1, key: name, name: name, vendor: 1, product: 1, serial: 1, isMain: x == 0,
            state: ConnectedDisplay.State(
                frame: CGRect(x: x, y: 0, width: 1000, height: 1000), pixels: CGSize(width: 2000, height: 2000),
                refreshRate: rate, isMirror: rate == 0))
    }

    private func report(
        _ windows: [TestedWindow] = [], stop: Stop? = nil, shifts: [Shift] = [], end: [ConnectedDisplay]? = nil,
        notCompared: [String] = [], removal: Removal = .inTime, isEndKnown: Bool = true, parking: ConnectedDisplay? = nil, sleepNotes: [String] = [],
        savedNote: Notice? = nil, movedWindows: [MovedWindow] = []
    ) -> [String] {
        let start = [display("Main", 0), display("LG Ultra HD", 1000)]
        return ParkingReport(
            ParkingResults(
                stop: stop, windows: windows, areOwnWindows: false, appTrial: nil, start: start, end: end ?? start, isEndKnown: isEndKnown,
                notCompared: notCompared, shifts: shifts, removal: removal, parking: parking,
                sleepNotes: sleepNotes, savedNote: savedNote, changedSettings: [],
                ended: .seconds(90), movedWindows: movedWindows)
        ).logText.split(separator: "\n").map(String.init)
    }

    @Test func c8_knowsWhatParktestPrintsAboutWindows() {
        var windows: [TestedWindow] = []
        let window = ChosenWindow(number: 1, pid: 1, application: "Mail (Beta)", frame: place)
        let ends: [WindowState?] = [nil, .notShown, .notReported(place), .noAnswer, .noPlace, .gone, .open(place)]
        for end in ends {
            for final in [nil, place, place.offsetBy(dx: 50, dy: 0)] {
                for isBack in [false, true] {
                    var tested = TestedWindow(window: window, home: display("Main", 0), target: place)
                    windows.append(tested)
                    (tested.parkedAt, tested.end, tested.final, tested.hasReturned) = (.zero, end, final, isBack)
                    windows.append(tested)
                    (tested.hiddenSince, tested.hiddenUntil) = (.zero, .seconds(20.04))
                    windows.append(tested)
                    (tested.drift, tested.changedSize, tested.seenOn) = (3.456, CGSize(width: 1, height: 2), ["Main", "LG Ultra HD"])
                    (tested.wasUnseen, tested.wasTaken, tested.sizeOnReturn) = (true, true, CGSize(width: 1, height: 2))
                    windows.append(tested)
                    tested.target = tested.target.offsetBy(dx: 9, dy: 0)
                    (tested.wasAskedBack, tested.hiddenSince) = (true, nil)
                    windows.append(tested)
                }
            }
        }
        #expect(unknown(report(windows)) == [])
    }

    @Test func c8_knowsWhatParktestPrintsAboutOtherWindows() {
        let moved = [(nil, .at(place)), (place, .closed), (place, .unknown), (place, .at(place))].map { parkedAt, end in
            MovedWindow(application: "Mail (Beta)", pid: 1, number: 7, start: place, parkedAt: parkedAt, end: end)
        }
        var other = moved[0]
        other.application = "Notes"
        for windows in [[other], moved, moved + [other]] {
            let lines = report(movedWindows: windows)
            #expect(lines.contains { $0.hasSuffix("ERR: 2076") } && unknown(lines) == [])
        }
    }

    /// The check reads the line of a window that keeps moving itself, so this is what `parktest` really prints.
    @Test(arguments: [2, 5])
    func c8_knowsWhatParktestPrintsAboutAWindowThatMovesItself(times: Int) throws {
        let line = String.leftInView("Mail (Beta)", window: 4014, times: times, at: place)
        #expect(unknown([line]) == [])
        let move = try #require(SelfMove(line))
        #expect(move.application == "Mail (Beta)" && move.number == 4014 && move.frame == place)

        let window = ChosenWindow(number: 1, pid: 1, application: "Mail (Beta)", frame: .zero)
        var tested = TestedWindow(window: window, home: display("Main", 0), target: .zero)
        (tested.parkedAt, tested.wasAskedBack, tested.end, tested.final) = (.zero, true, .open(place), place)
        for time in 0..<times {
            _ = tested.selfMoves.see(.zero, at: .seconds(2 * time), target: .zero, most: times)
            _ = tested.selfMoves.see(place, at: .seconds(2 * time + 1), target: .zero, most: times)
        }
        let lines = report([tested])
        #expect(lines.contains { $0.contains("It moved away by itself \(times) time") } && unknown(lines) == [])
    }

    @Test func c8_knowsWhatParktestPrintsAboutTheDisplaysAndTheEnd() {
        let stops: [Stop] = [
            .notSaved, .slept, .unsteadyAfterSleep(waited: .seconds(120)), .requested, .displaysMoved,
            .displaysMovedDuringInput, .putBackFailed, .displaysChanged, .displaysUnsteady, .displaysNotListed,
            .notCreated, .neverAppeared, .wrongNumbers, .notPlaced, .misplaced(place), .mirrored, .parkingDisplayChanged,
            .noAnswer(application: "Notes"),
        ]
        let original = display("LG Ultra HD", 1000)
        let states: [ConnectedDisplay.State?] = [nil, display("", 2920).state, display("", 0, rate: 0).state]
        var shifts: [Shift] = []
        for state in states {
            for step in [nil, .adding, .placing, .removing, .sleeping] as [DisplayStep?] {
                for (end, isPutBack) in [(nil, false), (.seconds(3), false), (.seconds(3), true)] as [(Duration?, Bool)] {
                    shifts.append(
                        Shift(
                            original: original, seen: state, latest: state, start: .zero, end: end, step: step,
                            laterStep: step == nil ? .placing : nil, wasPutBack: isPutBack))
                }
            }
        }
        let moved = [display("Main", 0), display("LG Ultra HD", 1000, rate: 0)]
        for stop in stops.map(Optional.some) + [nil] {
            #expect(unknown(report(stop: stop)) == [])
            #expect(unknown(report(stop: stop, shifts: shifts, end: moved)) == [])
        }
        var lost = TestedWindow(
            window: ChosenWindow(number: 1, pid: 1, application: "Notes", frame: place), home: original, target: place)
        lost.end = .noAnswer
        var parking = display(ParkingDisplay.name, 0)
        for hasName in [true, false] {
            parking.hasName = hasName
            let lines = report(
                [lost], end: [display("Main", 0)], notCompared: ["Main", "LG Ultra HD"], removal: .stillThere, parking: parking,
                savedNote: Messages.savedNotDeleted("/saved.json"))
            #expect(unknown(lines) == [])
        }
        #expect(unknown(report(end: moved + [display("Notes", 5000)])) == [])
        #expect(unknown(report(end: moved, removal: .late)) == [])
        #expect(unknown(report(end: moved, notCompared: ["Main"], removal: .unknown, isEndKnown: false)) == [])
    }

    /// Those that it prints meanwhile, and its reasons not to start.
    @Test func c8_knowsTheOtherLinesOfParktest() throws {
        #expect(unknown([
            Messages.addingDisplay, Messages.hiding(1, for: "20 seconds"), Messages.hiding(214, for: "1 minute"),
            Messages.returningAgain(["Notes", "Mail (Beta)", "Notes"]), Messages.watching, Messages.stopping, Messages.waitingAfterSleep,
            "The Mac slept for 12.3 seconds.", "macOS announced sleep, but the Mac did not sleep.",
            "The displays did not become steady within 2 minutes.", "After that, the windows were here:",
            "  Notes from Main: closed, minimized or hidden", "  Notes from Main: at (1, 2), 3 x 4 points, on LG Ultra HD",
            "  Notes from Main: at (1, 2), 3 x 4 points, on OmniSpaceWM Parking",
            "  Notes from Main: at (1, 2), 3 x 4 points, on no display",
            Messages.log("The log of this run is not complete: /saved.json/20261225T101112.123Z-parktest-4242.log"),
            Messages.lastTestNotFinished, Messages.anotherParktest, Messages.noLock, Messages.noGatherWindows, Messages.noParkingDisplay,
            Messages.noWindowNumbers, Messages.noTerminal, Messages.nothingToHide, Messages.parkingDisplayExists("Main"),
            Messages.noResolution("Main"), Messages.noMacStart, Messages.savedNotUpdated, Messages.testWindowOpen("Notes"),
            Messages.changedAtTheEnd(isAgain: false), Messages.savedByAnother("/saved.json").text, "Not hidden: Mail (Beta) (2), Notes (1)",
        ] + WindowManager.allCases.map(Messages.quitFirst) + Messages.savedByAnother("/saved.json").details) == [])
        for names in [["Notes"], ["Notes", "Notes", "Mail (Beta)"]] {
            #expect(unknown([
                Messages.notReturned(names), Messages.notReturnedHidden(names, isAgain: false), Messages.notReturnedElsewhere(names, isAgain: false),
                Messages.movedByOwner(names), Messages.windowClosed(names), Messages.windowChanged(names, isOwn: false),
                Messages.leftInView(names), Messages.notHiddenKinds(names), Messages.alreadyOutOfReach(names),
            ]) == [])
        }
        #expect(unknown(["OmniSpaceWM is running. Quit OmniWM first. ERR: 2004"]).count == 1)
        for reason in [
            "it is not an ordinary file", "it belongs to another account", "it is larger than 1000000 bytes",
            "this account may not open it", "macOS gave error 5", "their folder is a link", "something else has the name of their folder",
            "a link to their folder leads to nothing", "it was moved or deleted just now",
        ] {
            let notice = try #require(SavedFile.unreadable(Unreadable(reason: reason)).reasonToStay(at: "/saved.json"))
            #expect(unknown([notice.text] + notice.details) == [])
        }
        let other = try #require(SavedFile.otherVersion(1).reasonToStay(at: "/saved.json"))
        #expect(unknown([other.text] + other.details) == [])
    }

    @Test(arguments: [("Notes", true), ("Mail (Beta)", true), ("Private", false), ("Private Notes", false)])
    func c8_knowsAWindowThatMovedItself(application: String, isKnown: Bool) throws {
        let line = "\(application) moved its window 12 back by itself 5 times, so it was left there. It is in view at (-10.5, 20), 300 x 200 points."
        #expect(known.contains(line) == isKnown)
        let move = try #require(SelfMove(line))
        #expect(move.application == application && move.number == 12 && move.frame == place)
        #expect(!known.contains(line + " Private") && SelfMove(line + " Private") == nil)
    }

    @Test(arguments: [
        "Moved 1 windows to the main display:", "Moved -1.5 windows to the main display:", "Moved 2.5 windows to the main display:", "  Notes: 0",
        "1 applications did not answer (Notes). ERR: 1009", "One application did not answer (Notes, Mail (Beta)). ERR: 1009",
        "The defaults were used.", "Private budget draft", "Private did not answer, so the test stopped. ERR: 2037", "  Private: 2", "Notes did not answer, so the test stopped. ERR: 2037 Private", " Notes: 2",
        "2 application windows did not return (Notes, Private). Run \"parktest restore\", then \"gather-windows\" if they are still missing. ERR: 2048",
        "Private is not as before. Correct it in System Settings > Displays. ERR: 2043", "2 windows were hidden and returned. The displays are as before. MSG: 2102", "Not hidden: Private (2)",
        "Private windows were hidden and returned. Notes moved and is back. MSG: 2106", "Private. Notes moved and is back. MSG: 2106",
        "  Notes from Private: not tested", "Hiding Private windows for 20 seconds. Press Ctrl-C to stop.", "",
        "The log of this run is not complete: /saved.json/Private.log", "1. Did the windows stay where they were put? Private",
        "One application did not answer (Private). ERR: 1009", "2 applications did not answer (Notes, Private). ERR: 1009",
        "One application did not answer (Notes).", "One application did not answer (Notes). ERR: 1011", "ERR: 1009", "ERR: Private", "MSG: 1101", "MSG: Private",
        "  MSG: 1104", "  ERR: 1008", "  Private", "Private needs permission to move the windows of this application:",
        "Notes needs permission to move the windows of Private:",
        "No windows out of reach on the visible Spaces. [Skipped: 1 minimized, 0 fullscreen, 0 hidden]",
        "[Skipped: 1 minimized, 0 fullscreen, 0 hidden] MSG: 1101",
        "Could not move one application window (Notes). Private ERR: 1011", "Private is still out of reach.",
        "Private windows may not have moved in time. Run this again:", "[Skipped: 1 minimized, 0 fullscreen, 0 hidden] Private",
        "Private [Skipped: 1 minimized, 0 fullscreen, 0 hidden]", "Private applications could not be checked.",
        "To include it, add it for Private in System Settings > Privacy & Security > System & App Protection Override and set it to Always.",
    ])
    func c8_knowsNothingElse(_ line: String) { #expect(!known.contains(line)) }

    @Test func c8_knowsTheChangedSettings() {
        let line = "  parking.timeHidden: 30 s, default 20 s"
        #expect(!known.contains(line) && KnownLines(names: [], lines: [line]).contains(line))
        #expect(!KnownLines(names: [], lines: []).contains(" did not answer."))
    }
}
