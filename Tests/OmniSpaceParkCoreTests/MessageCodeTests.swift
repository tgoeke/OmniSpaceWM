import Foundation
import OmniSpaceParkSettings
import TestAppCore
import Testing

@testable import OmniSpaceParkCore

@Suite struct MessageCodeTests {
    /// People look them up, so an old number must never mean something else.
    @Test func noNumberChanges() {
        #expect(MessageCode.allCases.map { "\($0.rawValue) \($0)" } == [
            "1001 noPermission", "1002 windowManagerIsRunning", "1003 noDisplay", "1004 noAnswerFromMacOS", "1005 displaysChanged",
            "1006 notFullyVisible", "1007 notMoved", "1008 notFinished", "1009 noAnswer", "1010 mayNotControl", "1011 notReported",
            "1012 stillOutOfReach", "1013 dialog", "1014 nowOutOfReach", "1015 notChecked", "1016 logIsNotComplete", "1017 noLog",
            "1018 settingsMistakes", "1019 badArguments", "1020 mayHaveMoved", "1021 wrongPosition",
            "1022 missionControlIsOpen",
            "1101 nothingLost", "1102 allAreThere", "1103 wouldMove", "1104 moved", "1105 mayBeInvisible",
            "2001 lastTestNotFinished", "2002 anotherParktest", "2003 noLock", "2004 managerIsRunning", "2005 correctSettings",
            "2006 noGatherWindows", "2007 noParkingDisplay", "2008 noWindowNumbers", "2009 noTestApp", "2010 testAppIsRunning",
            "2011 positionNotDeleted", "2012 appNotOpen", "2013 appNotClear", "2014 appHasCopies", "2015 noWindowInView",
            "2016 noTerminal", "2017 nothingToHide", "2018 parkingDisplayExists", "2019 noResolution", "2020 noMacStart",
            "2021 notSaved", "2022 slept", "2023 unsteadyAfterSleep", "2024 displaysRearranged", "2025 displayMovedDuringInput",
            "2026 putBackFailed", "2027 displaysChangedInTest", "2028 displaysUnsteady", "2029 displaysNotListed",
            "2030 notCreated", "2031 notShown", "2032 wrongNumbers", "2033 notPlaced", "2034 mirrored", "2035 parkingDisplayLost",
            "2036 testWindowNotOpened", "2037 applicationSilent", "2038 appWindowNotOpened", "2039 windowClosedInTest",
            "2040 notHidden", "2041 didNotQuit", "2042 didNotReopen", "2043 displayNotAsBefore", "2044 displayGone",
            "2045 displayAdded", "2046 displaysNotCompared", "2047 parkingDisplayLeft", "2048 notReturned",
            "2049 notReturnedByRestore", "2050 notReturnedHidden", "2051 notReturnedElsewhere", "2052 movedByOwner",
            "2053 windowClosed", "2054 windowChanged", "2055 testWindowNotReturned", "2056 wrongName", "2057 testAppStillRuns",
            "2058 notMeasured", "2059 changedAtTheEnd", "2060 restoreUnsteady", "2061 managerOpened", "2062 savedByAnother",
            "2063 savedNotDeleted", "2064 savedNotUpdated", "2065 testWindowOpen", "2066 savedUnusable",
            "2067 savedByOtherVersion", "2068 savedDamaged", "2069 savedBeforeRestart", "2070 notSetAside", "2071 earlierUsable",
            "2072 earlierUnusable", "2073 earlierGone", "2074 earlierUnknown", "2075 parkingDisplayLate", "2076 othersMoved", "2101 hiddenAndReturned", "2102 returned",
            "2103 nothingToRestore", "2104 stoppedEarly", "2105 leftInView", "2106 displayIsBack", "2107 gatherHint",
            "2108 fought", "2109 reopened", "2110 notHiddenKinds", "2111 alreadyOutOfReach",
        ])
    }

    /// The page has every code once, with the text that the command prints.
    @Test func thePageExplainsEveryCode() throws {
        let project = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let page = try String(contentsOf: project.appending(path: "docs/message-codes.md"), encoding: .utf8)
        let rows = page.split(separator: "\n").filter { $0.contains(/^\| *[0-9]/) }.map { row in
            row.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        #expect(rows.allSatisfy { $0.count == 4 && !$0.contains("") })
        #expect(rows.map(\.first) == MessageCode.allCases.map { String($0.rawValue) })
        #expect(try rows.map { "\($0[1]) \($0[0])" } == (examples() + parktestExamples()).map { text, code in "`\(text)` \(code)" })
    }

    /// Every message for one window of Notes, as the command prints it, with its code.
    private func examples() throws -> [(String, String)] {
        let notes = [Application(pid: 1, name: "Notes", bundleID: "notes", isHidden: false, isBackground: false)]
        func lines(_ arguments: [String] = [], _ change: (inout Findings) -> Void) throws -> [String] {
            var findings = Findings()
            (findings.minimized, findings.inHiddenApplications) = (2, 1)
            findings.terminal = "Terminal"
            change(&findings)
            let report = Report(findings, options: try GatherOptions(arguments), targetIsMain: true)
            // The status follows from the messages.
            #expect(report.status == (report.text.contains("ERR: ") ? 1 : 0), "\(report.text)")
            return report.lines
        }
        let printed = try [
            Report.noPermission(terminal: "Terminal", canNameApplications: true).lines, Report.areRunning([.omniSpaceWM]).lines,
            Report.noDisplay.lines,
            [Messages.noAnswerFromMacOS], lines { $0.displaysChanged = true }, lines { $0[.misfit] = notes },
            lines { $0[.stuck] = notes }, lines { $0[.unconfirmed] = notes }, lines { $0.unchecked = notes },
            lines { ($0.unchecked, $0.forbidden) = (notes, Set(notes)) }, lines { $0[.notReported] = notes },
            lines { $0[.maybeSheet] = notes }, lines { $0[.dialog] = notes },
            lines { $0[.nowLost] = notes }, lines { $0.hasWindowList = false },
            [Messages.log("The log of this run is not complete: …")],
            [Messages.log("The log could not be written in …")], [Messages.defaultsWereUsed],
            [Messages.badArguments("gather-windows", "Unknown option --dryrun.")], lines { $0[.mayHaveMoved] = notes },
            lines { $0[.wrongPosition] = notes }, Report.missionControlIsOpen.lines,
            lines { _ in }, lines(["--all"]) { _ in }, lines(["--dry-run"]) { $0[.toMove] = notes }, lines { $0[.moved] = notes },
            lines(["--dry-run"]) { $0.misplaced = notes },
        ]
        return printed.map { lines in
            let codes = lines.flatMap { $0.matches(of: /(?:ERR: 10|MSG: 11)[0-9]{2}$/) }.map { String($0.output.suffix(4)) }
            return (lines[0].replacing(#/ (?:ERR|MSG): [0-9]+$/#, with: ""), codes.joined(separator: " and "))
        }
    }

    private func parktestExamples() -> [(String, String)] {
        let (notes, display) = (["Notes"], "LG Ultra HD")
        let (fighter, reopener) = (TestAppKind.fighter.name, TestAppKind.reopener.name)
        let stops: [Stop] = [
            .notSaved, .slept, .unsteadyAfterSleep(waited: .seconds(120)), .displaysMoved, .displaysMovedDuringInput, .putBackFailed,
            .displaysChanged, .displaysUnsteady, .displaysNotListed, .notCreated, .neverAppeared, .wrongNumbers, .notPlaced, .mirrored,
            .parkingDisplayChanged, .windowNotOpened(display: display), .noAnswer(application: "Notes"),
            .appNotOpened(application: fighter), .windowClosed(application: fighter), .notHidden(application: reopener),
            .didNotQuit(application: reopener), .didNotReopen(application: reopener),
        ]
        let before = [
            Messages.lastTestNotFinished, Messages.anotherParktest, Messages.noLock, Messages.quitFirst(.omniSpaceWM),
            Messages.correctSettings, Messages.noGatherWindows, Messages.noParkingDisplay, Messages.noWindowNumbers,
            Messages.noTestApp(fighter), Messages.testAppIsRunning(fighter), Messages.positionNotDeleted(reopener, "…"),
            Messages.appNotOpen("Notes"), Messages.appNotClear("Notes", ["com.example.one", "com.example.two"]),
            Messages.appHasCopies("Notes", 2), Messages.noWindowInView("Notes"), Messages.noTerminal, Messages.nothingToHide,
            Messages.parkingDisplayExists(ParkingDisplay.name), Messages.noResolution(display), Messages.noMacStart,
        ]
        let left = [
            Messages.displayNotAsBefore(display), Messages.displayGone(display), Messages.displayAdded(display),
            Messages.displaysNotCompared([display]), Messages.parkingDisplayLeft, Messages.notReturned(notes),
            Messages.notReturnedByRestore(notes), Messages.notReturnedHidden(notes, isAgain: false),
            Messages.notReturnedElsewhere(notes, isAgain: false), Messages.movedByOwner(notes), Messages.windowClosed(notes),
            Messages.windowChanged(notes, isOwn: false), Messages.testWindowNotReturned(1), Messages.wrongName(display),
            Messages.testAppStillRuns(fighter), Messages.notMeasured, Messages.changedAtTheEnd(isAgain: false), Messages.restoreUnsteady,
            Messages.managerOpened(.omniWM), Messages.savedByAnother("…").text, Messages.savedNotDeleted("…").text,
            Messages.savedNotUpdated, Messages.testWindowOpen("parktest"), Messages.savedUnusable("it is not an ordinary file", "…"),
            Messages.savedByOtherVersion(1, "…").text, Messages.savedDamaged, Messages.savedBeforeRestart, Messages.notSetAside("…"),
            Messages.earlierUsable("…", name: "parktest-positions.json"), Messages.earlierUnusable("…"), Messages.earlierGone,
            Messages.earlierUnknown("macOS gave error 5", "…"), Messages.parkingDisplayLate,
            Messages.othersMoved(["Google Chrome", "Google Chrome", "Notes"]),
        ]
        let others = [
            Messages.hiddenAndReturned(4).line, Messages.returned(4), Messages.nothingToRestore, Messages.stopped(.requested).text,
            Messages.leftInView(["Finder"]), Messages.displayIsBack(display, hasMoved: true, wasPutBack: true, after: Messages.hiddenAndReturned(4)), Messages.gatherHint,
            Messages.fought(10, on: display).line, Messages.reopened(on: display).line, Messages.notHiddenKinds(notes),
            Messages.alreadyOutOfReach(notes),
        ]
        return (before + stops.map { Messages.stopped($0).text } + left + others).map { line in
            let code = line.firstMatch(of: /(?:ERR: 20|MSG: 21)[0-9]{2}$/).map { String($0.output.suffix(4)) } ?? ""
            return (line.replacing(#/ (?:ERR|MSG): [0-9]+$/#, with: ""), code)
        }
    }

    /// The form that the owner chose. The usage does not follow.
    @Test func aMistakeInTheOptionsIsOneLine() {
        #expect(Messages.badArguments("gather-windows", "Unknown option --nonsense.")
            == "Unknown option --nonsense. Run \"gather-windows --help\". ERR: 1019")
        #expect(Messages.badArguments("parktest", "Unknown command own.") == "Unknown command own. Run \"parktest --help\". ERR: 1019")
    }

    /// The texts of `parktest` that the owner chose.
    @Test func whatParktestSaysAboutWindows() {
        #expect(Messages.hiddenAndReturned(4).line == "4 windows were hidden and returned. The displays are as before. MSG: 2101")
        #expect(Messages.hiddenAndReturned(1).line == "One window was hidden and returned. The displays are as before. MSG: 2101")
        #expect(Messages.returned(4) == "4 windows returned. MSG: 2102")
        #expect(Messages.notReturnedByRestore(["Notes"])
            == "One application window did not return (Notes). Wait until the application responds, then run \"parktest restore\" again. ERR: 2049")
        #expect(Messages.notReturnedByRestore(["Notes", "Notes"])
            == "2 application windows did not return (Notes). Wait until the application responds, then run \"parktest restore\" again. ERR: 2049")
        #expect(Messages.notReturnedByRestore(["Notes", "Mail"])
            == "2 application windows did not return (Mail, Notes). Wait until the applications respond, then run \"parktest restore\" again. ERR: 2049")
        #expect(Messages.notReturned(["Notes", "Mail"]) == "2 application windows did not return (Mail, Notes). "
            + "Run \"parktest restore\", then \"gather-windows\" if they are still missing. ERR: 2048")
        #expect(Messages.movedByOwner(["Notes", "Mail"])
            == "You may have moved 2 application windows (Mail, Notes). Run \"parktest restore\" to return them. ERR: 2052")
    }

    @Test func whatParktestSaysAboutWindowsOfOthers() {
        #expect(Messages.othersMoved(["Google Chrome", "Watchback", "Google Chrome"]) == "Windows of 2 other applications moved during the test "
            + "(Google Chrome, Watchback). Check where they are now. ERR: 2076")
        #expect(Messages.othersMoved(["Google Chrome", "Google Chrome"])
            == "Windows of another application moved during the test (Google Chrome). Check where they are now. ERR: 2076")
        #expect(Messages.othersMoved(["Google Chrome"])
            == "A window of another application moved during the test (Google Chrome). Check where it is now. ERR: 2076")
    }

    /// Two running applications can have one name.
    @Test func countsApplicationsByProcess() {
        func notes(_ pid: Int32) -> Application { Application(pid: pid, name: "Notes", bundleID: "notes", isHidden: false, isBackground: false) }
        var findings = Findings()
        findings.unchecked = [notes(1), notes(2), notes(2)]
        func first() -> String { Report(findings, options: GatherOptions(), targetIsMain: true).lines[0] }
        #expect(first() == "2 applications did not answer (Notes). ERR: 1009")
        findings.forbidden = [notes(1), notes(2)]
        #expect(first() == "No windows out of reach were found, but 2 applications could not be checked.")
        findings.unchecked = [notes(1), notes(1)]
        #expect(first() == "No windows out of reach were found, but one application could not be checked.")
    }

    /// The texts that the owner chose, for several windows too.
    @Test func theTextsForOneAndForSeveral() {
        let notes = Application(pid: 1, name: "Notes", bundleID: nil, isHidden: false, isBackground: false)
        let mail = Application(pid: 2, name: "Mail", bundleID: nil, isHidden: false, isBackground: false)
        func text(_ applications: [Application]) -> [String] {
            var findings = Findings()
            (findings[.moved], findings[.misfit], findings[.stuck], findings[.unconfirmed]) = (applications, applications, applications, applications)
            findings.unchecked = Array(Set(applications)) + [mail].filter { _ in applications.count > 1 }
            (findings[.notReported], findings[.maybeSheet]) = (applications, applications)
            (findings[.dialog], findings[.nowLost]) = (applications, applications)
            (findings.misplaced, findings.wereMisplaced, findings[.wrongPosition]) = (applications, applications, applications)
            (findings.minimized, findings.inHiddenApplications) = (2, 1)
            return Report(findings, options: GatherOptions(), targetIsMain: true).lines
        }
        #expect(text([notes]) == [
            "Moved one window to the main display:", "  Notes: 1", "[Skipped: 2 minimized, 0 fullscreen, 1 hidden]", "MSG: 1104",
            "Moved one window, but it's not fully visible or has the wrong size:", "  Notes: 1", "ERR: 1006",
            "Could not move one window:", "  Notes: 1", "ERR: 1007",
            "One window may not have moved in time. Run this again:", "  Notes: 1", "ERR: 1008",
            "One application did not answer (Notes). ERR: 1009",
            "One application window (Notes) may have been invisible. MSG: 1105",
            "One application window (Notes) may be invisible. MSG: 1105",
            "One application window (Notes) may still be invisible. "
                + "Click Notes in the Dock, then choose Window > Center in the menu bar. ERR: 1021",
            "Could not move one application window (Notes). Quit and reopen the application. ERR: 1011",
            "One application window (Notes) is still out of reach. Quit and reopen the application. ERR: 1012",
            "Could not move one application dialog or panel (Notes). ERR: 1013",
            "One application window (Notes) is now out of reach. Run the command again. ERR: 1014",
        ])
        #expect(text([notes, notes]) == [
            "Moved 2 windows to the main display:", "  Notes: 2", "[Skipped: 2 minimized, 0 fullscreen, 1 hidden]", "MSG: 1104",
            "Moved 2 windows, but they're not fully visible or have the wrong size:", "  Notes: 2", "ERR: 1006",
            "Could not move 2 windows:", "  Notes: 2", "ERR: 1007",
            "2 windows may not have moved in time. Run this again:", "  Notes: 2", "ERR: 1008",
            "2 applications did not answer (Mail, Notes). ERR: 1009",
            "2 application windows (Notes) may have been invisible. MSG: 1105",
            "2 application windows (Notes) may be invisible. MSG: 1105",
            "2 application windows (Notes) may still be invisible. "
                + "Click Notes in the Dock, then choose Window > Center in the menu bar. ERR: 1021",
            "Could not move 2 application windows (Notes). Quit and reopen the application. ERR: 1011",
            "2 application windows (Notes) are still out of reach. Quit and reopen the application. ERR: 1012",
            "Could not move 2 application dialogs or panels (Notes). ERR: 1013",
            "2 application windows (Notes) are now out of reach. Run the command again. ERR: 1014",
        ])
        #expect(Messages.wrongPosition(of: [notes, mail]) == "2 application windows (Mail, Notes) may still be invisible. "
            + "Click each application in the Dock, then choose Window > Center in the menu bar. ERR: 1021")
        // Quitting would lose the places that parktest saved.
        #expect(Messages.notReported(1, of: "Notes", mayBeSaved: true)
            == "Could not move one application window (Notes). Run \"parktest restore\" first. ERR: 1011")
        #expect(Messages.stillOutOfReach(2, of: "Notes", mayBeSaved: true)
            == "2 application windows (Notes) are still out of reach. Run \"parktest restore\" first. ERR: 1012")
        var nothing = Findings()
        (nothing.minimized, nothing.inHiddenApplications) = (2, 1)
        #expect(Report(nothing, options: GatherOptions(), targetIsMain: true).text
            == "No windows out of reach on the visible Spaces. [Skipped: 2 minimized, 0 fullscreen, 1 hidden] MSG: 1101")
    }
}
