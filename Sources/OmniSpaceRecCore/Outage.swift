/// Follows from the journal whether the recorder's subscription to OmniSpaceWM is down, and why.
///
/// The recorder writes a gap when an outage begins or its reason changes, and another with the same reason when it ends.
struct Outage {
    private var current: (from: Int64, reason: OmniSpaceFailure)?
    var reason: OmniSpaceFailure? { current?.reason }

    mutating func consume(_ record: Record) {
        switch record.kind {
        case .start: current = nil
        case .gap:
            if record.reason == "recorder_stopped" { current = nil }
            guard let reason = record.reason.flatMap(OmniSpaceFailure.init) else { return }
            // The other gaps of an outage begin where the first one ended, unless the clock was set back meanwhile.
            guard let begin = current, record.from == begin.from || record.t < begin.from else { return current = (record.t, reason) }
            current = begin.reason == reason ? nil : (begin.from, reason)
        case .snapshot, .diff, .mark, .anomaly: break
        }
    }
}
