import Darwin
import Foundation

public struct Status: Equatable, Sendable {
    /// An observation older than this means that recording has stalled: the recorder writes at least every 60 seconds.
    static let staleAfterMs: Int64 = 180_000

    public var recorderPid: Int32?
    public var agent: LaunchAgent.State
    public var loginItem: String
    public var app: Result<OmniSpaceVersion, OmniSpaceFailure>
    /// In milliseconds.
    public var lastObservationAge: Int64?
    /// Sources missing from the latest observation.
    public var lastMissing: [String] = []
    /// Why the journal cannot be read.
    public var journalError: JournalError?

    public static func collect(directory: URL, agent: LaunchAgent, locator: any OmniSpaceLocating, client: OmniSpaceClient, now: Int64) -> Status {
        let app = locator.locate().map(client.version) ?? .failure(.notRunning)
        var status = Status(recorderPid: RecorderLock.holder(directory: directory), agent: agent.state, loginItem: agent.plist.path, app: app)
        do {
            _ = try JournalReader.forEach(in: directory) { record in
                guard record.kind == .snapshot || record.kind == .diff else { return }
                status.lastObservationAge = max(0, now - record.t)
                status.lastMissing = record.snapshot?.unavailable ?? record.diff?.unavailable ?? []
            }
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
            return agent == .foreign ? Messages.recorderNotRunning(foreignItem: loginItem) : Messages.recorderNotRunning
        }
        if isStale { return Messages.nothingRecorded }
        if case .failure(let failure) = app { return Messages.noWindows(failure) }
        return lastMissing.isEmpty ? Messages.recording : Messages.lastRecordingIncomplete(lastMissing)
    }
}
