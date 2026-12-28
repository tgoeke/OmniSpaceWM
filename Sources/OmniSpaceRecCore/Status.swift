import Darwin
import Foundation

public struct Status: Equatable, Sendable {
    /// An observation older than this means that recording has stalled: the recorder writes at least every 60 seconds.
    static let staleAfterMs: Int64 = 180_000

    /// The folder comes from `OSREC_LOG_DIR`, which the login item ignores.
    var isOwnFolder: Bool
    public var recorderPid: Int32?
    public var agent: LaunchAgent.State
    public var loginItem: String
    public var app: Result<OmniSpaceVersion, OmniSpaceFailure>
    /// This check used the `osctl` of the app, not that of `OSREC_OSCTL`.
    var usesBundledCLI = true
    /// Age of the recorder's latest observation, in milliseconds. That of a marker does not show that the recorder works.
    public var lastObservationAge: Int64?
    /// Sources missing from that observation.
    public var lastMissing: [String] = []
    /// Why the recorder's subscription to OmniSpaceWM is down now.
    var outage: OmniSpaceFailure?
    public var skippedLines = 0
    /// Why the journal cannot be read.
    public var journalError: JournalError?

    public static func collect(directory: URL, isOwnFolder: Bool, agent: LaunchAgent, locator: any OmniSpaceLocating, client: OmniSpaceClient, now: Int64) -> Status {
        let location = locator.locate()
        let app = location.map(client.version) ?? .failure(.notRunning)
        var status = Status(isOwnFolder: isOwnFolder, recorderPid: RecorderLock.holder(directory: directory), agent: agent.state,
                            loginItem: agent.plist.path, app: app, usesBundledCLI: location?.isBundled ?? true)
        var outage = Outage(), followsMarker = false
        do {
            status.skippedLines = try JournalReader.forEach(in: directory) { record in
                outage.consume(record)
                // `mark` writes its own snapshot directly behind its marker.
                let isFromMarker = followsMarker && record.kind == .snapshot
                followsMarker = record.kind == .mark && record.snapshotAvailable == true
                guard record.kind == .snapshot || record.kind == .diff, !isFromMarker else { return }
                status.lastObservationAge = max(0, now - record.t)
                status.lastMissing = record.snapshot?.unavailable ?? record.diff?.unavailable ?? []
            }.total
            if status.recorderPid == nil { try Journal.check(directory) }
            status.outage = outage.reason
        } catch { status.journalError = error as? JournalError ?? .system(operation: "read", code: EIO) }
        return status
    }

    private var isStale: Bool { lastObservationAge.map { $0 > Self.staleAfterMs } ?? true }

    public var isHealthy: Bool {
        guard recorderPid != nil, case .success = app, journalError == nil, lastMissing.isEmpty else { return false }
        return !isStale
    }

    /// The first thing that is wrong, in the order in which one depends on the other.
    public var text: String {
        if let journalError { return journalError.description }
        if recorderPid == nil {
            if isOwnFolder { return Messages.ownFolderNotUsed }
            return switch agent {
            case .notInstalled: Messages.recorderNotRunning
            case .installed: Messages.recorderNotRunningWithItem
            case .foreign: Messages.recorderNotRunning(foreignItem: loginItem)
            }
        }
        if isStale { return Messages.nothingRecorded(isUnreadable: skippedLines > 0) }
        if case .failure(.notRunning) = app, !lastMissing.contains("coreGraphics") {
            return skippedLines > 0 ? Messages.linesUnreadable(skippedLines, withoutApp: true) : Messages.recordingWithoutApp
        }
        if case .failure(.cannotStart) = app { return Messages.cliNotStarted(isBundled: usesBundledCLI) }
        // The text is about this check only, because the journal does not say why a source was missing.
        if case .failure(let failure) = app, failure != .notRunning, Snapshot.lacksEverythingFromApp(lastMissing) { return Messages.noAnswer(failure) }
        if !lastMissing.isEmpty { return Messages.lastRecordingIncomplete(lastMissing) }
        if case .failure(let failure) = app { return Messages.checkNotAnswered(failure) }
        if outage != nil { return Messages.connectionInterrupted }
        return skippedLines > 0 ? Messages.linesUnreadable(skippedLines) : Messages.recording
    }
}
