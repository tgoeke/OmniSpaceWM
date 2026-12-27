import Darwin
import Foundation

public struct Status: Equatable, Sendable {
    /// An observation older than this means that recording has stalled: the recorder writes at least every 60 seconds.
    static let staleAfterMs: Int64 = 180_000

    /// The folder is the one that the login item records into.
    var isUsualFolder: Bool
    public var recorderPid: Int32?
    public var agent: LaunchAgent.State
    public var loginItem: String
    public var app: Result<OmniSpaceVersion, OmniSpaceFailure>
    /// In milliseconds.
    public var lastObservationAge: Int64?
    /// Sources missing from the latest observation.
    public var lastMissing: [String] = []
    /// Why the recorder's subscription to OmniSpaceWM is down now.
    var outage: OmniSpaceFailure?
    public var skippedLines = 0
    /// Why the journal cannot be read.
    public var journalError: JournalError?

    public static func collect(directory: URL, agent: LaunchAgent, locator: any OmniSpaceLocating, client: OmniSpaceClient, now: Int64) -> Status {
        collect(directory: directory, isUsualFolder: Journal.isUsualFolder(directory), agent: agent, locator: locator, client: client, now: now)
    }

    static func collect(directory: URL, isUsualFolder: Bool, agent: LaunchAgent, locator: any OmniSpaceLocating, client: OmniSpaceClient, now: Int64) -> Status {
        let app = locator.locate().map(client.version) ?? .failure(.notRunning)
        var status = Status(isUsualFolder: isUsualFolder, recorderPid: RecorderLock.holder(directory: directory), agent: agent.state,
                            loginItem: agent.plist.path, app: app)
        var outage = Outage()
        do {
            status.skippedLines = try JournalReader.forEach(in: directory) { record in
                outage.consume(record)
                guard record.kind == .snapshot || record.kind == .diff else { return }
                status.lastObservationAge = max(0, now - record.t)
                status.lastMissing = record.snapshot?.unavailable ?? record.diff?.unavailable ?? []
            }.total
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
            guard isUsualFolder else { return Messages.ownFolderNotUsed }
            return switch agent {
            case .notInstalled, .installed: Messages.recorderNotRunning
            case .changed: Messages.recorderNotRunningChangedItem
            case .foreign: Messages.recorderNotRunning(foreignItem: loginItem)
            }
        }
        if isStale { return Messages.nothingRecorded(isUnreadable: skippedLines > 0) }
        switch app {
        case .failure(.notRunning):
            if !lastMissing.contains("coreGraphics") {
                return skippedLines > 0 ? Messages.linesUnreadable(skippedLines, withoutApp: true) : Messages.recordingWithoutApp
            }
        // This asks from here, and the recorder may reach OmniSpaceWM although this does not.
        case .failure(let failure):
            if lastMissing.contains("windows") { return Messages.noWindows(failure) }
            if lastMissing.isEmpty { return Messages.checkNotAnswered(failure) }
        case .success: break
        }
        if !lastMissing.isEmpty { return Messages.lastRecordingIncomplete(lastMissing) }
        if let outage { return outage == .invalidArguments ? Messages.appDoesNotFit : Messages.changesNotReported }
        return skippedLines > 0 ? Messages.linesUnreadable(skippedLines) : Messages.recording
    }
}
