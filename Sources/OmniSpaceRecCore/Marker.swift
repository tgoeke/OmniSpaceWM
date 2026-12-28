import Foundation

public struct MarkResult: Equatable, Sendable {
    public var snapshotAvailable: Bool
    public var missing: [String]

    public var text: String {
        missing.isEmpty ? Messages.marked : Messages.markIncomplete(missing)
    }
}

/// Finds the snapshot that `mark` writes directly behind its marker. It shows one moment, and not that the recorder works.
struct MarkerSnapshots {
    private var isExpected = false
    /// Must see every record.
    mutating func contain(_ record: Record) -> Bool {
        defer { isExpected = record.kind == .mark && record.snapshotAvailable == true }
        return isExpected && record.kind == .snapshot
    }
}

/// `osrec mark`: a marker and an immediate full snapshot. Needs neither the recorder nor OmniSpaceWM to be running.
public enum Marker {
    /// Leaves room for process start and the journal write within the one-second limit.
    public static let queryTimeoutMs = 600

    public static func liveSnapshots(locator: any OmniSpaceLocating = RunningAppLocator()) -> Snapshotter {
        Snapshotter(locator: locator, client: OmniSpaceClient(timeoutMs: queryTimeoutMs), windowServer: CoreGraphicsSource(),
                    conditions: SessionConditions(tracksChanges: false), recordsUnmanagedWindows: true)
    }

    public static func mark(source: String?, snapshots: any SnapshotTaking, journal: any JournalAppending,
                            now: () -> Int64 = SystemClock.wallMs) throws -> MarkResult {
        let markedAt = now()
        let snapshot = snapshots.take()
        let sources = ["windows", "displays", "workspaces", "coreGraphics"]
        let result = MarkResult(snapshotAvailable: !sources.allSatisfy(snapshot.unavailable.contains), missing: snapshot.unavailable)

        var mark = Record(t: markedAt, kind: .mark)
        mark.source = source.map(label)
        mark.snapshotAvailable = result.snapshotAvailable
        mark.missing = result.missing.isEmpty ? nil : result.missing
        var records = [mark]
        if result.snapshotAvailable {
            var record = Record(t: snapshot.finishedAt, kind: .snapshot)
            record.snapshot = snapshot
            records.append(record)
        }
        _ = try journal.append(records)
        return result
    }

    /// The label is the caller's own text, so keep it short and printable.
    static func label(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }).prefix(64))
    }
}
