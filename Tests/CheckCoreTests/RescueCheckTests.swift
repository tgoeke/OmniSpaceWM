import CoreGraphics
import Foundation
import OmniSpaceParkCore
import OmniSpaceParkSettings
import TestAppCore
import Testing

@testable import CheckCore

/// The numbers are those of the acceptance criteria in story S1.03.
@MainActor @Suite struct RescueCheckTests {
    private let marker = "marker12345"

    private func check(_ desk: FakeDesk, fullscreen: Bool = false, settings: Settings = Settings()) -> CheckReport {
        RescueCheck.run(on: desk, withFullscreen: fullscreen, marker: marker, settings: settings)
    }

    private func numbers(_ word: String, in report: CheckReport) -> Set<Int> {
        Set(report.lines.filter { $0.hasPrefix(word) }.compactMap {
            Int($0.dropFirst(word.count).drop { $0 == " " }.prefix { $0 != "." })
        })
    }

    @Test func aWorkingCommandPassesEveryCheck() {
        let desk = FakeDesk()
        let report = check(desk)
        #expect(numbers("passed", in: report) == Set(1...7), "\(report.lines)")
        #expect(report.status == 0)
        #expect(report.lines[0].contains("past the edge: 4480,130 420 x 300 to 0,30 420 x 300"))
        #expect(report.lines[0].contains("wholly outside, not listed by macOS as on screen: 4700,130"))
        #expect(report.lines[3].contains("took 1.3 s of 10 s at most"))
        #expect(report.lines[5].contains("minimized left alone and counted (2 to 5)"))
        #expect(report.lines.contains { $0.contains("--fullscreen") })
        #expect(desk.said.count == 1)
        #expect(desk.said.first?.contains("do not move, open or close windows") == true)
        #expect(desk.kinds.isEmpty)
        desk.wait(.seconds(1))
        #expect(desk.list?.count == 2)
    }

    @Test func c6_fullscreenIsIncludedOnRequest() {
        let desk = FakeDesk()
        let report = check(desk, fullscreen: true)
        #expect(report.status == 0, "\(report.lines)")
        #expect(report.lines[5].contains("fullscreen left alone and counted (0 to 1)"))
        #expect(desk.kinds.isEmpty)
    }

    /// It printed the right result, and then crashed.
    @Test func c5_theFullscreenRunMustEndWithZero() {
        let desk = FakeDesk()
        desk.changeRun = { run, arguments in if arguments.isEmpty, run.output.contains(" 1 fullscreen") { run.status = 134 } }
        #expect(numbers("FAILED", in: check(desk, fullscreen: true)) == [5])
    }

    /// Criterion 9. Each fault, and the checks that must notice it.
    nonisolated static let faults: [(Fault, Set<Int>)] = [
        (.movesNothing, [1, 4]),
        (.resizes, [1, 4]),
        (.resizesByAPoint, [1, 4]),
        (.movesUnderTheMenuBar, [1, 4]),
        (.movesToTheWrongDisplay, [1, 4]),
        (.leavesItOutOfView, [1, 4]),
        (.movesATestWindowInReach, [2]),
        (.closesTheOwnersWindow, [2]),
        (.hidesTheOwnersWindow, [2]),
        (.movesTheOwnersWindow, [2]),
        (.closesATestWindow, [2]),
        (.dryRunMovesTheLostWindow, [3]),
        (.dryRunMovesAnother, [3]),
        (.dryRunHidesTheOwnersWindow, [3]),
        (.dryRunShowsTheOwnersWindow, [3]),
        (.opensTheOwnersWindowAgain, [2]),
        (.dryRunOpensTheOwnersWindowAgain, [3]),
        (.dryRunUnminimizes, [3, 6]),
        (.dryRunListsAnotherNumberWithoutASpace, [3]),
        (.dryRunListsNothing, [3]),
        (.dryRunCountsWrongly, [3]),
        (.dryRunListsNoNumber, [3, 7]),
        (.takesTooLong, [4]),
        (.neverEnds, [4]),
        (.neverEndsWithAFrozenApplication, [4]),
        (.hidesTheFrozenApplication, [4]),
        (.alwaysSaysZero, [5]),
        (.saysOneWithNothingLost, [5]),
        (.acceptsAnything, [5]),
        (.dryRunSaysZeroWithALostWindow, [5]),
        (.saysZeroWithAFrozenApplication, [1, 5]),
        (.realRunSaysOneWithNothingLost, [5]),
        (.saysOneAfterARescue, [5]),
        (.unminimizes, [6]),
        (.movesTheHiddenWindow, [6]),
        (.doesNotCount, [6]),
        (.countsWrongly, [6]),
        (.mixesUpTheCounts, [6]),
        (.rescuesAMinimizedWindow, [6]),
        (.rescuesAHiddenWindow, [6]),
        (.rescuesSkippedWindowsThatAreOutside, [6]),
        (.countsNothingWhenItRescues, [6]),
        (.dryRunCountsNothingWithALostWindow, [6]),
        (.closesAWindowThatIsNotInView, [2]),
        (.dryRunClosesAWindowThatIsNotInView, [3]),
        (.printsATitle, [3, 7]),
        (.printsTheTitleOfTheFrozenApplication, [3, 7]),
        (.printsATitleAsAnApplication, [7]),
        (.printsATitleForABadOption, [7]),
    ]

    @Test(arguments: faults) func c9_theRightCheckFails(fault: Fault, expected: Set<Int>) {
        let desk = FakeDesk()
        desk.fault = fault
        let report = check(desk)
        #expect(numbers("FAILED", in: report) == expected, "\(report.lines)")
        #expect(report.status == 1)
        #expect(!report.lines.contains { $0.contains(marker) })
        #expect(desk.kinds.isEmpty)
    }

    /// Both windows are back, but the run says that nothing was lost, or names one or three.
    @Test(arguments: [0, 1, 3]) func c1_aRescueMustListWhatItBrought(named: Int) {
        let desk = FakeDesk()
        desk.changeRun = { run, arguments in
            guard arguments.isEmpty, run.output.contains("Moved 2 windows") else { return }
            let counts = run.output.split(separator: "\n").first { $0.hasPrefix("[Skipped: ") } ?? ""
            run.output = named > 0
                ? run.output.replacing("Moved 2 windows", with: named == 1 ? "Moved one window" : "Moved 3 windows")
                    .replacing(": 2\n", with: ": \(named)\n")
                : "No windows out of reach on the visible Spaces. \(counts) MSG: 1101"
        }
        let report = check(desk)
        #expect(numbers("FAILED", in: report) == [1], "\(report.lines)")
    }

