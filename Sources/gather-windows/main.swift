import Foundation
import OmniSpaceParkCore
import OmniSpaceParkMac
import OmniSpaceParkSettings
import Synchronization

let start = ContinuousClock.now

func say(_ text: String, to descriptor: Int32 = STDOUT_FILENO) {
    let bytes = Array((text + "\n").utf8)
    _ = write(descriptor, bytes, bytes.count)
}

// Output that nobody reads must not end the command halfway.
signal(SIGPIPE, SIG_IGN)

let options: GatherOptions
do {
    options = try GatherOptions(Array(CommandLine.arguments.dropFirst()))
} catch {
    say("\(Messages.badArguments("gather-windows", "\(error)"))\n\(GatherOptions.usage)", to: STDERR_FILENO)
    exit(2)
}
if options.version {
    say("gather-windows \(version)")
    exit(0)
}

// A mistake in the settings must never stop a rescue. So it is named after the rescue: writing waits if
// nobody reads the output.
let file = SettingsFile.fromStarter()
let mistakes = file.problem.map { $0 + "\n" + Messages.defaultsWereUsed }
let limits = Limits(file.settings)
/// Before the first contact with macOS, so that a run without an answer leaves a log too. Not for a run that can
/// move nothing.
let log = options.dryRun
    ? nil
    : RunLog(
        options.logTitle + ", " + builtFrom, pid: getpid(), to: LogFile(tool: "gather-windows", patience: file.settings.time(.rescueLog)),
        start: Date())
/// Ctrl-C ends this at once, but the log says so.
let interruptions = log.map { logInterruptions(in: $0) }
/// The result, once the rescue is over.
let finished = Mutex<Report?>(nil)

/// Says so if there is no log. Only the first call counts.
func finishLog(_ text: String, status: Int32) {
    let result = text + (mistakes.map { "\n" + $0 } ?? "")
    if let problem = log?.end(result, status: status) { say(Messages.log(problem), to: STDERR_FILENO) }
}

// Every step after RunningMac(request:) has its own limit, so this only ends a run that has moved nothing,
// or one whose output nobody reads.
Thread.detachNewThread {
    Thread.sleep(forTimeInterval: max(0, (start + limits.watchdog - .now).inSeconds))
    if let report = finished.withLock({ $0 }) {
        // Nobody reads the output, but the log still gets the result.
        _ = log?.end(report.text, status: report.status)
        _exit(report.status)
    }
    let silence = Messages.noAnswerFromMacOS
    say(silence, to: STDERR_FILENO)
    // Short enough for a pipe that nobody reads.
    if let problem = file.problem { say(problem.prefix(4000) + "\n" + Messages.defaultsWereUsed, to: STDERR_FILENO) }
    finishLog(silence, status: 2)
    _exit(2)
}

let mac = RunningMac(request: limits.request)
Thread.detachNewThread {
    let logged = log.map { LoggedMac(mac, log: $0, start: start) }
    let gather = Gather(
        options, limits: limits, start: start, mayBeSaved: mayHaveSavedPositions(),
        isAtTerminal: areTerminals([STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO]))
    let report = gather.run(on: logged ?? mac)
    finished.withLock { $0 = report }
    say(report.text, to: report.status == 2 ? STDERR_FILENO : STDOUT_FILENO)
    if let mistakes { say(mistakes, to: STDERR_FILENO) }
    // Last, so that a slow disk does not delay the result.
    finishLog(report.text, status: report.status)
    // After the result, because macOS could take long.
    if let request = report.request { mac.requestPermission(request) }
    // Leaves threads behind that still wait for an application.
    _exit(report.status)
}
// macOS reports a change of the displays here.
while true { CFRunLoopRun() }
