import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

@Suite struct MessageCodeTests {
    /// People look them up, so an old number must never mean something else.
    @Test func noNumberChanges() {
        #expect(MessageCode.allCases.map { "\($0.rawValue) \($0)" } == [
            "1001 noPermission", "1002 windowManagerIsRunning", "1003 noDisplay", "1004 noAnswerFromMacOS", "1005 displaysChanged",
            "1006 notFullyVisible", "1007 notMoved", "1008 notFinished", "1009 noAnswer", "1010 mayNotControl", "1011 notReported",
            "1012 stillOutOfReach", "1013 dialog", "1014 nowOutOfReach", "1015 notChecked", "1016 logIsNotComplete", "1017 noLog",
            "1018 settingsMistakes", "1019 badArguments", "1101 nothingLost", "1102 allAreThere", "1103 wouldMove", "1104 moved",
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
        #expect(try rows.map { "\($0[1]) \($0[0])" } == examples().map { text, code in "`\(text)` \(code)" })
    }

    /// Every message for one window of Notes, as the command prints it, with its code.
    private func examples() throws -> [(String, String)] {
        let notes = [Application(pid: 1, name: "Notes", bundleID: nil, isHidden: false, isBackground: false)]
        func lines(_ arguments: [String] = [], _ change: (inout Findings) -> Void) throws -> [String] {
            var findings = Findings()
            (findings.minimized, findings.inHiddenApplications) = (2, 1)
            findings.terminal = "Terminal"
            change(&findings)
            return Report(findings, options: try GatherOptions(arguments), targetIsMain: true).lines
        }
        let printed = try [
            Report.noPermission(terminal: "Terminal").lines, Report.areRunning([.omniSpaceWM]).lines, Report.noDisplay.lines,
            [Messages.noAnswerFromMacOS], lines { $0.displaysChanged = true }, lines { $0.misfit = notes },
            lines { $0.stuck = notes }, lines { $0.unconfirmed = notes }, lines { $0.unchecked = notes },
            lines { ($0.unchecked, $0.forbidden) = (notes, Set(notes)) }, lines { $0.leftBehind.unreported = notes },
            lines { $0.leftBehind.maybeSheets = notes }, lines { $0.leftBehind.dialogs = notes },
            lines { $0.leftBehind.lostMeanwhile = notes }, lines { $0.hasWindowList = false },
            [Messages.log("The log of this run is not complete: …")],
            [Messages.log("There is no log of this run, because it could not be written in …")], [Messages.defaultsWereUsed],
            [Messages.badArguments("gather-windows", "unknown option --dryrun")],
            lines { _ in }, lines(["--all"]) { _ in }, lines(["--dry-run"]) { $0.toMove = notes }, lines { $0.moved = notes },
        ]
        return printed.map { lines in
            let codes = lines.flatMap { $0.matches(of: /(?:ERR: 10|MSG: 11)[0-9]{2}$/) }.map { String($0.output.suffix(4)) }
            return (lines[0].replacing(#/ (?:ERR|MSG): [0-9]+$/#, with: ""), codes.joined(separator: " and "))
        }
    }

    /// Two running applications can have one name.
    @Test func countsApplicationsByProcess() {
        func notes(_ pid: Int32) -> Application { Application(pid: pid, name: "Notes", bundleID: nil, isHidden: false, isBackground: false) }
        var findings = Findings()
        findings.unchecked = [notes(1), notes(2), notes(2)]
        func first() -> String { Report(findings, options: GatherOptions(), targetIsMain: true).lines[0] }
        #expect(first() == "2 applications did not answer (Notes). ERR: 1009")
        (findings.forbidden, findings.terminal) = ([notes(1), notes(2)], "Terminal")
        #expect(first() == "Terminal may not control 2 applications (Notes). ERR: 1010")
        findings.unchecked = [notes(1), notes(1)]
        #expect(first() == "Terminal may not control one application (Notes). ERR: 1010")
    }

    /// The texts that the owner chose, for several windows too.
    @Test func theTextsForOneAndForSeveral() {
        let notes = Application(pid: 1, name: "Notes", bundleID: nil, isHidden: false, isBackground: false)
        let mail = Application(pid: 2, name: "Mail", bundleID: nil, isHidden: false, isBackground: false)
        func text(_ applications: [Application]) -> [String] {
            var findings = Findings()
            (findings.moved, findings.misfit, findings.stuck, findings.unconfirmed) = (applications, applications, applications, applications)
            findings.unchecked = Array(Set(applications)) + [mail].filter { _ in applications.count > 1 }
            (findings.leftBehind.unreported, findings.leftBehind.maybeSheets) = (applications, applications)
            (findings.leftBehind.dialogs, findings.leftBehind.lostMeanwhile) = (applications, applications)
            (findings.minimized, findings.inHiddenApplications) = (2, 1)
            return Report(findings, options: GatherOptions(), targetIsMain: true).lines
        }
        #expect(text([notes]) == [
            "Moved one window to the main display:", "  Notes: 1", "  MSG: 1104",
            "Moved one window, but it's not fully visible:", "  Notes: 1", "  ERR: 1006",
            "Could not move one window:", "  Notes: 1", "  ERR: 1007",
            "One window did not move in time. Run this again:", "  Notes: 1", "  ERR: 1008",
            "One application did not answer (Notes). ERR: 1009",
            "Could not move one application window (Notes). Quit and reopen the application. ERR: 1011",
            "One application window (Notes) is still out of reach. Quit and reopen the application. ERR: 1012",
            "Could not move one application dialog (Notes). ERR: 1013",
            "One application window (Notes) is now out of reach. Run the command again. ERR: 1014",
            "[Skipped: 2 minimized, 0 fullscreen, 1 hidden]",
        ])
        #expect(text([notes, notes]) == [
            "Moved 2 windows to the main display:", "  Notes: 2", "  MSG: 1104",
            "Moved 2 windows, but they're not fully visible:", "  Notes: 2", "  ERR: 1006",
            "Could not move 2 windows:", "  Notes: 2", "  ERR: 1007",
            "2 windows did not move in time. Run this again:", "  Notes: 2", "  ERR: 1008",
            "2 applications did not answer (Mail, Notes). ERR: 1009",
            "Could not move 2 application windows (Notes). Quit and reopen the application. ERR: 1011",
            "2 application windows (Notes) are still out of reach. Quit and reopen the application. ERR: 1012",
            "Could not move 2 application dialogs (Notes). ERR: 1013",
            "2 application windows (Notes) are now out of reach. Run the command again. ERR: 1014",
            "[Skipped: 2 minimized, 0 fullscreen, 1 hidden]",
        ])
        var nothing = Findings()
        (nothing.minimized, nothing.inHiddenApplications) = (2, 1)
        #expect(Report(nothing, options: GatherOptions(), targetIsMain: true).text
            == "No windows out of reach on the visible Spaces. [Skipped: 2 minimized, 0 fullscreen, 1 hidden] MSG: 1101")
    }
}