    @Test func c9_everyFaultIsTried() {
        #expect(Set(Self.faults.map(\.0)) == Set(Fault.allCases))
    }

    // MARK: Criterion 8

    @Test func c8_stopsBeforeOpeningAnything() {
        let reasons: [(String, (FakeDesk) -> Void)] = [
            ("OmniWM is running", { $0.windowManagers = [.omniWM] }),
            ("OmniSpaceWM is running. Quit it first.", { $0.windowManagers = [.omniSpaceWM] }),
            ("OmniSpaceWM and OmniWM are running. Quit them first.", { $0.windowManagers = WindowManager.allCases }),
            ("Privacy & Security > System & App Protection Override, then", { $0.isTrusted = false }),
            ("Privacy & Security > Device Control and Data Access, then", { ($0.isTrusted, $0.canNameApplications) = (false, false) }),
            ("already running", { $0.testApplicationIsRunning = true }),
            ("no window list", { $0.list = nil }),
            ("main display", { $0.screens = [] }),
            ("out of reach: Notes.", { $0.change(1) { $0.frame.origin.x = 4450 } }),
        ]
        for (reason, prepare) in reasons {
            let desk = FakeDesk()
            prepare(desk)
            let report = check(desk)
            #expect(report.lines.first?.contains(reason) == true, "\(report.lines)")
            #expect(report.lines.count == 2)
            #expect(report.status == 2)
            #expect(desk.everOpened == 0)
            #expect(desk.said.isEmpty)
            #expect(desk.runs.isEmpty)
        }
    }

    @Test func c8_believesTheDryRunAboutAWindowThatMacOSDoesNotList() {
        let desk = FakeDesk()
        desk.alsoWouldMove = "Mail"
        let report = check(desk)
        #expect(report.lines.first?.contains("out of reach: Mail.") == true)
        #expect(report.status == 2)
        #expect(desk.everOpened == 0)
        #expect(desk.runs == [["--dry-run"]])
    }

    /// macOS can list a window that is wholly outside every display as not on screen, and the application
    /// may not report it to gather-windows either.
    @Test func c8_noticesAWindowOutsideEveryDisplay() {
        let outside = CGRect(x: 9000, y: 100, width: 800, height: 600)
        let desk = FakeDesk()
        desk.change(2) { $0.frame = outside }
        let report = check(desk)
        #expect(report.lines.first?.contains("outside every display: Mail.") == true, "\(report.lines)")
        #expect(report.status == 2 && desk.everOpened == 0 && desk.runs.isEmpty)

        // The same later: no rescue follows.
        let later = FakeDesk()
        later.afterOpening = { $0.change(2) { $0.frame = outside } }
        #expect(check(later).status == 2)
        #expect(!later.runs.contains([]))
    }

    @Test func c8_isNotStoppedByOtherWindowsThatAreNotOnScreen() {
        let changes: [(FakeDesk) -> Void] = [
            // On another Space, also if only a part of it is within a display.
            { $0.change(2) { $0.frame.origin.x = 3100 } },
            { $0.change(2) { $0.frame.origin.x = 4450 } },
            // Minimized, in a hidden application, or closed and still listed.
            { desk in
                desk.change(2) { $0.frame.origin.x = 9000 }
                desk.notOpen = [2]
            },
            // A helper of an application.
            { $0.change(2) { $0.frame = CGRect(x: 9000, y: 0, width: 53, height: 48) } },
            { desk in
                desk.change(2) {
                    $0.frame.origin.x = 9000
                    $0.alpha = 0
                }
            },
        ]
        for (index, change) in changes.enumerated() {
            let desk = FakeDesk()
            change(desk)
            #expect(check(desk).status == 0, "\(index)")
        }
    }

    private nonisolated static func generic(_ terminal: String, _ list: String) -> String {
        "\(terminal) needs permission to control other applications. Allow it in System Settings > Privacy & Security > \(list), "
            + "then run the command again. ERR: 1001"
    }

    private nonisolated static func forbidden(_ count: Int, first: String? = nil) -> String {
        let them = count == 1 ? "it" : "them"
        return [
            first ?? "No windows out of reach were found, but \(count == 1 ? "one application" : "\(count) applications") could not be checked.",
            "To include \(them), add \(them) for Warp in System Settings > Privacy & Security > System & App Protection Override and set "
                + "\(them) to Always.",
            "ERR: 1010",
        ].joined(separator: "\n")
    }

    /// For example if macOS did not answer it in time.
    @Test func c8_noRescueFollowsADryRunThatCouldNotRun() {
        for rescue in 1...3 {
            for (output, status, reason) in [
                ("macOS did not answer. Nothing was moved. ERR: 1004", 2, "macOS did not answer gather-windows"),
                ("No visible display was found. ERR: 1003\nNothing was moved.", 2, "gather-windows could not run"),
                (Self.forbidden(1), 1, "may control only some applications"),
                (Self.generic("Warp", "Device Control and Data Access"), 1, "The terminal needs permission to control other applications"),
                ("The displays may have changed. Run the command again. ERR: 1005", 1, "the displays may have changed"),
                ("Some windows could not be checked. Run the command again. ERR: 1015", 1, "could not check some windows"),
            ] {
                let desk = FakeDesk()
                var looks = 0
                desk.changeRun = { run, arguments in
                    guard arguments == ["--dry-run"] else { return }
                    looks += 1
                    if looks == rescue + 1 { run = Run(output: output, status: Int32(status), seconds: 9.5) }
                }
                let report = check(desk)
                #expect(desk.runs.count { $0.isEmpty } == rescue - 1)
                #expect(report.status == 2 && report.lines.contains { $0.contains(reason) }, "\(report.lines)")
                #expect(desk.kinds.isEmpty)
            }
        }
    }

    @Test func c8_anEmptyDryRunIsNoAnswer() {
        let desk = FakeDesk()
        desk.changeRun = { run, _ in run = Run(output: "", status: 0, seconds: 0.5) }
        let report = check(desk)
        #expect(report.status == 1 && desk.runs == [["--dry-run"]], "\(report.lines)")
    }

