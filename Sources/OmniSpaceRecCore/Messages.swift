import Darwin
import Foundation

/// Every text of `osrec`, except the usage and the version. They never include journal content or text from
/// OmniSpaceWM. A changed text must also change in docs/message-codes.md, and the tests say so.
public enum Messages {
    // MARK: doctor

    static func noLayoutProblems(hours: Double) -> String {
        coded(.noLayoutProblems, "No layout problems in \(period(hours)).")
    }
    /// Part of the period was not recorded, or could not be judged.
    static let noLayoutProblemsInCheckedTime = coded(.noLayoutProblems, "No layout problems in the time that was checked.")
    static func notEnoughData(_ reason: MissingData) -> String { coded(.notEnoughData, "Not enough data. \(reason.rawValue)") }
    static func layoutProblems(_ problems: [Anomaly], hours: Double) -> String {
        var parts: [String] = []
        for kind in AnomalyKind.allCases {
            let found = problems.filter { $0.kind == kind }
            guard !found.isEmpty else { continue }
            let count = found.count, isRepeated = Set(found.map { $0.windowId.map(String.init) ?? $0.display ?? "" }).count < count
            // Window numbers are used again, so a repeated one says nothing about whether it was the same window.
            let windows = plural("window", isRepeated ? 1 : count)
            let text = switch kind {
            case .leaked: "hidden \(windows) in view"
            case .stranded: "lost \(windows)"
            case .missing: "missing \(windows)"
            case .wrongDisplay: parts.isEmpty || isRepeated ? "\(windows) on the wrong display" : "on the wrong display"
            case .uncoveredDisplay: "\(plural("display", isRepeated ? 1 : count)) without a workspace"
            }
            parts.append("\(count) \(isRepeated ? "cases of a " : "")\(text)")
        }
        let total = problems.count
        return coded(.layoutProblems, "\(total == 1 ? "One" : "\(total)") layout \(plural("problem", total)) in \(period(hours)): "
            + parts.joined(separator: ", ") + ".")
    }

    // MARK: status

