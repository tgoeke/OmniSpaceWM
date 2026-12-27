import Darwin
import Foundation
import OmniSpaceRecCore

let usage = """
osrec \(OmniSpaceRec.version): records OmniSpaceWM window layout so that problems can be diagnosed later.
Window titles are never recorded.

Usage:
  osrec run                          Record until terminated
  osrec mark [--source TEXT]         Add a marker and a snapshot to the journal
  osrec doctor [--hours N] [--json]  Report anomalies (default: last 24 hours)
  osrec status                       Show whether recording works
  osrec install                      Start recording at login, from this executable's location
  osrec uninstall                    Stop recording at login; the journal is kept
  osrec --help | --version

Exit status:
  doctor     0 no anomalies, 1 anomalies, 2 insufficient data
  status     0 recording works, 1 it does not
  mark       0 marker written, even if some evidence was missing
  any        3 usage or internal error

Environment:
  OSREC_LOG_DIR      Journal folder (default: ~/Library/Logs/omnispacewm/osrec)
  OSREC_OSCTL        osctl to use instead of the one in the running app
"""

func printError(_ message: String) { FileHandle.standardError.write(Data((message + "\n").utf8)) }

func fail(_ message: String) -> Never {
    printError(message)
    exit(3)
}

/// Shows osrec's own fixed messages. Other errors can contain arbitrary text, so they are not shown.
func describe(_ error: any Error) -> String {
    switch error {
    case let error as JournalError: error.description
    case let error as DoctorError: error.description
    case let error as LaunchAgentError: error.description
    case let error as OldRecorderError: error.description
    case let error as RecorderDaemonError: error.description
    default: Messages.unexpectedError
    }
}

/// The path to run at login. `argv[0]` can be relative or a bare name, so ask the system.
func executablePath() -> String? {
    var size: UInt32 = 0
    _NSGetExecutablePath(nil, &size)
    var buffer = [CChar](repeating: 0, count: Int(size))
    guard _NSGetExecutablePath(&buffer, &size) == 0 else { return nil }
    let path = String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    return URL(fileURLWithPath: path).standardizedFileURL.path
}

signal(SIGPIPE, SIG_IGN)
var arguments = Array(CommandLine.arguments.dropFirst())
guard !arguments.isEmpty else { fail(Messages.commandMissing) }
let command = arguments.removeFirst()
let directory = Journal.defaultDirectory()

@MainActor func expectNoArguments() {
    if !arguments.isEmpty { fail(Messages.argumentUnknown(for: command)) }
}

if arguments == ["--help"] || arguments == ["-h"] {
    print(usage)
    exit(0)
}

if ["run", "mark", "status"].contains(command), RunningAppLocator().overridesWithOriginal {
    fail(Messages.onlyOmniSpaceWM)
}

do {
    switch command {
    case "--help", "-h", "help":
        print(usage)
    case "--version":
        expectNoArguments()
        print(OmniSpaceRec.version)
    case "run":
        expectNoArguments()
        try RecorderDaemon.run(directory: directory) { printError($0) }
    case "mark":
        var source: String?
        if arguments.first == "--source", arguments.count >= 2 {
            source = arguments[1]
            arguments.removeFirst(2)
        }
        expectNoArguments()
        print(try Marker.mark(source: source, snapshots: Marker.liveSnapshots(), journal: Journal(directory: directory)).text)
    case "doctor":
        var hours = 24.0
        var json = false
        while !arguments.isEmpty {
            switch arguments.removeFirst() {
            case "--json": json = true
            case "--hours":
                guard let value = arguments.first.flatMap(Double.init), value.isFinite, value > 0 else { throw DoctorError.invalidHours }
                hours = value
                arguments.removeFirst()
            default: fail(Messages.argumentUnknown(for: command))
            }
        }
        let (report, text) = try Doctor.examine(directory: directory, hours: hours, now: SystemClock.wallMs())
        if json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            print(String(decoding: try encoder.encode(report), as: UTF8.self))
        } else {
            print(text)
        }
        exit(report.exitStatus)
    case "status":
        expectNoArguments()
        let status = Status.collect(directory: directory, agent: LaunchAgent(folder: LaunchAgent.defaultFolder()), locator: RunningAppLocator(),
                                    client: OmniSpaceClient(timeoutMs: 2000), now: SystemClock.wallMs())
        print(status.text)
        exit(status.isHealthy ? 0 : 1)
    case "install":
        expectNoArguments()
        guard let path = executablePath() else { fail(Messages.ownPathUnknown) }
        try LaunchAgent(folder: LaunchAgent.defaultFolder()).install(executable: path)
        // The recorder starts by itself, and would refuse such a folder each time.
        print(Journal.problem(in: Journal.usualDirectory())?.description ?? Messages.installed)
        let ignored = ["OSREC_LOG_DIR", "OSREC_OSCTL", "OMNIWM_SOCKET"].filter { ProcessInfo.processInfo.environment[$0] != nil }
        if !ignored.isEmpty { print(Messages.variablesIgnored(ignored)) }
    case "uninstall":
        expectNoArguments()
        let removed = try LaunchAgent(folder: LaunchAgent.defaultFolder()).uninstall()
        print(removed ? Messages.uninstalled : Messages.wasNotInstalled)
    default:
        fail(Messages.commandUnknown)
    }
} catch { fail(describe(error)) }