    @Test func c8_noRescueFollowsADryRunThatChangedOrMissedSomething() {
        let faults: [Fault] = [
            .dryRunMovesAnother, .dryRunHidesTheOwnersWindow, .dryRunShowsTheOwnersWindow, .dryRunMovesTheLostWindow,
            .dryRunListsNothing, .dryRunCountsWrongly, .dryRunSaysZeroWithALostWindow, .dryRunUnminimizes,
            .dryRunOpensTheOwnersWindowAgain, .dryRunListsAnotherNumberWithoutASpace,
            .dryRunClosesAWindowThatIsNotInView, .dryRunCountsNothingWithALostWindow,
        ]
        for fault in faults {
            let desk = FakeDesk()
            desk.fault = fault
            _ = check(desk)
            // The one rescue before a test window was lost.
            #expect(desk.runs.count { $0.isEmpty } <= 1, "\(fault)")
            #expect(desk.runs.last == ["--dry-run"], "\(fault)")
        }
    }

    /// macOS removes a closed window from its list, or keeps it. The application does not report it either way.
    @Test func c3_noticesThatAMinimizedWindowWasClosed() {
        for staysListed in [false, true] {
            let desk = FakeDesk()
            desk.notOpen = [2]
            desk.beforeRun = { desk, _ in
                guard desk.runs.count == 3 else { return }
                if staysListed { desk.notReported = [2] } else { desk.list?.removeAll { $0.number == 2 } }
            }
            let report = check(desk)
            #expect(numbers("FAILED", in: report) == [3], "\(report.lines)")
            #expect(report.lines[2].contains("a window of Mail that was not in view is gone"))
            #expect(desk.runs == [["--dry-run"], ["--dry-run"], [], ["--dry-run"]])
        }
    }

    @Test func c3_tabsAndHelperWindowsMayDisappear() {
        let desk = FakeDesk()
        desk.notOpen = [2]
        desk.notReported = [2]
        desk.beforeRun = { desk, _ in if desk.runs.count == 3 { desk.list?.removeAll { $0.number == 2 } } }
        #expect(check(desk).status == 0)
    }

    /// Then nobody could tell whether one of its windows was closed.
    @Test func c8_stopsIfAnApplicationDoesNotSayWhichWindowsItHas() {
        let desk = FakeDesk()
        desk.notOpen = [2]
        desk.silent = [2]
        let report = check(desk)
        #expect(report.lines.first?.contains("Mail did not say which windows it has") == true, "\(report.lines)")
        #expect(report.status == 2 && desk.everOpened == 0 && desk.runs.isEmpty)

        // If it stops answering during a run, that is no proof that a window was closed.
        let later = FakeDesk()
        later.notOpen = [2]
        later.beforeRun = { desk, _ in if desk.runs.count == 3 { desk.silent = [2] } }
        let laterReport = check(later)
        #expect(numbers("FAILED", in: laterReport).isEmpty && laterReport.status == 2, "\(laterReport.lines)")
    }

    /// Whatever failed: here the time and a title. Also if the same fault was already seen in a rescue.
    @Test func c8_noRescueFollowsAFailedLook() {
        let faults: [(inout Run) -> Void] = [{ $0.seconds = 10.3 }, { $0.output += "\nmarker12345" }]
        for (index, spoil) in faults.enumerated() {
            let desk = FakeDesk()
            desk.changeRun = { run, arguments in
                if desk.runs.count == 3 || desk.runs.count == 4 && arguments == ["--dry-run"] { spoil(&run) }
            }
            #expect(check(desk).status == 1, "\(index)")
            #expect(desk.runs == [["--dry-run"], ["--dry-run"], [], ["--dry-run"]], "\(index)")
        }
    }

    @Test func c8_noRescueFollowsAnAcceptedUnknownOption() {
        let desk = FakeDesk()
        desk.fault = .acceptsAnything
        #expect(numbers("FAILED", in: check(desk, fullscreen: true)) == [5])
        #expect(desk.runs.last == ["--no-such-option"])
    }

    /// Two windows at the same place, both minimized. Then the application shows one of them, still outside.
    @Test func c8_aMinimizedWindowAtTheSamePlaceDoesNotExcuseAnOpenOne() {
        let desk = FakeDesk()
        desk.change(2) { $0.frame.origin.x = 9000 }
        var other = desk.list![1]
        other.number = 3
        desk.list?.append(other)
        desk.notOpen = [2, 3]
        desk.beforeRun = { desk, arguments in if desk.runs.count == 1 { desk.notOpen = [2] } }
        #expect(check(desk).lines.contains { $0.contains("outside every display: Mail.") })
        #expect(!desk.runs.contains([]))
    }

    @Test func c8_stopsAfterARescueThatMovedAWindowOfTheOwner() {
        let desk = FakeDesk()
        desk.fault = .movesTheOwnersWindow
        #expect(check(desk).status == 1)
        #expect(desk.runs == [["--dry-run"], ["--dry-run"], []])
    }

    @Test func c7_outputThatDidNotArriveCompletelyProvesNothing() {
        let desk = FakeDesk()
        desk.changeRun = { run, arguments in if arguments.isEmpty { run.outputIsComplete = false } }
        let report = check(desk)
        #expect(numbers("not run", in: report).contains(7) && !numbers("passed", in: report).contains(7))
        #expect(report.lines.contains { $0.contains("did not arrive completely") })
        #expect(report.status == 2)
    }

    @Test func c4_theTimeLimitIsExact() {
        for (seconds, status) in [(10.0, Int32(0)), (10.01, 1)] {
            let desk = FakeDesk()
            desk.changeRun = { run, arguments in if arguments.isEmpty { run.seconds = seconds } }
            let report = check(desk)
            #expect(report.status == status, "\(report.lines)")
            #expect(numbers("FAILED", in: report) == (status == 0 ? [] : [4]))
        }
    }

    @Test func c3_aSmallWindowOfTheOwnerCountsToo() {
        let desk = FakeDesk()
        desk.change(1) { $0.frame.size = CGSize(width: 80, height: 300) }
        desk.fault = .dryRunMovesAnother
        #expect(numbers("FAILED", in: check(desk)) == [3])
    }

    @Test func c8_looksAgainBeforeEachRescue() {
        // The test windows that are open before each rescue.
        for (rescue, opened) in [(1, 6), (2, 8), (3, 10)] {
            let desk = FakeDesk()
            desk.afterOpening = { desk in
                if desk.everOpened == opened { desk.change(1) { $0.frame.origin.x = 4450 } }
            }
            let report = check(desk)
            #expect(desk.runs.filter(\.isEmpty).count == rescue - 1)
            #expect(report.lines.contains { $0.contains("out of reach: Notes.") })
            #expect(report.status == 2)
            #expect(desk.kinds.isEmpty)
        }
    }

