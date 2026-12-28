import Darwin
import Foundation
import Testing
@testable import OmniSpaceRecCore

@Suite struct MessageCodeTests {
    /// People look them up, so an old number must never mean something else.
    @Test func noNumberChanges() {
        #expect(MessageCode.allCases.map { "\($0.rawValue) \($0)" } == [
            "3001 notEnoughData", "3002 layoutProblems", "3003 recorderNotRunning", "3004 recorderNotRunningForeignItem",
            "3005 nothingRecorded", "3006 appDoesNotAnswer", "3007 appRefuses", "3008 appAnswerUnusable", "3009 appDoesNotFit",
            "3010 lastRecordingIncomplete", "3011 markIncomplete", "3012 recordingNotWritten", "3013 alreadyRecording",
            "3014 onlyOmniSpaceWM", "3015 unsafeLogFolder", "3016 sharedLogFolder", "3017 oldLogFolder", "3018 oldRecordings",
            "3019 logFolderBusy", "3020 recordingsError", "3021 foreignLoginItem", "3022 foreignJob", "3023 notExecutable",
            "3024 loginItemNotWritten", "3025 loginItemNotRemoved", "3026 recorderNotStarted", "3027 recorderNotStopped",
            "3028 recorderNotChecked", "3029 oldRecorderInstalled", "3030 oldLoginItemChanged", "3031 oldRecorderRunning",
            "3032 oldRecorderNotChecked", "3033 variablesIgnored", "3034 ownPathUnknown", "3035 unexpectedError",
            "3036 recorderNotRunningWithItem", "3037 ownFolderNotUsed", "3038 checkNotAnswered", "3039 connectionInterrupted",
            "3040 linesUnreadable", "3041 wrongUsage", "3042 cliNotStarted",
            "3101 recordingWithoutApp", "3102 noLayoutProblems", "3103 recording", "3104 marked", "3105 installed",
            "3106 uninstalled", "3107 wasNotInstalled",
        ])
    }

    /// The cells of each row whose first cell begins like this.
    private func rows(_ start: some RegexComponent) throws -> [[String]] {
        try String(contentsOf: NamingTests.root.appendingPathComponent("docs/message-codes.md"), encoding: .utf8)
            .split(separator: "\n").filter { $0.hasPrefix("| ") }
            .map { $0.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) } }
            .filter { $0[0].prefixMatch(of: start) != nil }
    }

    /// The page has every code once, with the text that the program prints.
    @Test func thePageExplainsEveryCode() throws {
        let rows = try rows(/[0-9]/)
        #expect(rows.allSatisfy { $0.count == 4 && !$0.contains("") })
        #expect(rows.map(\.first) == MessageCode.allCases.map { String($0.rawValue) })
        let printed = examples().map { text in
            let codes = text.matches(of: /(ERR: 30|MSG: 31)[0-9]{2}$/).map { String($0.output.0.suffix(4)) }
            return [codes.joined(separator: " and "), "`\(text.split(separator: "\n")[0].replacing(#/ (ERR|MSG): [0-9]+$/#, with: ""))`"]
        }
        #expect(rows.map { Array($0.prefix(2)) } == printed)
    }

    @Test func thePageExplainsEveryKindAndReason() throws {
        let kinds = AnomalyKind.allCases.map { kind in
            let text = Messages.layoutProblems([Anomaly(kind: kind, windowId: 1)], hours: 24)
            return ["`\(text.split(separator: ": ")[1].split(separator: ".")[0])`", "`\(kind.rawValue)`"]
        }
        #expect(try rows(/`1\s/).map { [$0[0], $0[2]] } == kinds)
        #expect(try rows(/`[A-Zo][^|]*\.`/).map { $0[0] } == MissingData.allCases.map { "`\($0.rawValue)`" })
    }

    /// Texts that share a number with another one.
    @Test func thePageNamesTheOtherTexts() throws {
        let cells = try rows(/[0-9]/).map { $0[2] }.joined()
        let others = [Messages.noLayoutProblemsInCheckedTime, Messages.cliNotStarted(isBundled: false), Messages.commandMissing, Messages.argumentUnknown(for: "status"), Messages.hoursInvalid]
        for text in others {
            let shown = text.replacing(#/ (ERR|MSG): [0-9]+$/#, with: "").replacingOccurrences(of: #" Run "osrec --help"."#, with: "")
            #expect(cells.contains("`\(shown)`"))
        }
    }

    /// The kinds, each with the numbers of its windows or displays.
    private func problems(_ found: [AnomalyKind: [Int]]) -> String {
        Messages.layoutProblems(found.flatMap { kind, ids in
            ids.map { kind == .uncoveredDisplay ? Anomaly(kind: kind, display: "\($0)") : Anomaly(kind: kind, windowId: $0) }
        }, hours: 24)
    }

    /// Every message with the values of the page, in the order of the numbers.
    private func examples() -> [String] {
        let item = NSHomeDirectory() + "/Library/LaunchAgents/works.summitcode.omnispacewm.osrec.plist"
        return [
            Messages.notEnoughData(.appNotRunning), problems([.stranded: [1, 2], .wrongDisplay: [3]]),
            Messages.recorderNotRunning, Messages.recorderNotRunning(foreignItem: item), Messages.nothingRecorded(isUnreadable: false),
            Messages.noAnswer(.transport), Messages.noAnswer(.unauthorized), Messages.noAnswer(.timedOut),
            Messages.noAnswer(.invalidArguments), Messages.lastRecordingIncomplete(["windows", "displays"]),
            Messages.markIncomplete(["windows", "displays", "workspaces"]), Messages.recordingNotWritten,
            RecorderDaemonError.alreadyRunning.description, Messages.onlyOmniSpaceWM,
            JournalError.unsafeFolder("osrec").description, JournalError.sharedFolder.description, JournalError.oldFolder.description,
            JournalError.oldFormat.description, JournalError.lockTimeout.description,
            JournalError.system(operation: "write", code: ENOSPC).description,
            LaunchAgentError.foreignPlist(item).description, LaunchAgentError.foreignJob(service: "gui/501/" + LaunchAgent.label).description,
            LaunchAgentError.notExecutable("/Synthetic/other").description,
            LaunchAgentError.cannotWrite(item).description, LaunchAgentError.cannotRemove(item).description,
            LaunchAgentError.cannotStart(status: 5).description, LaunchAgentError.cannotStop(status: 5).description,
            LaunchAgentError.unclear.description, OldRecorderError.installed(removal: "a command").description,
            OldRecorderError.unknownFile(NSHomeDirectory() + "/Library/LaunchAgents/old.plist", stop: "launchctl bootout gui/501/old").description,
            OldRecorderError.running(42).description, OldRecorderError.unclear.description,
            Messages.variablesIgnored(["OSREC_LOG_DIR"]), Messages.ownPathUnknown, Messages.unexpectedError,
            Messages.recorderNotRunningWithItem, Messages.ownFolderNotUsed, Messages.checkNotAnswered(.timedOut),
            Messages.connectionInterrupted, Messages.linesUnreadable(2), Messages.commandUnknown,
            Messages.cliNotStarted(isBundled: true),
            Messages.recordingWithoutApp, Messages.noLayoutProblems(hours: 24), Messages.recording, Messages.marked,
            Messages.installed, Messages.uninstalled, Messages.wasNotInstalled,
        ]
    }

    /// The texts that the owner chose, and their variants.
    @Test func theChosenTexts() {
        #expect(Messages.recordingWithoutApp == "Recording. OmniSpaceWM is not running. MSG: 3101")
        #expect(Messages.noLayoutProblems(hours: 24) == "No layout problems in the last 24 hours. MSG: 3102")
        #expect(Messages.noLayoutProblems(hours: 1) == "No layout problems in the last hour. MSG: 3102")
        #expect(Messages.noLayoutProblems(hours: 1.5) == "No layout problems in the last 1.5 hours. MSG: 3102")
        #expect(Messages.notEnoughData(.appNotRunning) == "Not enough data. OmniSpaceWM was not running. ERR: 3001")
        #expect(Messages.notEnoughData(.notRecording) == "Not enough data. The recorder using this log folder was stopped. ERR: 3001")
        #expect(Messages.noLayoutProblems(hours: 1.000001) == "No layout problems in the last hour. MSG: 3102")
        #expect(Messages.noLayoutProblemsInCheckedTime == "No layout problems in the time that was checked. MSG: 3102")
        #expect(problems([.stranded: [1, 2], .wrongDisplay: [3]])
            == "3 layout problems in the last 24 hours: 2 lost windows, 1 on the wrong display. ERR: 3002")
        #expect(problems([.wrongDisplay: [1]]) == "One layout problem in the last 24 hours: 1 window on the wrong display. ERR: 3002")
        #expect(problems([.leaked: [1, 2], .stranded: [1], .missing: [1, 2], .wrongDisplay: [1, 2], .uncoveredDisplay: [1, 2]])
            == "9 layout problems in the last 24 hours: 2 hidden windows in view, 1 lost window, 2 missing windows, "
            + "2 on the wrong display, 2 displays without a workspace. ERR: 3002")
        #expect(problems([.leaked: [1, 1, 1], .stranded: [1, 1, 2], .missing: [1, 1], .wrongDisplay: [1, 1], .uncoveredDisplay: [1, 1]])
            == "12 layout problems in the last 24 hours: 3 cases of a hidden window in view, 3 cases of a lost window, "
            + "2 cases of a missing window, 2 cases of a window on the wrong display, 2 cases of a display without a workspace. ERR: 3002")
        #expect(Messages.linesUnreadable(1) == "Recording, but one line of the recordings is unreadable. ERR: 3040")
        #expect(Messages.linesUnreadable(2, withoutApp: true)
            == "Recording. OmniSpaceWM is not running, and 2 lines of the recordings are unreadable. ERR: 3040")
        #expect(Messages.nothingRecorded(isUnreadable: true).hasPrefix("The recorder saved no readable window layout in the last 3 minutes. "))
        #expect(Messages.markIncomplete(["coreGraphics", "windows"]) == "Marked, but some data is missing (windows, window positions). ERR: 3011")
        #expect(Messages.installed == #"The login item was installed. Run "osrec status" to check the recording. MSG: 3105"#)
        #expect(JournalError.unsafeFolder("a title\n").description == "Could not use the log folder (OSREC_LOG_DIR). ERR: 3015")
        #expect(DoctorError.invalidHours.description
            == #""--hours" needs a number above 0 and at most 87600. Run "osrec --help". ERR: 3041"#)
        #expect(JournalError.unsafeFile("journal.jsonl").description == "Could not use the log file (journal.jsonl). ERR: 3015")
        #expect(OldRecorderError.installed(removal: "a command").description.hasSuffix(" kept:\n  a command\n  ERR: 3029"))
        #expect(LaunchAgentError.cannotStart(status: nil).description
            == "Could not start the recorder (launchctl did not finish). Run the command again. ERR: 3026")
    }
}
