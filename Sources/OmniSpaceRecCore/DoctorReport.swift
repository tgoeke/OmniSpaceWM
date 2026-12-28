import Foundation

public struct DoctorReport: Codable, Equatable, Sendable {
    /// One bundle ID, display and kind.
    public struct Group: Codable, Equatable, Sendable {
        public var kind: AnomalyKind
        public var bundleId: String?
        public var display: String?
        public var displayName: String?
        public var occurrences: Int
        public var firstSeen: Int64
        public var lastSeen: Int64
    }

    public struct Occurrence: Codable, Equatable, Sendable {
        public var anomaly: Anomaly
        public var firstSeen: Int64
        /// Before the period if the problem was then still open in checked time, but not seen again.
        public var lastSeen: Int64
        /// True when only the recorder's own anomaly record shows it, because its snapshots could not be replayed.
        public var recordedOnly: Bool
    }

    public struct Gap: Codable, Equatable, Sendable {
        public var from: Int64
        public var to: Int64
        public var reason: String
    }

    /// The 60 seconds before a marker, plus up to 2 seconds after it so that its own snapshot is included.
    public struct Marker: Codable, Equatable, Sendable {
        public var t: Int64
        public var source: String?
        public var snapshotAvailable: Bool?
        public var missing: [String]
        public var evaluatedSnapshots: Int
        public var suppressedSnapshots: Int
        public var inconclusiveSnapshots: Int
        public var windowChanges: Int
        public var workspaceSwitches: Int
        public var displayChanges: Int
        public var anomalies: [Occurrence]
        /// Seen, but not for three seconds.
        public var unconfirmed: [Anomaly]
        public var gaps: [Gap]
    }

    public var schema = 1
    public var from: Int64
    public var to: Int64
    public var firstRecord: Int64?
    public var lastRecord: Int64?
    /// Every kind is present, including those with a count of zero.
    public var counts: [String: Int]
    public var groups: [Group]
    public var occurrences: [Occurrence]
    public var markers: [Marker]
    public var gaps: [Gap]
    public var gapMs: Int64
    /// The time that was checked. The text and the exit status follow it.
    public var evaluatedMs: Int64
    public var suppressedMs: [String: Int64]
    public var inconclusiveMs: [String: Int64]
    public var evaluatedSnapshots: Int
    public var suppressedSnapshots: Int
    public var inconclusiveSnapshots: Int
    /// Window observations, not distinct windows, that could not be judged.
    public var inconclusiveWindows: Int
    /// Snapshots judged although a session condition could not be determined.
    public var unknownConditionSnapshots: Int
    /// Counted over both files, whatever the reported period.
    public var skippedLines: Int
    public var unusableDiffs: Int
    public var notes: [String]
    /// 0 no anomalies in the time that was checked, 1 anomalies, 2 insufficient data: no time was checked.
    public var exitStatus: Int32

    /// Only then is it known that the period had no layout problem.
    var coversThePeriod: Bool { evaluatedMs >= to - from }
}