    @Test func c8_stopsIfAnApplicationDoesNotAnswer() {
        for (name, shown) in [("Mail", "Mail"), ("Private title", "an unknown application")] {
            let desk = FakeDesk()
            desk.doesNotAnswer = name
            let report = check(desk)
            #expect(report.lines.first?.contains("a window of: \(shown).") == true, "\(report.lines)")
            #expect(report.status == 2)
            #expect(desk.everOpened == 0)
            #expect(desk.said.isEmpty)
            #expect(desk.runs == [["--dry-run"]])
        }
    }

    @Test func opensNothingIfTheFirstStatusIsUnexplained() {
        let desk = FakeDesk()
        desk.fault = .saysOneWithNothingLost
        let report = check(desk)
        #expect(numbers("FAILED", in: report) == [5])
        #expect(report.status == 1)
        #expect(desk.everOpened == 0)
        #expect(desk.runs == [["--dry-run"]])
    }

    @Test func c8_stopsBeforeARescueIfAnApplicationStopsAnswering() {
        for rescue in 1...3 {
            let desk = FakeDesk()
            var looks = 0
            desk.beforeRun = { desk, arguments in
                guard arguments == ["--dry-run"] else { return }
                looks += 1
                if looks == rescue + 1 { desk.doesNotAnswer = "Mail" }
            }
            let report = check(desk)
            #expect(desk.runs.filter(\.isEmpty).count == rescue - 1)
            #expect(report.lines.contains { $0.contains("a window of: Mail.") })
            #expect(report.status == 2, "\(report.lines)")
            #expect(desk.kinds.isEmpty)
        }
    }

    @Test func anApplicationThatStopsAnsweringDuringARescueIsNotAFailure() {
        let desk = FakeDesk()
        desk.beforeRun = { desk, arguments in desk.doesNotAnswer = arguments.isEmpty ? "Mail" : nil }
        let report = check(desk)
        #expect(report.status == 2, "\(report.lines)")
        #expect(desk.runs.count == 3)
    }

    @Test func findsTheApplicationsWithProblems() {
        let output = """
            The displays may have changed. Run the command again. ERR: 1005
            Moved one window to the main display:
              Notes: 1
            [Skipped: 3 minimized, 0 fullscreen, 12 hidden]
            MSG: 1104
            Could not move 12 windows:
              Notes: 12
            ERR: 1007
            2 applications did not answer (Mail, Music). ERR: 1009
            Could not move one application window (Safari (Beta)). Quit and reopen the application. ERR: 1011
            2 application windows (Preview) are still out of reach. Quit and reopen the application. ERR: 1012
            Could not move one application dialog or panel (Slack). ERR: 1013
            One application window (Xcode) is now out of reach. Run the command again. ERR: 1014
            """
        let run = Run(output: output, status: 1, seconds: 1)
        let answer = run.answer
        #expect(answer.problems.flatMap { $0.names(among: ["Mail", "Music"]) } == ["Mail", "Music", "Safari (Beta)", "Preview", "Slack", "Xcode"])
        #expect(answer.problems.map(\.windows) == [0, 1, 2, 1, 1])
        #expect(answer.rows.map(\.name) == ["Notes", "Notes"] && answer.rows.map(\.count) == [1, 12] && answer.areListsComplete)
        #expect(answer.mayDisplaysHaveChanged && answer.wereAllWindowsChecked && answer.didMacOSAnswer)
        #expect(["minimized", "fullscreen", "hidden"].map(run.count) == [3, 0, 12])
        let success = "No windows out of reach on the visible Spaces. [Skipped: 2 minimized, 0 fullscreen, 1 hidden] MSG: 1101"
        #expect(Run(output: success, status: 0, seconds: 1).count(before: "hidden") == 1)
        #expect(Run(output: success + " Private", status: 0, seconds: 1).count(before: "hidden") == nil)
        #expect(Run(output: "[Skipped: 2 minimized, 1 hidden]", status: 0, seconds: 1).count(before: "hidden") == nil)
    }

    private func answer(_ lines: String...) -> GatherAnswer { GatherAnswer(lines.joined(separator: "\n")) }

    /// An application can have any name, and its line can look like the number behind a list.
    @Test func anApplicationIsNeverTakenForANumber() {
        for (total, count, code) in [(1100, 1100, 1103), (1103, 1103, 1103), (1104, 1103, 1103)] {
            let rows = [("MSG", count)] + (total > count ? [("Notes", total - count)] : [])
            let found = GatherAnswer(
                (["Would move \(total) windows to the main display:"] + rows.map { "  \($0.0): \($0.1)" } + [Self.counts, "MSG: \(code)"])
                    .joined(separator: "\n"))
            #expect(found.rows.map(\.name) == rows.map(\.0) && found.areListsComplete)
        }
        #expect(answer("Could not move 1007 windows:", "  ERR: 1007", Self.counts, "ERR: 1007").rows.map(\.name) == ["ERR"])
    }

    private nonisolated static let counts = "[Skipped: 1 minimized, 0 fullscreen, 2 hidden]"

    @Test(arguments: [
        ["  Notes: 2", counts, "MSG: 1103"], ["  Notes: 4", counts, "MSG: 1103"], ["  Notes: 3", counts, "MSG: 1104"],
        ["  Notes: 3", counts], ["  Notes: 3"], [], ["  Notes: 3", "  Mail: 1", counts, "MSG: 1103"],
        ["  Notes: Private", counts, "MSG: 1103"], ["  Notes:3", counts, "MSG: 1103"], ["  Notes: 3", counts, " MSG: 1103"],
        ["  Notes: 0", "  Mail: 3", counts, "MSG: 1103"],
        // What was skipped is at another place or there twice, or the number is.
        ["  Notes: 3", "MSG: 1103", counts], [counts, "  Notes: 3", "MSG: 1103"],
        ["  Notes: 3", counts, counts, "MSG: 1103"], ["  Notes: 3", counts, "MSG: 1103", counts],
        ["  Notes: 3", counts, "MSG: 1103", "MSG: 1103"], ["  Notes: 3", "\(counts) MSG: 1101", "MSG: 1103"],
    ])
    func aListThatDoesNotAddUpIsNoticed(_ lines: [String]) {
        #expect(!GatherAnswer((["Would move 3 windows to the main display:"] + lines).joined(separator: "\n")).areListsComplete)
    }

