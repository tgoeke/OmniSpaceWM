/// Follows from the journal whether the recorder's subscription to OmniSpaceWM is down, and why.
///
/// The recorder writes a gap when an outage begins or its reason changes, and another with the same reason when it ends.
/// Rotation can remove the first one. The others then begin before the journal does, and are ignored.
struct Outage {
    private var current: (from: Int64, reason: OmniSpaceFailure)?
    private var journalStart: Int64?
    var reason: OmniSpaceFailure? { current?.reason }

    mutating func consume(_ record: Record) {
        let journalStart = journalStart ?? record.t
        self.journalStart = journalStart
        switch record.kind {
        case .start: current = nil
        case .gap:
            if record.reason == "recorder_stopped" { current = nil }
            guard let reason = record.reason.flatMap(OmniSpaceFailure.init) else { return }
            // The other gaps of an outage begin where the first one ended, unless the clock was set back meanwhile.
            guard let begin = current, record.from == begin.from || record.t < begin.from else {
                if let from = record.from, from >= journalStart { current = (record.t, reason) }
                return
            }
            current = begin.reason == reason ? nil : (begin.from, reason)
        case .snapshot, .diff, .mark, .anomaly: break
        }
    }
}
