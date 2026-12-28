import Darwin
import Foundation
import Testing
@testable import OmniSpaceRecCore

/// Runs the built `osrec` with the synthetic CLI and a temporary journal folder.
@Suite struct OmniSpaceRecExecutableTests {
    let logs = FileManager.default.temporaryDirectory.appendingPathComponent("osrec-e2e-\(UUID().uuidString)")

    /// The products folder is some levels above the resource bundle, depending on the build system.
    static let executable: URL = {
        var folder = Bundle.module.bundleURL
        while folder.path != "/" {
            folder.deleteLastPathComponent()
            let candidate = folder.appendingPathComponent("osrec")
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isFolder), !isFolder.boolValue { return candidate }
        }
        preconditionFailure("the build must produce osrec next to the test bundle")
    }()

    /// Always sets both a temporary home and `OSREC_LOG_DIR`, so that one mistake in the program cannot lead to the real journal.
    func start(_ arguments: [String], cli: FakeCLI? = nil, home: URL? = nil, variables: [String: String] = [:], program: URL = executable) throws -> (process: Process, output: Pipe) {
        let process = Process()
        process.executableURL = program
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["OSREC_LOG_DIR"] = logs.path
        environment["CFFIXED_USER_HOME"] = (home ?? logs).path
        environment["OSREC_OSCTL"] = cli?.path
        process.environment = environment.merging(variables) { $1 }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        return (process, output)
    }

    func run(_ arguments: [String], cli: FakeCLI? = nil, home: URL? = nil, variables: [String: String] = [:]) throws -> (status: Int32, text: String) {
        let (process, output) = try start(arguments, cli: cli, home: home, variables: variables)
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, text)
    }

    /// The markers in the report, which must come with the exit status that it names.
    func markers(_ doctor: (status: Int32, text: String)) throws -> [String?] {
        let report = try JSONDecoder().decode(DoctorReport.self, from: Data(doctor.text.utf8))
        #expect(doctor.status == report.exitStatus && [0, 1, 2].contains(doctor.status))
        return report.markers.map(\.source)
    }

    func records() throws -> [Record] {
        var result: [Record] = []
        _ = try JournalReader.forEach(in: logs) { result.append($0) }
        return result
    }

    /// Polls, because the recorder is a separate process. Fails only after a generous limit.
    func waitFor(_ what: String, _ condition: ([Record]) -> Bool) async throws {
        for _ in 0..<300 {
            if condition(try records()) { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        Issue.record("timed out waiting for \(what)")
    }

    /// AC1.1 and AC1.2 against the real executable.
    @Test func recordsAcrossARestartWithoutTitles() async throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let fake = try FakeCLI()
        let (process, output) = try start(["run"], cli: fake)
        defer { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        try await waitFor("an event-driven diff") { $0.contains { $0.kind == .diff && $0.diff?.unavailable.contains("windows") == false } }

        try fake.set(mode: "down")
        try fake.setUp(false)
        try await waitFor("a gap") { $0.contains { $0.kind == .gap } }
        try fake.setUp(true)
        try fake.set(mode: "ok")
        try await waitFor("a full snapshot after the gap") { records in
            guard let gap = records.lastIndex(where: { $0.kind == .gap }) else { return false }
            return records[gap...].contains { $0.kind == .snapshot && $0.snapshot?.windows.isEmpty == false }
        }
        let mark = try run(["mark", "--source", "test"], cli: fake)
        #expect(mark.status == 0)
        let second = try run(["run"], cli: fake)
        #expect(second.status == 3 && second.text == Messages.alreadyRecording + "\n")
        let doctor = try run(["doctor", "--json"], cli: fake)
        #expect(try markers(doctor) == ["test"])

        process.terminate()
        let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationReason == .exit && process.terminationStatus == 0)
        #expect(try records().last?.reason == "recorder_stopped")

        let written = String(decoding: try allFiles(logs), as: UTF8.self)
        #expect(written.contains("com.example.editor"), "the marked windows must have been recorded")
        for text in [written, printed, mark.text, second.text, doctor.text] { #expect(!text.contains("MARKER")) }
    }

    @Test func stopsPromptlyWhenTheCLIHangs() async throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let (process, _) = try start(["run"], cli: try FakeCLI(mode: "hung"))
        defer { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        try await waitFor("the start record") { !$0.isEmpty }
        let asked = SystemClock.uptimeMs()
        kill(process.processIdentifier, SIGINT)
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        #expect(SystemClock.uptimeMs() - asked < 1500)
    }

    /// A copy of the program under the old name stands in for an old recorder that was started by hand.
    @Test func doesNotRunBesideTheOldRecorder() async throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let folder = logs.appendingPathComponent("old"), other = logs.appendingPathComponent("new")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appendingPathComponent(OldRecorder.programName)
        try FileManager.default.copyItem(at: Self.executable, to: program)
        let (old, _) = try start(["run"], cli: try FakeCLI(), variables: ["OSREC_LOG_DIR": folder.path], program: program)
        defer { kill(old.processIdentifier, SIGKILL) }
        let listed = try #require(OldRecorder.processes())
        #expect(listed.contains { $0.pid == old.processIdentifier && $0.name == OldRecorder.programName })

        // No login item and no loaded service, so only the process can be the reason, whatever is installed on this Mac.
        let agent = LaunchAgent(folder: logs.appendingPathComponent("no-agents"), runner: ScriptedRunner { _ in .exited(113) })
        let error = #expect(throws: OldRecorderError.self) { try agent.refuseBesideOldRecorder() }
        let oldPids = listed.filter { $0.name == OldRecorder.programName }.map(\.pid)
        #expect(oldPids.contains { error == .running($0) })

        let text = try await refusalToRun(variables: ["OSREC_LOG_DIR": other.path])
        #expect(text.contains("ERR: 3031"))
        #expect(!FileManager.default.fileExists(atPath: other.path))
    }

    /// The old login item counts even while launchd is only waiting to start it again.
    @Test func doesNotRunBesideTheOldLoginItem() async throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let agents = logs.appendingPathComponent("Library/LaunchAgents"), plist = agents.appendingPathComponent(OldRecorder.label + ".plist")
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        try Data("synthetic".utf8).write(to: plist)
        #expect(try await refusalToRun(home: logs, variables: ["OSREC_LOG_DIR": logs.path + "/Library/Logs/other"]).contains("ERR: 3030"))
        #expect(!FileManager.default.fileExists(atPath: logs.appendingPathComponent("Library/Logs").path))
    }

    /// What `run` prints when it refuses. Ends a recorder that does not refuse.
    func refusalToRun(home: URL? = nil, variables: [String: String] = [:]) async throws -> String {
        let (process, output) = try start(["run"], home: home, variables: variables)
        for _ in 0..<100 where process.isRunning { try await Task.sleep(for: .milliseconds(100)) }
        let refused = !process.isRunning
        if !refused { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(refused && process.terminationStatus == 3)
        return text
    }

    /// In a temporary home folder, with every way to write the path.
    @Test(arguments: ["omnispacewm", "OmniSpaceWM/", "omnispacewm/osrec/..", OldRecorder.programName])
    func refusesTheLogFoldersOfOthers(path: String) throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let folder = logs.appendingPathComponent("Library/Logs"), fake = try FakeCLI(), files = FileManager.default
        let variables = ["OSREC_LOG_DIR": folder.path + "/" + path]
        #expect(try run(["mark"], cli: fake, home: logs, variables: variables).status == 3)
        #expect(!files.fileExists(atPath: folder.path), "nothing may be created")

        try files.createDirectory(atPath: folder.path + "/omnispacewm/osrec", withIntermediateDirectories: true)
        try files.createDirectory(atPath: folder.path + "/" + OldRecorder.programName, withIntermediateDirectories: true)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path + "/" + path)
        for command in ["mark", "doctor"] {
            let result = try run([command], cli: fake, home: logs, variables: variables)
            #expect(result.status == 3 && result.text.contains("Use another folder."))
        }
        #expect(try files.attributesOfItem(atPath: folder.path + "/" + path)[.posixPermissions] as? Int == 0o755)
    }

    @Test func usesAFolderElsewhereWithTheSharedName() throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let elsewhere = logs.appendingPathComponent("omnispacewm")
        #expect(try run(["mark"], cli: try FakeCLI(), home: logs, variables: ["OSREC_LOG_DIR": elsewhere.path]).status == 0)
        #expect(FileManager.default.fileExists(atPath: elsewhere.path + "/journal.jsonl"))
    }

    @Test func findsProcessesByTheirExactName() throws {
        // macOS keeps the first 16 characters.
        let name = String(ProcessInfo.processInfo.processName.prefix(16))
        #expect(throws: OldRecorderError.self) { try OldRecorder.refuseIfRunning(name: name) }
        try OldRecorder.refuseIfRunning(name: "no-such-program")
    }

    @Test func neverReachesTheOriginalAppThroughTheEnvironment() throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let fake = try FakeCLI()
        #expect(try run(["mark"], cli: fake, variables: ["OMNIWM_SOCKET": "/Synthetic/socket"]).status == 0)
        #expect(!fake.calls.isEmpty && !fake.calls.contains("inherited a socket"))
        for command in ["run", "mark", "status"] {
            let result = try run([command], variables: ["OSREC_OSCTL": "/Synthetic/omniwmctl"])
            #expect(result.status == 3 && result.text == Messages.onlyOmniSpaceWM + "\n")
        }
    }

    /// In a process of its own, because it changes the environment.
    @Test func childrenGetTheSocketOnlyWhenTold() async {
        await #expect(processExitsWith: .success) {
            setenv("OMNIWM_SOCKET", "/Synthetic/socket", 1)
            let arguments = ["-c", "[ \"$OMNIWM_SOCKET\" = /Synthetic/socket ]"], runner = ChildProcessRunner()
            let told = runner.run("/bin/sh", arguments, passesSocket: true, timeoutMs: 10_000, cancel: nil).end
            let streamed = runner.stream("/bin/sh", arguments, passesSocket: true, startTimeoutMs: 10_000, cancel: Cancellation()) { _ in true }
            let untold = runner.run("/bin/sh", arguments, timeoutMs: 10_000, cancel: nil).end
            exit(told == .exited(0) && streamed == .exited(0) && untold == .exited(1) ? 0 : 1)
        }
    }

    @Test func marksWithEverythingStopped() throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let result = try run(["mark"], cli: try FakeCLI(mode: "down"))
        #expect(result.status == 0 && result.text == Messages.markIncomplete(["windows", "displays", "workspaces"]) + "\n")
        let mark = try records().first
        #expect(mark?.kind == .mark && mark?.missing?.contains("windows") == true)
    }

    @Test func marksWithinASecondWhenTheCLIHangs() throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let started = SystemClock.uptimeMs()
        let result = try run(["mark"], cli: try FakeCLI(mode: "hung"))
        #expect(SystemClock.uptimeMs() - started < 1000)
        #expect(result.status == 0 && result.text.contains("ERR: 3011"))
    }

    /// Compares paths only, and opens nothing. In a process of its own, because it changes the environment.
    @Test func recordsInTheHomeFolderUnlessToldOtherwise() async {
        await #expect(processExitsWith: .success) {
            setenv("CFFIXED_USER_HOME", "/Synthetic/home", 1)
            unsetenv("OSREC_LOG_DIR")
            let usual = Journal.defaultDirectory().path
            setenv("OSREC_LOG_DIR", "/Synthetic/logs", 1)
            exit(usual == "/Synthetic/home/Library/Logs/omnispacewm/osrec" && Journal.defaultDirectory().path == "/Synthetic/logs" ? 0 : 1)
        }
    }

    /// In a temporary home folder that also holds recordings of the old recorder.
    @Test func leavesTheOldLogFolderAlone() throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let files = FileManager.default, folder = logs.appendingPathComponent("Library/Logs")
        let old = folder.appendingPathComponent(OldRecorder.programName), journal = old.appendingPathComponent("journal.jsonl")
        try files.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("old recording\n".utf8).write(to: journal)
        let date = Date(timeIntervalSince1970: 1_000_000)
        for path in [journal.path, old.path] { try files.setAttributes([.modificationDate: date, .posixPermissions: 0o755], ofItemAtPath: path) }

        let fake = try FakeCLI(), new = folder.appendingPathComponent("omnispacewm/osrec")
        let variables = ["OSREC_LOG_DIR": new.path]
        #expect(try run(["status"], cli: fake, home: logs, variables: variables).status == 1)
        #expect(!files.fileExists(atPath: folder.appendingPathComponent("omnispacewm").path), "reading must not create the folder")
        _ = try Journal(directory: new).append([Synthetic.mark(SystemClock.wallMs(), source: "alone")])
        let doctor = try run(["doctor", "--json"], cli: fake, home: logs, variables: variables)
        #expect(try doctor.status == 2 && markers(doctor) == ["alone"])
        #expect(try run(["mark", "--source", "test"], cli: fake, home: logs, variables: variables).status == 0)
        #expect(try markers(run(["doctor", "--json"], cli: fake, home: logs, variables: variables)) == ["alone", "test"])

        #expect(try String(contentsOf: journal, encoding: .utf8) == "old recording\n")
        #expect(try files.contentsOfDirectory(atPath: old.path) == ["journal.jsonl"])
        for path in [journal.path, old.path] {
            let attributes = try files.attributesOfItem(atPath: path)
            #expect(attributes[.modificationDate] as? Date == date && attributes[.posixPermissions] as? Int == 0o755)
        }
    }

    @Test func helpAndUsageErrors() throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        for arguments in [["--help"], ["mark", "--help"]] {
            let result = try run(arguments)
            #expect(result.status == 0 && result.text.contains("Usage:"))
        }
        for arguments in [[], ["nonsense"], ["mark", "--source"], ["doctor", "--hours", "0"], ["doctor", "--hours"], ["status", "extra"],
                          ["doctor", "--hours", "0", "--hours", "1"], ["doctor", "--hours", "nan", "--hours", "1"]] {
            let result = try run(arguments)
            #expect(result.status == 3 && result.text.hasSuffix(#" Run "osrec --help". ERR: 3041"# + "\n"))
        }
        #expect(try run(["doctor"]).status == 2, "an empty journal is insufficient data")
        #expect(!FileManager.default.fileExists(atPath: logs.path), "reading must not create the folder")
    }
}

