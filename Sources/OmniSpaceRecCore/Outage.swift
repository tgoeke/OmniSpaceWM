/// Follows from the journal whether the recorder's subscription to OmniSpaceWM is down, and why.
///
/// The recorder writes a gap when an outage begins or its reason changes, and another with the same reason when it ends.
/// Rotation can remove the first one. The others then begin before the journal does, and are ignored. The first one can also be
/// the oldest record that is left. It looks the same, so only a gap that begins where it ended shows that it was the first one.
struct Outage {
    private var current: (from: Int64, reason: OmniSpaceFailure)?
    private var journalStart: Int64?
    /// A gap that began before the journal does.
    private var unclear: (from: Int64, reason: OmniSpaceFailure)?
    var reason: OmniSpaceFailure? { current?.reason }

    mutating func consume(_ record: Record) {
        let journalStart = journalStart ?? record.t
        self.journalStart = journalStart
        switch record.kind {
        case .start: (current, unclear) = (nil, nil)
        case .gap:
            if record.reason == "recorder_stopped" { (current, unclear) = (nil, nil) }
            guard let reason = record.reason.flatMap(OmniSpaceFailure.init) else { return }
            if current == nil, let unclear, record.from == unclear.from { current = unclear }
            // The other gaps of an outage begin where the first one ended, unless the clock was set back meanwhile.
            guard let begin = current, record.from == begin.from || record.t < begin.from else {
                if let from = record.from, from >= journalStart { current = (record.t, reason) } else { unclear = (record.t, reason) }
                return
            }
            current = begin.reason == reason ? nil : (begin.from, reason)
            unclear = nil
        case .snapshot, .diff, .mark, .anomaly: break
        }
    }
}