    /// Zeros are left out. A line without a result says nothing about them.
    @Test func whatIsNotMentionedWasNotSkipped() {
        for line in [
            "Would move one window to the main display:\n  Notes: 1\nMSG: 1103", "No windows out of reach on the visible Spaces. MSG: 1101",
            "Every standard window is already on the largest visible display. MSG: 1102", "One application did not answer (Notes). ERR: 1009",
        ] {
            #expect(answer(line).areListsComplete && answer(line).skipped.map { [$0.minimized, $0.fullscreen, $0.hidden] } == [0, 0, 0], "\(line)")
            let denied = answer(line, Self.forbidden(1, first: "One application could not be checked."))
            #expect((denied.skipped == nil) == !line.contains("MSG: 1103"), "\(line)")
        }
        for line in [
            "", "Private", "macOS did not answer. Nothing was moved. ERR: 1004", "Would move one window to the main display:\n  Notes: 1",
            "No windows out of reach on the visible Spaces.", "No windows out of reach on the visible Spaces. MSG: 1102", Self.forbidden(2),
        ] { #expect(answer(line).skipped == nil, "\(line)") }
        #expect(!answer("Moved one window to the main display:", "  Notes: 1", "MSG: 1104", "Every standard window is already on the main display. MSG: 1102").areListsComplete)
    }

    private nonisolated static let path = "System Settings > Privacy & Security > System & App Protection Override"
    private nonisolated static let add = "Add Warp in \(path), then run the command again."
    private nonisolated static let clickOne = "In \(path), click ⓘ beside Warp, add the application and set it to Always. Then run the command again."
    private nonisolated static let clickMore = "In \(path), click ⓘ beside Warp, add the applications and set them to Always. Then run the command again."

    @Test func readsWhichApplicationsMustBeAllowed() {
        let lines = [
            "Moved one window to the main display:", "  Notes: 1", Self.counts, "MSG: 1104",
            "Warp needs permission to move the windows of these applications:", "  Mail (Beta)", "  Notes, Beta", Self.add, "ERR: 1001",
        ]
        let found = GatherAnswer(lines.joined(separator: "\n"))
        #expect(found.areListsComplete && found.rows.map(\.name) == ["Notes"] && found.skipped?.hidden == 2)
        #expect(found.problems.map(\.cause) == [.mayNotControl, .mayNotControl] && found.hasMissingPermission)
        #expect(found.problems.flatMap { $0.names(among: []) } == ["Mail (Beta)", "Notes, Beta"])
        let one = ["Warp needs permission to move the windows of this application:", "  Mail", Self.add, "ERR: 1001"]
        #expect(GatherAnswer(one.joined(separator: "\n")).areListsComplete && GatherAnswer(one.joined(separator: "\n")).skipped == nil)
        // The number ends the message.
        #expect(!GatherAnswer((one + [Self.counts]).joined(separator: "\n")).areListsComplete)
        // The terminal may already control others.
        for (terminal, name) in [("Warp", "Warp"), ("The application that runs this command", "the application that runs this command")] {
            let click = Self.clickOne.replacing("Warp", with: name)
            let lines = ["\(terminal) needs permission to move the windows of this application:", "  Mail", click, "ERR: 1001"]
            #expect(GatherAnswer(lines.joined(separator: "\n")).areListsComplete)
            #expect(!GatherAnswer(lines.joined(separator: "\n").replacing("beside", with: "beside my")).areListsComplete)
        }
    }

    @Test(arguments: [
        ["these applications:", "  Mail", add, "ERR: 1001"], ["these applications:", "  Mail", "  Notes", clickOne, "ERR: 1001"],
        ["these applications:", "  Mail", "  Notes", "ERR: 1001"], ["these applications:", "  Mail", "  Notes", add],
        ["this application:", "  Mail", "  Notes", add, "ERR: 1001"], ["this application:", add, "ERR: 1001"],
        ["this application:", "  Mail", add, "  Notes", "ERR: 1001"], ["this application:", "  Mail", add, add, "ERR: 1001"],
        ["this application:", "  Mail", add, "ERR: 1010"], ["this application:", "  Mail", clickMore, "ERR: 1001"],
        ["this application:", "  Mail", add.replacing("Warp", with: "Private"), "ERR: 1001"], ["this application:", "  Mail"], ["this application:"],
    ])
    func aListOfApplicationsThatIsNotWholeIsNoticed(_ lines: [String]) {
        #expect(!GatherAnswer("Warp needs permission to move the windows of " + lines.joined(separator: "\n")).areListsComplete)
    }

    @Test func aMissingPermissionWithoutNamesIsNoticed() {
        for terminal in ["Warp", "The application that runs this command"] {
            for list in ["System & App Protection Override", "Device Control and Data Access"] {
                let found = answer("Moved one window to the main display:", "  Notes: 1", "MSG: 1104", Self.generic(terminal, list))
                #expect(found.isPermissionMissing && found.hasMissingPermission && found.isOfARealRun)
            }
        }
        #expect(!answer(Self.generic("Warp", "Accessibility")).hasMissingPermission)
    }

    /// `gather-windows` never prints these together, or not at all.
    @Test func anAnswerThatContradictsItselfIsNoticed() {
        let (nothing, allThere) = ("No windows out of reach on the visible Spaces.", "Every standard window is already on the main display.")
        let list = "Would move one window to the main display:\n  Notes: 1\nMSG: 1103"
        let named = "Warp needs permission to move the windows of this application:\n  Mail\n\(Self.add)\nERR: 1001"
        let (one, generic) = (Self.forbidden(1, first: "One application could not be checked."), Self.generic("Warp", "Device Control and Data Access"))
        let zeros = "[Skipped: 0 minimized, 0 fullscreen, 0 hidden]"
        let noAnswer = "macOS did not answer. Nothing was moved. ERR: 1004"
        let silent = "One application did not answer (Notes). ERR: 1009"
        let log = "The log could not be written in /folder ERR: 1017"
        func lost(_ name: String) -> String { "One application window (\(name)) is now out of reach. Run the command again. ERR: 1014" }
        for lines in [
            ["\(nothing) MSG: 1101", list], [list, "\(nothing) MSG: 1101"], ["\(nothing) \(Self.counts) MSG: 1101", list],
            [list, "\(nothing) \(Self.counts) MSG: 1101"], ["\(nothing) MSG: 1101", "\(allThere) MSG: 1102"],
            ["\(nothing) MSG: 1101", "One application did not answer (Notes). ERR: 1009"], [one, "\(nothing) MSG: 1101"],
            [one, one], [named, one], [one, named], [named, named], [generic, one], [generic, generic], [named, generic],
            // A line that is not known, or that has too high a number.
            ["\(nothing) MSG: 1101", "Private"], [list, "Private"], ["\(nothing) MSG: 1101", "The defaults were used. ERR: 1018"],
            ["\(nothing) MSG: 1101", "1000000 application windows (Notes) are now out of reach. Run the command again. ERR: 1014"],
            // The same message twice, or "Nothing was moved" beside a window.
            [list, list], [list.replacing("Would move", with: "Moved").replacing("1103", with: "1104"), noAnswer], [noAnswer, noAnswer],
            [silent, silent], [lost("Notes"), lost("Notes")], [log, log],
            [zeros], ["\(nothing) \(zeros) MSG: 1101"], ["One application did not answer (Notes). ERR: 1009", zeros],
            [list.replacing("MSG", with: zeros + "\nMSG")], [], ["Private"], [Self.counts],
        ] {
            let found = GatherAnswer(lines.joined(separator: "\n"))
            #expect(!found.isOfADryRun && !found.isOfARealRun, "\(lines)")
        }
        for lines in [["\(nothing) MSG: 1101"], ["\(allThere) \(Self.counts) MSG: 1102"], [list], [list, one], [list, named], [generic], [noAnswer], [lost("Mail"), lost("Notes")], [list, log]] {
            #expect(GatherAnswer(lines.joined(separator: "\n")).isOfADryRun, "\(lines)")
        }
    }

    /// Whatever the problem is and whose window it is about. Only a missing log changes nothing.
    @Test func theStatusZeroFitsOnlyAnAnswerWithoutAProblem() {
        let moved = "Moved one window to the main display:\n  Ospark Test Windows: 1\nMSG: 1104"
        for (line, isPossible) in [
            ("Could not move one window:\n  Notes: 1\nERR: 1007", false), ("One application did not answer (Notes). ERR: 1009", false),
            ("The displays may have changed. Run the command again. ERR: 1005", false), (Self.generic("Warp", "Device Control and Data Access"), false),
            (Self.forbidden(1, first: "One application could not be checked."), false),
            ("The log of this run is not complete: /folder/a.log ERR: 1016", true),
        ] {
            for status in [0, 1] as [Int32] {
                #expect(Run(output: moved + "\n" + line, status: status, seconds: 1).isOfARealRun == (isPossible || status == 1), "\(line)")
            }
        }
    }

    /// Their sum must not be too large for the computer.
    @Test func hugeCountsAreNotRead() {
        let huge = "\(Int.max)"
        #expect(!answer(Self.forbidden(Int.max), Self.forbidden(Int.max)).areListsComplete)
        let lists = ["Moved \(huge) windows to the main display:", "  Notes: \(huge)", "MSG: 1104"]
        #expect(!GatherAnswer((lists + lists).joined(separator: "\n")).areListsComplete)
        let run = Run(output: "\(huge) application windows (Ospark Test Windows) are now out of reach. Run the command again. ERR: 1014\n"
            + "\(huge) application windows (Ospark Test Windows) may have moved. ERR: 1020", status: 1, seconds: 1)
        #expect(run.unfinishedTestWindows(["Ospark Test Windows"]) == 0 && !run.answer.isOfARealRun)
        #expect(answer("[Skipped: \(huge) minimized, 0 fullscreen, 0 hidden]").skipped == nil)
        #expect(answer("Moved 999999 windows to the main display:", "  Notes: 999999", "MSG: 1104").isOfARealRun)
    }

    @Test func onlyTheFirstListSaysWhatWasSkipped() {
        let first = ["Moved one window to the main display:", "  Notes: 1", Self.counts, "MSG: 1104"]
        #expect(GatherAnswer((first + ["Could not move one window:", "  Mail: 1", "ERR: 1007"]).joined(separator: "\n")).areListsComplete)
        #expect(!GatherAnswer((first + ["Could not move one window:", "  Mail: 1", Self.counts, "ERR: 1007"]).joined(separator: "\n")).areListsComplete)
        let without = first.filter { $0 != Self.counts } + ["Could not move one window:", "  Mail: 1"]
        #expect(GatherAnswer((without + ["ERR: 1007"]).joined(separator: "\n")).areListsComplete)
        #expect(!GatherAnswer((without + [Self.counts, "ERR: 1007"]).joined(separator: "\n")).areListsComplete)
    }

    @Test func namesWithCommasStayWhole() {
        func names(_ line: String, _ known: String...) -> [String] { answer(line).problems.flatMap { $0.names(among: Set(known)) } }
        #expect(names("One application did not answer (Notes, Beta). ERR: 1009", "Notes", "Beta") == ["Notes, Beta"])
        let two = "2 applications did not answer (Mail, Notes, Beta). ERR: 1009"
        #expect(names(two, "Mail", "Notes, Beta", "Notes") == ["Mail", "Notes, Beta"])
        // Not all are known, or there are two ways to read it.
        #expect(names(two, "Mail", "Notes") == ["Mail, Notes, Beta"])
        #expect(names(two, "Mail", "Notes, Beta", "Mail, Notes", "Beta").count == 2)
        #expect(names("2 applications did not answer (A, B, C). ERR: 1009", "A", "B, C", "A, B", "C") == ["A, B, C"])
        // Two running applications with one name.
        #expect(names("2 applications did not answer (Mail). ERR: 1009", "Mail") == ["Mail"])
    }

    /// Only the line for several applications is a list, and there is one line for all of them.
    @Test func readsWhichWindowsMayStillBeInvisible() {
        let center = "in the Dock, then choose Window > Center in the menu bar. ERR: 1021"
        for name in ["Notes", "Notes, Beta", "Mail (Beta)", "A) may still be invisible. Click B", "C++ [x] $1 \\1", "each application"] {
            for (count, start) in [(1, "One application window"), (2, "2 application windows")] {
                let found = answer("\(start) (\(name)) may still be invisible. Click \(name) \(center)")
                #expect(found.problems.map(\.cause) == [.wrongPosition] && found.problems.map(\.windows) == [count] && found.areListsComplete, "\(name)")
                #expect(found.problems.flatMap { $0.names(among: ["Notes", "Beta"]) } == [name])
            }
        }
        let several = "3 application windows (Mail (Beta), Notes, Beta) may still be invisible. Click each application \(center)"
        #expect(answer(several).problems.flatMap { $0.names(among: ["Mail (Beta)", "Notes, Beta"]) } == ["Mail (Beta)", "Notes, Beta"])
        #expect(answer(several).problems.map(\.windows) == [3] && answer(several).areListsComplete)
        #expect(!answer(several, "One application window (Slack) may still be invisible. Click Slack \(center)").areListsComplete)
        for line in [
            "One application window (Notes) may still be invisible. Click Mail \(center)",
            "One application window (Mail, Notes) may still be invisible. Click each application \(center)",
            "2 application windows (Notes) may still be invisible. Click each application \(center)",
        ] { #expect(answer(line).problems.isEmpty && !answer(line).areListsComplete, "\(line)") }
    }

    @Test(arguments: [
        "One application did not answer (Notes). MSG: 1104", "One application did not answer (Notes). ERR: 1010",
        "One application did not answer (Notes).", "One application did not answer (Notes). ERR: 1009 Private",
        "1 applications did not answer (Notes). ERR: 1009", "2 application windows (Notes) is now out of reach. Run the command again. ERR: 1014",
        "Could not move one application dialog or panel (Notes). ERR: 1011",
    ])
    func aLineWithAnotherNumberIsNoProblem(_ line: String) { #expect(answer(line).problems.isEmpty) }

    @Test func aPermissionIsNoTimeout() {
        for (text, count) in [(Self.forbidden(2), 2), (Self.forbidden(1), 1), (Self.forbidden(1, first: "One application could not be checked."), 1)] {
            #expect(answer(text).forbiddenApplications == count && answer(text).areListsComplete && answer(text).problems.isEmpty)
            let lines = text.split(separator: "\n").map(String.init)
            for part in [[lines[0]], [lines[0], lines[1]], [lines[0], lines[2]], [lines[2]], [lines[0], lines[1], "ERR: 1001"]] {
                let found = answer(part.joined(separator: "\n"))
                #expect(!found.areListsComplete && found.forbiddenApplications == 0, "\(part)")
            }
        }
    }

    @Test func anApplicationNamedLikeAMessageSaysNothing() {
        let found = answer(
            "Moved 3 windows to the main display:", "  The displays may have changed. Run the command again. ERR: 1005: 1",
            "  Some windows could not be checked: 1", "  One application did not answer (Notes). ERR: 1009: 1", "MSG: 1104")
        #expect(!found.mayDisplaysHaveChanged && found.wereAllWindowsChecked && found.problems.isEmpty && found.rows.count == 3)
    }

    @Test func onlyTheRealFormsOfTheCountsCount() {
        let counts = "[Skipped: 2 minimized, 0 fullscreen, 1 hidden]"
        for line in [counts, "Every standard window is already on the main display. \(counts) MSG: 1102"] { #expect(answer(line).skipped?.hidden == 1) }
        for line in [
            "\(counts) MSG: 1101", "Every standard window is already on the main display. \(counts) MSG: 1101",
            "No windows out of reach on the visible Spaces. \(counts)", "Private \(counts)",
        ] { #expect(answer(line).skipped == nil) }
    }

    /// Although only the numbers are wrong, nothing may be moved after that.
    @Test func c8_noRescueFollowsAListThatDoesNotAddUp() {
        let desk = FakeDesk()
        desk.changeRun = { run, arguments in
            if arguments == ["--dry-run"] { run.output = run.output.replacing("Would move 2 windows", with: "Would move 3 windows") }
        }
        let report = check(desk)
        #expect(report.status == 1 && report.lines.contains { $0.contains("does not add up") }, "\(report.lines)")
        #expect(desk.runs.count { $0.isEmpty } == 1)
    }

    @Test func c8_noRescueWhileAnotherApplicationHasTheNameOfOurs() {
        let desk = FakeDesk()
        desk.list?.append(
            Window(
                number: 9, pid: 9, application: TestAppKind.windows.name, isTest: false, isOnScreen: true,
                frame: CGRect(x: 4480, y: 300, width: 90, height: 40)))
        let report = check(desk)
        #expect(report.status == 2 && desk.runs.isEmpty && report.lines[0].contains("did not start is running (process 9)"), "\(report.lines)")
    }

    /// A list of windows that it has moved is none of what it would move.
    @Test func c8_aDryRunMustSayWouldMove() {
        let desk = FakeDesk()
        desk.changeRun = { run, arguments in
            guard arguments == ["--dry-run"] else { return }
            run.output = run.output.replacing("Would move", with: "Moved").replacing("MSG: 1103", with: "MSG: 1104")
        }
        let report = check(desk)
        #expect(report.status == 1 && desk.runs.count { $0.isEmpty } == 1, "\(report.lines)")
    }

    /// The windows are back, but this list is about what a run would do.
    @Test func c8_aRealRunMustSayMoved() {
        let desk = FakeDesk()
        desk.changeRun = { run, arguments in
            guard arguments.isEmpty else { return }
            run.output = run.output.replacing("Moved", with: "Would move").replacing("MSG: 1104", with: "MSG: 1103")
        }
        #expect(check(desk).status == 1)
    }

    @Test func stopsIfTheDisplaysChange() {
        for change in 1...7 {
            let desk = FakeDesk()
            desk.beforeRun = { desk, _ in
                guard desk.runs.count == change - 1 else { return }
                desk.screens.removeLast()
                desk.change(1) { $0.frame.origin.x -= 50 }
            }
            let report = check(desk)
            #expect(report.lines.contains("The displays changed, so the check ended early."))
            #expect(report.status == 2, "\(report.lines)")
            #expect(desk.runs.count == change)
            #expect(desk.kinds.isEmpty)
        }
    }

    @Test(arguments: WindowManager.allCases) func c8_stopsIfAWindowManagerStarts(_ manager: WindowManager) {
        let desk = FakeDesk()
        desk.beforeRun = { desk, _ in if desk.everOpened > 6 { desk.windowManagers = [manager] } }
        let report = check(desk)
        #expect(report.status == 2)
        #expect(numbers("not run", in: report) == Set(1...7))
        #expect(desk.runs.filter(\.isEmpty).count == 1)
        #expect(desk.kinds.isEmpty)
    }

    // MARK: Cases that cannot be set up

    @Test func aTestWindowThatDoesNotOpen() {
        for kind in [TestWindow.normal, .minimized, .hidden, .frozen, .fullscreen] {
            let desk = FakeDesk()
            desk.cannotOpen = kind
            let report = check(desk, fullscreen: true)
            #expect(report.status == 2, "\(kind)")
            #expect(report.lines.contains("The \(kind.rawValue) test window did not open."))
            #expect(desk.kinds.isEmpty)
        }
    }

    /// Back in reach, or with a strip of 20 points in view.
    @Test(arguments: [4000.0, 4480]) func whatMacOSDoesNotLeaveOutsideIsNotTried(x: Double) {
        for fault in [nil, Fault.rescuesSkippedWindowsThatAreOutside] {
            let desk = FakeDesk()
            desk.macOSPullsBackTo = x
            desk.fault = fault
            let report = check(desk)
            #expect(numbers("not run", in: report) == [1, 6], "\(report.lines)")
            #expect(numbers("passed", in: report) == [2, 3, 4, 5, 7])
            #expect(report.status == 2)
        }
    }

    @Test func aFrozenApplicationThatRecoversProvesNothing() {
        let desk = FakeDesk()
        desk.frozenRecovers = true
        let report = check(desk)
        #expect(numbers("not run", in: report) == [4])
        #expect(report.status == 2)
    }

    // MARK: Settings, story S1.08

    @Test func settings_c3_theCheckUsesThem() throws {
        let standard = FakeDesk()
        #expect(!check(standard, fullscreen: true).lines.contains("Changed settings:"))
        #expect(standard.limits == [.seconds(10)])
        #expect(Set(standard.waits) == [.milliseconds(500), .milliseconds(100), .milliseconds(1500)])

        let desk = FakeDesk()
        let settings = try Settings(json: Data("""
            { "check.rescueTime": 12.5, "check.pauseAfterRescue": 0.6, "check.pauseBetweenWindowLists": 0.2,
              "check.fullscreenCloses": 3 }
            """.utf8))
        let report = check(desk, fullscreen: true, settings: settings)
        #expect(report.status == 0 && desk.limits == [.milliseconds(12_500)])
        #expect(Set(desk.waits) == [.milliseconds(600), .milliseconds(200), .seconds(3)])
        #expect(report.lines[3].contains("of 12.5 s at most"))
        #expect(report.lines.suffix(5) == [
            "Changed settings:", "  check.rescueTime: 12.5 s, default 10 s", "  check.fullscreenCloses: 3 s, default 1.5 s",
            "  check.pauseAfterRescue: 0.6 s, default 0.5 s", "  check.pauseBetweenWindowLists: 0.2 s, default 0.1 s",
        ])
    }

    /// A short time can be the reason why an application did not answer.
    @Test func settings_c8_namesThemEvenIfNothingWasOpened() throws {
        let desk = FakeDesk()
        desk.doesNotAnswer = "Notes"
        let report = check(desk, settings: try Settings(json: Data(#"{ "rescue.request": 0.1 }"#.utf8)))
        #expect(report.status == 2 && desk.everOpened == 0)
        #expect(report.lines.suffix(3) == [
            "No test window was opened and nothing was moved.", "Changed settings:", "  rescue.request: 0.1 s, default 1 s",
        ])
    }

    @Test(arguments: [("{}", 2), (#"{ "check.windowCloses": 4 }"#, 4)])
    func settings_c3_waitsForAClosedWindow(_ json: String, _ seconds: Int) throws {
        let desk = FakeDesk()
        desk.neverForgetsClosedWindows = true
        let report = check(desk, settings: try Settings(json: Data(json.utf8)))
        #expect(report.lines.contains("macOS still lists a test window that was closed."))
        #expect(desk.waits.filter { $0 == .milliseconds(100) }.reduce(.zero, +) == .seconds(seconds))
    }

    // MARK: What is out of reach

    @Test func outOfReach() {
        let screens = [FakeDesk.main, FakeDesk.right]
        func isLost(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Bool {
            screens.areOutOfReach(CGRect(x: x, y: y, width: width, height: height))
        }
        #expect(!isLost(4400, 100, 400, 300))
        #expect(isLost(4401, 100, 400, 300))
        #expect(isLost(100, -270, 400, 399))
        #expect(!isLost(100, -270, 400, 400))
        #expect(!isLost(4440, 100, 60, 300))
        #expect(isLost(4441, 100, 60, 300))
        // 99 points on each of two displays are not enough.
        #expect(isLost(2901, 100, 198, 300))
        #expect(isLost(6000, 100, 400, 300))
    }

    @Test func theParkingDisplayIsTheSameAsInTheRescueCommand() {
        #expect(Screen.parkingVendor == ParkingDisplay.vendor)
        #expect(Screen.parkingProduct == ParkingDisplay.product)
        let parking = Screen(
            frame: CGRect(x: 0, y: 0, width: 900, height: 900), usable: CGRect(x: 0, y: 0, width: 900, height: 900),
            isMain: false, vendor: Screen.parkingVendor, product: Screen.parkingProduct)
        #expect([parking].areOutOfReach(CGRect(x: 100, y: 100, width: 300, height: 300)))
    }

    /// Each run of `parktest` gives its display another one.
    @Test(arguments: [20311, 1, 0x7FFF_FFFF] as [UInt32]) func theSerialNumberOfTheParkingDisplayDoesNotMatter(_ serial: UInt32) {
        let state = ConnectedDisplay.State(frame: .zero, pixels: .zero, refreshRate: 60, isMirror: false)
        let display = ConnectedDisplay(
            id: 9, key: "9", name: "Any", vendor: ParkingDisplay.vendor, product: ParkingDisplay.product, serial: serial, isMain: false,
            state: state)
        #expect(Screen.isParking(vendor: display.vendor, product: display.product))
    }

    /// The two programs share no code on purpose, so a changed wording would go unnoticed.
    @Test func theWordingThatTheCheckLooksForIsWhatGatherWindowsSays() throws {
        let project = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        func text(_ path: String) throws -> String {
            try String(contentsOf: project.appending(path: "Sources/\(path).swift"), encoding: .utf8)
        }
        let wordings = [
            ("OmniSpaceParkCore/ParkingMessages", "CheckCore/ManyCheck", ["Adding the parking display", "Hiding ", "Checking that the windows stay"]),
            ("OmniSpaceParkCore/ParkingReport", "CheckCore/ManyCheck", ["1. ", "2. ", "3. ", "Parking display: ", "On the way back", ": yes"]),
        ]
        for (tool, check, texts) in wordings {
            let (said, looked) = (try text(tool), try text(check))
            for wording in texts { #expect(said.contains(wording) && looked.contains(wording), "\(wording)") }
        }
    }
}