@Suite struct MarkerAndStatusTests {
    @Test func marksWithNoEvidenceAtAll() throws {
        let journal = MemoryJournal()
        let nothing = Snapshotter(locator: NothingRunning(), client: OmniSpaceClient(timeoutMs: 10), windowServer: FixedWindowServer(result: nil), conditions: FixedConditions())
        let result = try Marker.mark(source: "hot\nkey" + String(repeating: "x", count: 100), snapshots: nothing, journal: journal)
        #expect(!result.snapshotAvailable && result.missing.count == 4)
        #expect(journal.kinds == [.mark] && journal.records[0].source?.count == 64 && journal.records[0].source?.hasPrefix("hotkey") == true)
    }

    @Test func marksWithCoreGraphicsOnly() throws {
        let journal = MemoryJournal()
        let partial = Snapshotter(locator: NothingRunning(), client: OmniSpaceClient(timeoutMs: 10), windowServer: FixedWindowServer.synthetic,
                                  conditions: FixedConditions(), recordsUnmanagedWindows: true, bundleId: { "com.example.\($0)" })
        let result = try Marker.mark(source: nil, snapshots: partial, journal: journal)
        #expect(result.snapshotAvailable && journal.kinds == [.mark, .snapshot])
        #expect(journal.records[1].snapshot?.windows.map(\.bundleId) == ["com.example.501"], "only ordinary windows, layer 0")
    }