    static let recording = coded(.recording, "Recording.")
    static let recordingWithoutApp = coded(.recordingWithoutApp, "Recording. OmniSpaceWM is not running.")
    /// The next two do not say that no recorder runs, because one could use another folder.
    static let recorderNotRunning = coded(.recorderNotRunning, #"The recorder is not installed. Run "osrec install" to record now and at each login."#)
    static func recorderNotRunning(foreignItem path: String) -> String {
        coded(.recorderNotRunningForeignItem, "The login item (\(short(path))) is not from osrec. "
            + #"Move that file to another folder, then run "osrec install"."#)
    }
    /// Not `install`, which would undo changes to the login item.
    static let recorderNotRunningWithItem = coded(.recorderNotRunningWithItem,
        "No recorder uses the usual log folder. If the login item has no folder of its own, log out and in again.")
    static let ownFolderNotUsed = coded(.ownFolderNotUsed,
        #"No recorder uses the folder in OSREC_LOG_DIR. Run "osrec run" to record there, or unset it to check the usual folder."#)
    static func nothingRecorded(isUnreadable: Bool) -> String {
        coded(.nothingRecorded, "The recorder saved no \(isUnreadable ? "readable " : "")window layout in the last \(Status.staleAfterMs / 60_000) minutes. \(waitAndLook)")
    }
    static func checkNotAnswered(_ failure: OmniSpaceFailure) -> String {
        coded(.checkNotAnswered, #"Recording, but OmniSpaceWM did not answer this check (\#(failure.rawValue)). Run "osrec status" again."#)
    }
    /// The journal shows no end of the interruption, but that can be missing.
    static let connectionInterrupted = coded(.connectionInterrupted, "Recording, but the connection to OmniSpaceWM was interrupted.")
    static func linesUnreadable(_ count: Int, withoutApp: Bool = false) -> String {
        let lines = count == 1 ? "one line of the recordings is unreadable" : "\(count) lines of the recordings are unreadable"
        return coded(.linesUnreadable, withoutApp ? "Recording. OmniSpaceWM is not running, and \(lines)." : "Recording, but \(lines).")
    }
    static func lastRecordingIncomplete(_ missing: [String]) -> String {
        coded(.lastRecordingIncomplete, "Some data was missing in the last recording (\(parts(missing))). \(waitAndLook)")
    }
    /// OmniSpaceWM was not asked, so this says nothing about it.
    static func cliNotStarted(isBundled: Bool) -> String {
        coded(.cliNotStarted, isBundled ? #"Could not start "osctl" in OmniSpaceWM. Install OmniSpaceWM again."#
            : "Could not start the program in OSREC_OSCTL. Correct or unset this variable.")
    }
    static func noAnswer(_ failure: OmniSpaceFailure) -> String {
        switch failure {
        case .notRunning: recordingWithoutApp
        case .transport: coded(.appDoesNotAnswer, "OmniSpaceWM does not answer. Turn on Settings > Advanced > Enable IPC.")
        case .protocolMismatch, .unauthorized: coded(.appRefuses, "OmniSpaceWM refused the connection. Quit and reopen it.")
        case .invalidArguments: appDoesNotFit
        case .cannotStart: cliNotStarted(isBundled: true)
        case .rejected, .internalError, .timedOut, .cancelled, .unreadableOutput, .outputTooLarge, .crashed, .streamEnded:
            coded(.appAnswerUnusable, "OmniSpaceWM gave no usable answer (\(failure.rawValue)). Quit and reopen it.")
        }
    }

    // MARK: mark and run

    static let marked = coded(.marked, "Marked.")
    static func markIncomplete(_ missing: [String]) -> String {
        coded(.markIncomplete, "Marked, but some data is missing (\(parts(missing))).")
    }
    static let alreadyRecording = coded(.alreadyRecording, "osrec is already recording.")
    static let recordingNotWritten = coded(.recordingNotWritten, "Could not write the recording. osrec keeps trying.")
    static let appDoesNotFit = coded(.appDoesNotFit, "osrec does not work with this version of OmniSpaceWM. Update osrec.")
    public static let onlyOmniSpaceWM = coded(.onlyOmniSpaceWM, "osrec works only with OmniSpaceWM, not with OmniWM.")

    // MARK: The log folder

    /// A folder of the user can have any name, so the variable stands for it.
    static func unsafeLogFolder(_ name: String) -> String {
        let isOurs = ["osrec", Journal.sharedFolderName].contains(name)
        return coded(.unsafeLogFolder, "Could not use the log folder (\(isOurs ? name : "OSREC_LOG_DIR")).")
    }
    static func unsafeLogFile(_ name: String) -> String { coded(.unsafeLogFolder, "Could not use the log file (\(name)).") }
    static let sharedLogFolder = coded(.sharedLogFolder, "Other tools use this log folder too. Use another folder.")
    static let oldLogFolder = coded(.oldLogFolder, "This is the log folder of the old recorder. Use another folder.")
    static let oldRecordings = coded(.oldRecordings,
        "The log folder holds recordings of the old recorder, which could be lost. Move them to another folder.")
    static let logFolderBusy = coded(.logFolderBusy, "Another osrec is using the log folder. Run the command again.")
    static func recordingsError(_ code: Int32) -> String {
        coded(.recordingsError, "Could not read or write the recordings: \(String(cString: strerror(code))).")
    }

    // MARK: install and uninstall

    /// Whether the recorder can record is not known yet.
    public static let installed = coded(.installed, #"The login item was installed. Run "osrec status" to check the recording."#)
    public static func variablesIgnored(_ names: [String]) -> String {
        coded(.variablesIgnored, "Recording at login does not use \(names.joined(separator: ", ")).")
    }
    public static let uninstalled = coded(.uninstalled, "Recording no longer starts at login. The recordings were kept.")
    public static let wasNotInstalled = coded(.wasNotInstalled, "osrec was not installed. The recordings were kept.")
    static func foreignLoginItem(_ path: String) -> String {
        coded(.foreignLoginItem, "The login item (\(short(path))) is not from osrec. Move that file to another folder, then run the command again.")
    }
    static func foreignJob(_ service: String) -> String {
        coded(.foreignJob, #"The loaded login item does not run osrec, so it was left alone. Look at it with "launchctl print \#(service)"."#)
    }
    static let notExecutable = coded(.notExecutable, #"This program is not an executable file named "osrec". Rename it, then run the command again."#)
    static func loginItemNotWritten(_ path: String) -> String { coded(.loginItemNotWritten, "Could not write the login item (\(short(path))).") }
    static func loginItemNotRemoved(_ path: String) -> String { coded(.loginItemNotRemoved, "Could not remove the login item (\(short(path))).") }
    static func recorderNotStarted(_ status: Int32?) -> String {
        coded(.recorderNotStarted, "Could not start the recorder (\(launchctl(status))). Run the command again.")
    }
    static func recorderNotStopped(_ status: Int32?) -> String {
        coded(.recorderNotStopped, "Could not stop the recorder (\(launchctl(status))). Run the command again.")
    }
    static let recorderNotChecked = coded(.recorderNotChecked, "Could not check whether osrec is running. Run the command again.")

    // MARK: The old recorder

    /// The command stands on a line of its own, because it can hold quotation marks.
    static func oldRecorderInstalled(removal: String) -> String {
        """
        The old recorder is still installed. Remove it with this command, then try again. Its recordings are kept:
          \(removal)
          \(MessageCode.oldRecorderInstalled.text)
        """
    }
    static func oldLoginItemChanged(_ path: String, stop: String?) -> String {
        coded(.oldLoginItemChanged, "The login item of the old recorder was changed (\(short(path))). Move that file to another folder, "
            + (stop.map { #"run "\#($0)", "# } ?? "") + "then try again.")
    }
    static func oldRecorderRunning(_ pid: pid_t) -> String {
        coded(.oldRecorderRunning, "The old recorder is running (process \(pid)). Stop it, then run the command again.")
    }
    static let oldRecorderNotChecked = coded(.oldRecorderNotChecked,
        "Could not check whether the old recorder is running. Run the command again.")

    // MARK: Anything else

    public static let commandMissing = wrongUsage("The command is missing.")
    public static let commandUnknown = wrongUsage("Unknown command.")
    /// `command` must be one that osrec knows.
    public static func argumentUnknown(for command: String) -> String { wrongUsage(#"Unknown argument for "\#(command)"."#) }
    static let hoursInvalid = wrongUsage(#""--hours" needs a number from \#(Doctor.minHours) to \#(Int(Doctor.maxHours))."#)
    public static let ownPathUnknown = coded(.ownPathUnknown, "Could not find where osrec is. Run it with its full path.")
    public static let unexpectedError = coded(.unexpectedError, "An unexpected error occurred. Run the command again.")

    // MARK: Parts

    private static let waitAndLook = #"Wait a minute, then run "osrec status" again."#

    private static func wrongUsage(_ text: String) -> String { coded(.wrongUsage, text + #" Run "osrec --help"."#) }
    private static func coded(_ code: MessageCode, _ text: String) -> String { "\(text) \(code.text)" }
    private static func plural(_ word: String, _ count: Int) -> String { count == 1 ? word : word + "s" }
    private static func period(_ hours: Double) -> String {
        let number = String(format: "%g", hours)
        return number == "1" ? "the last hour" : "the last \(number) hours"
    }
    private static func short(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }
    private static func launchctl(_ status: Int32?) -> String { status.map { "launchctl status \($0)" } ?? "launchctl did not finish" }
    /// The names come from the journal, so only those that osrec knows are printed.
    private static func parts(_ missing: [String]) -> String {
        let names = ["windows", "displays", "workspaces", "coreGraphics"]
        let known = names.filter(missing.contains).map { $0 == "coreGraphics" ? "window positions" : $0 }
        return (known + (missing.allSatisfy(names.contains) ? [] : ["other data"])).joined(separator: ", ")
    }
}

/// Why `doctor` could judge nothing.
enum MissingData: String, CaseIterable {
    case appNotRunning = "OmniSpaceWM was not running."
    case incomplete = "Some layout data was missing."
    case screenOff = "The screen was locked or off."
    case changing = "The displays or Spaces were changing."
    case missionControl = "Mission Control was open."
    case noWindows = "The windows could not be read."
    case noDisplays = "OmniSpaceWM reported no display."
    case unreadable = "The recording could not be read."
    case noSnapshots = "The log folder has no window layout from the recorder for that time."
    case notRecording = "The recorder using this log folder was stopped."
}