    @Test(arguments: ["com.barut.OmniWM", "com.barut.OmniWM.dev"])
    func neverMarksTheWindowsOfTheOriginalApp(original: String) throws {
        var windows = try #require(FixedWindowServer.synthetic.result).windows
        var ordinary = try #require(windows.values.first { $0.pid == 501 && $0.state.layer == 0 })
        ordinary.pid = 777
        windows[7001] = ordinary
        ordinary.pid = 778
        windows[7002] = ordinary
        let snapshots = Snapshotter(locator: NothingRunning(), client: OmniSpaceClient(timeoutMs: 10),
                                    windowServer: FixedWindowServer(result: WindowServerCapture(windows: windows, missionControl: false)),
                                    conditions: FixedConditions(), recordsUnmanagedWindows: true,
                                    bundleId: { $0 == 777 ? original : $0 == 778 ? nil : "com.example.\($0)" })
        #expect(snapshots.take().windows.map(\.bundleId) == ["com.example.501"], "neither its windows nor those without a known owner")

        let row = #"{"pid":%d,"windowId":%d,"isVisible":true,"app":{"bundleId":"%@"}}"#
        let rows = [String(format: row, 777, 21, original), String(format: row, 501, 22, "com.example.501"),
                    #"{"pid":502,"windowId":23,"isVisible":true}"#, String(format: row, Int(FakeCLI.pid), 24, "a name from a script")].joined(separator: ",")
        let answer = #"{"ok":true,"result":{"kind":"windows","payload":{"windows":["# + rows + "]}}}"
        let runner = ScriptedRunner(output: { answer }) { _ in .exited(0) }
        let answered = Snapshotter(locator: try FakeCLI(), client: OmniSpaceClient(runner: runner, timeoutMs: 10),
                                   windowServer: FixedWindowServer(result: nil), conditions: FixedConditions(), recordsUnmanagedWindows: true)
        #expect(answered.take().windows.map(\.windowId) == [22, 24], "also if osctl lists them. Those of OmniSpaceWM itself stay")
    }

    /// A folder with a journal, and a recorder that seems to run.
    private struct Setup {
        let folder: TemporaryFolder
        var agent: LaunchAgent { LaunchAgent(folder: folder.root, runner: ScriptedRunner { _ in .exited(113) }) }
        func status(_ locator: any OmniSpaceLocating = NothingRunning(), now: Int64 = 6000, isOwnFolder: Bool = false) -> Status {
            Status.collect(directory: folder.journal, isOwnFolder: isOwnFolder, agent: agent, locator: locator,
                           client: OmniSpaceClient(timeoutMs: 10_000), now: now)
        }
        func append(_ records: Record...) throws { _ = try Journal(directory: folder.journal).append(records) }
        func append(_ text: String) throws {
            let file = try FileHandle(forWritingTo: folder.current)
            try file.seekToEnd()
            try file.write(contentsOf: Data((text + "\n").utf8))
            try file.close()
        }
    }

    @Test func statusReportsWhatIsWrong() throws {
        let setup = Setup(folder: try TemporaryFolder())
        #expect(!setup.status().isHealthy && setup.status().text == Messages.recorderNotRunning)

        let lock = try RecorderLock(directory: setup.folder.journal)
        #expect(throws: RecorderDaemonError.self) { try RecorderLock(directory: setup.folder.journal) }
        let fake = try FakeCLI(), down = try FakeCLI(mode: "down")
        #expect(setup.status(fake).text == Messages.nothingRecorded(isUnreadable: false), "nothing yet")
        try setup.append(Synthetic.record(Synthetic.snapshot(1000)))
        #expect(setup.status(fake).isHealthy && setup.status(fake).recorderPid == getpid() && setup.status(fake).text == Messages.recording)
        let stale = setup.status(fake, now: 1_000_000)
        #expect(!stale.isHealthy && stale.text == Messages.nothingRecorded(isUnreadable: false))
        #expect(!setup.status().isHealthy && setup.status().text == Messages.recordingWithoutApp)
        #expect(!setup.status(down).isHealthy && setup.status(down).text == Messages.checkNotAnswered(.transport), "the recorder did reach it")

        try setup.append(Synthetic.record(Synthetic.snapshot(2000, unavailable: ["windows"])))
        #expect(!setup.status(fake).isHealthy && setup.status(fake).text == Messages.lastRecordingIncomplete(["windows"]))
        #expect(setup.status(down).text == Messages.lastRecordingIncomplete(["windows"]), "why this check failed says nothing about the recorder")
        #expect(setup.status().text == Messages.recordingWithoutApp)
        try setup.append(Synthetic.record(Synthetic.snapshot(3000, unavailable: ["windows", "coreGraphics"])))
        #expect(setup.status().text == Messages.lastRecordingIncomplete(["windows", "coreGraphics"]), "macOS failed too")
        withExtendedLifetime(lock) {}
    }

    /// A marker saves a snapshot of its own, whether or not the recorder still works.
    @Test func statusDoesNotTakeAMarkerForTheRecorder() throws {
        let setup = Setup(folder: try TemporaryFolder()), fake = try FakeCLI(), now: Int64 = 1_000_000
        let lock = try RecorderLock(directory: setup.folder.journal)
        let recorded = Synthetic.snapshot(1000), next = Synthetic.snapshot(now + 1000)
        try setup.append(Synthetic.record(recorded))
        try setup.append(Synthetic.mark(now), Synthetic.record(Synthetic.snapshot(now, unavailable: ["windows"])))
        #expect(!setup.status(fake, now: now).isHealthy && setup.status(fake, now: now).text == Messages.nothingRecorded(isUnreadable: false))
        try setup.append(Synthetic.diff(recorded, next), Synthetic.record(next))
        #expect(setup.status(fake, now: now + 2000).isHealthy)
        withExtendedLifetime(lock) {}
    }

    /// A marker without a snapshot, behind which the recorder writes one.
    @Test func statusCountsTheRecordersSnapshotBehindAMarker() throws {
        let setup = Setup(folder: try TemporaryFolder())
        let lock = try RecorderLock(directory: setup.folder.journal)
        var mark = Synthetic.mark(1000)
        mark.snapshotAvailable = false
        try setup.append(mark, Synthetic.record(Synthetic.snapshot(2000)))
        #expect(setup.status(try FakeCLI()).isHealthy)
        withExtendedLifetime(lock) {}
    }

    @Test func statusPrintsNoTextFromTheJournal() throws {
        let setup = Setup(folder: try TemporaryFolder())
        let lock = try RecorderLock(directory: setup.folder.journal)
        try setup.append(Synthetic.record(Synthetic.snapshot(1000, unavailable: ["a title\n\u{1B}[31m", "windows"])))
        #expect(setup.status(try FakeCLI()).text.hasPrefix("Some data was missing in the last recording (windows, other data). "))
        withExtendedLifetime(lock) {}
    }

    @Test func statusShowsAnOutageOnlyWhileItLasts() throws {
        let setup = Setup(folder: try TemporaryFolder()), fake = try FakeCLI()
        let lock = try RecorderLock(directory: setup.folder.journal)
        func add(_ from: Int64, _ to: Int64, _ reason: String) throws {
            var gap = Synthetic.gap(from, to)
            gap.reason = reason
            try setup.append(gap, Synthetic.record(Synthetic.snapshot(to)))
        }
        try setup.append(Record(t: 900, kind: .start))
        try add(900, 1000, "app_not_running")
        #expect(setup.status(fake).isHealthy && setup.status(fake).text == Messages.connectionInterrupted)
        try add(1000, 2000, "transport_failure")
        #expect(setup.status(fake).text == Messages.connectionInterrupted)
        try add(1000, 3000, "transport_failure")
        #expect(setup.status(fake).text == Messages.recording, "it ended")
        try add(3000, 4000, "timed_out")
        let noApp = ["windows", "displays", "workspaces"]
        try setup.append(Synthetic.record(Synthetic.snapshot(4000, unavailable: noApp)))
        #expect(setup.status(fake).text == Messages.lastRecordingIncomplete(noApp), "the outage need not be the reason")
        #expect(setup.status(try FakeCLI(mode: "down")).text == Messages.noAnswer(.transport), "this check fails too")
        try setup.append(Record(t: 5000, kind: .start))
        try setup.append(Synthetic.record(Synthetic.snapshot(5000)))
        #expect(setup.status(fake).text == Messages.recording, "a new recorder")
        withExtendedLifetime(lock) {}
    }

    @Test func statusShowsUnreadableLines() throws {
        let setup = Setup(folder: try TemporaryFolder()), fake = try FakeCLI()
        let lock = try RecorderLock(directory: setup.folder.journal)
        try setup.append(Synthetic.record(Synthetic.snapshot(1000)))
        try setup.append("cut off")
        #expect(setup.status(fake).isHealthy && setup.status(fake).text == Messages.linesUnreadable(1))
        #expect(setup.status().text == Messages.linesUnreadable(1, withoutApp: true))
        #expect(setup.status(fake, now: 1_000_000).text == Messages.nothingRecorded(isUnreadable: true))
        withExtendedLifetime(lock) {}
    }

    /// OmniSpaceWM was never asked, whatever the recorder saved.
    @Test func statusSaysWhichProgramDoesNotStart() throws {
        struct Missing: OmniSpaceLocating {
            var isBundled: Bool
            func locate() -> OmniSpaceLocation? { OmniSpaceLocation(cliPath: "/Synthetic/osctl", isBundled: isBundled) }
        }
        let setup = Setup(folder: try TemporaryFolder())
        let lock = try RecorderLock(directory: setup.folder.journal)
        for (t, unavailable) in [(1000, ["windows", "displays", "workspaces"]), (2000, ["windows"]), (3000, [])] as [(Int64, [String])] {
            try setup.append(Synthetic.record(Synthetic.snapshot(t, unavailable: unavailable)))
            #expect(setup.status(Missing(isBundled: true)).text == Messages.cliNotStarted(isBundled: true))
            #expect(setup.status(Missing(isBundled: false)).text == Messages.cliNotStarted(isBundled: false))
        }
        #expect(!setup.status(Missing(isBundled: true)).isHealthy)
        withExtendedLifetime(lock) {}
    }

    /// The end of an outage, when rotation has removed its beginning.
    @Test func statusReportsNoOutageWithoutItsBeginning() throws {
        let setup = Setup(folder: try TemporaryFolder())
        let lock = try RecorderLock(directory: setup.folder.journal)
        var end = Synthetic.gap(1000, 3000)
        end.reason = "app_not_running"
        try setup.append(Synthetic.record(Synthetic.snapshot(2000)), end, Synthetic.record(Synthetic.snapshot(3000)))
        #expect(setup.status(try FakeCLI()).text == Messages.recording)
        withExtendedLifetime(lock) {}
    }

    /// The beginning of an outage is the oldest record that rotation has left.
    @Test func statusFollowsAnOutageFromTheFirstRecord() throws {
        let setup = Setup(folder: try TemporaryFolder()), fake = try FakeCLI()
        let lock = try RecorderLock(directory: setup.folder.journal)
        func add(_ from: Int64, _ to: Int64, _ reason: String) throws {
            var gap = Synthetic.gap(from, to)
            gap.reason = reason
            try setup.append(gap, Synthetic.record(Synthetic.snapshot(to)))
        }
        try add(1000, 1100, "transport_failure")
        try add(1100, 1200, "app_not_running")
        #expect(setup.status(fake).text == Messages.connectionInterrupted, "only the reason changed")
        try add(1100, 1300, "app_not_running")
        #expect(setup.status(fake).text == Messages.recording, "it ended")

        try FileManager.default.removeItem(at: setup.folder.current)
        try add(1000, 1100, "app_not_running")
        try add(1100, 1200, "app_not_running")
        #expect(setup.status(fake).text == Messages.recording, "it ended with the same reason")
        try add(1300, 1400, "app_not_running")
        #expect(setup.status(fake).text == Messages.connectionInterrupted, "a new one")
        withExtendedLifetime(lock) {}
    }

    @Test func statusSaysHowToStartTheRecorder() throws {
        let setup = Setup(folder: try TemporaryFolder()), plist = setup.agent.plist, lock = setup.folder.journal.appendingPathComponent("recorder.lock")
        #expect(setup.status(isOwnFolder: true).text == Messages.ownFolderNotUsed)
        try PropertyListSerialization.data(fromPropertyList: ["Label": LaunchAgent.label, "ProgramArguments": ["/Synthetic/osrec", "run"]], format: .xml, options: 0)
            .write(to: plist)
        #expect(setup.status().text == Messages.recorderNotRunningWithItem)
        try Data("not ours".utf8).write(to: plist)
        #expect(setup.status().text == Messages.recorderNotRunning(foreignItem: plist.path))
        for text in [Messages.recorderNotRunning, Messages.recorderNotRunningWithItem, Messages.recorderNotRunning(foreignItem: plist.path)] {
            #expect(!text.contains("not running"), "a recorder can use another folder")
        }

        // Starting would not help here.
        _ = try Journal(directory: setup.folder.journal)
        try FileManager.default.createSymbolicLink(at: lock, withDestinationURL: setup.folder.root)
        #expect(setup.status().text == JournalError.unsafeFile("recorder.lock").description)
        try Data("{\"kind\":\"mark\",\"schema\":1,\"t\":1000}\n".utf8).write(to: setup.folder.current)
        #expect(setup.status().text == Messages.oldRecordings)
        try FileManager.default.removeItem(at: setup.folder.journal)
        try FileManager.default.createSymbolicLink(at: setup.folder.journal, withDestinationURL: setup.folder.root)
        #expect(setup.status().text == JournalError.unsafeFolder("logs").description)
    }
}
