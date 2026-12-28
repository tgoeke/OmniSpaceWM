import CoreGraphics
import Foundation
import OmniSpaceParkSettings

/// What a test measured.
struct ParkingResults {
    var stop: Stop?
    var windows: [TestedWindow]
    var areOwnWindows: Bool
    var appTrial: AppTrial?
    var start: [ConnectedDisplay]
    var end: [ConnectedDisplay]
    /// False if macOS did not list the displays at the end. `end` is then what it listed last.
    var isEndKnown: Bool
    /// Displays that macOS did not describe completely at the end.
    var notCompared: [String]
    var shifts: [Shift]
    var removal: Removal
    /// Nil if it never reached its place.
    var parking: ConnectedDisplay?
    /// What happened when the Mac slept.
    var sleepNotes: [String]
    /// Something that went wrong with the saved positions, or that still needs them. Its text can be empty, if other
    /// lines say what to do.
    var savedNote: Notice?
    var changedSettings: [String]
    var ended: Duration
    /// Of other applications.
    var movedWindows: [MovedWindow] = []
}

/// Of the parking display.
enum Removal {
    /// Also if there was none.
    case inTime
    /// Gone at the last look, but first seen so after the time for it.
    case late
    case stillThere
    /// Never seen gone, and macOS did not list the displays at the end.
    case unknown

    var isDone: Bool { self == .inTime || self == .late }
}

public struct ParkingReport: Equatable, Sendable {
    /// What is printed: the outcome.
    public let lines: [String]
    /// Everything that was measured. Only the log has it, if there is one.
    public let details: [String]
    public let status: Int32
    /// Nothing was started. The reasons go to the standard error.
    public let isRefusal: Bool

    public var text: String { lines.joined(separator: "\n") }
    /// Nil if there is nothing to add to `text`.
    public var detailText: String? { details.isEmpty ? nil : (["Details:"] + details).joined(separator: "\n") }
    /// For the log.
    public var logText: String { [text, detailText].compactMap(\.self).joined(separator: "\n") }

    init(lines: [String], details: [String] = [], status: Int32) {
        self.lines = lines
        self.details = details
        self.status = status
        isRefusal = status == 2
    }

    private init(_ report: ParkingReport, lines: [String], details: [String], status: Int32) {
        (self.lines, self.details, self.status, isRefusal) = (lines, details, status, report.isRefusal)
    }

    /// A list with mistakes is still what was asked for.
    private init(settings file: SettingsFile) {
        (lines, details, status, isRefusal) = (file.list, [], file.problem == nil ? 0 : 2, false)
    }

    static func refused(_ reasons: [String], _ details: [String] = []) -> ParkingReport {
        ParkingReport(lines: reasons, details: details, status: 2)
    }

    /// The whole answer of `parktest settings`, and of any command that a bad settings file stops.
    public static func withoutMac(_ command: ParkingCommand, settings file: SettingsFile) -> ParkingReport? {
        if command == .settings { return ParkingReport(settings: file) }
        guard command != .restore, let problem = file.problem else { return nil }
        return refused([problem, Messages.correctSettings])
    }

    /// No line twice.
    func adding(_ lines: [String] = [], details: [String] = [], status: Int32? = nil) -> ParkingReport {
        ParkingReport(
            self, lines: self.lines.filter { !lines.contains($0) } + lines, details: self.details + details,
            status: status ?? self.status)
    }

    /// For `parktest plan`, which only reads.
    @MainActor
    public static func plan(on mac: any ParkingMac) -> ParkingReport {
        let displays = mac.readings().last?.displays ?? []
        var lines = ["Physical displays:"]
        for display in displays.physical {
            lines.append("  \(display.name)\(display.isMain ? " (main)" : ""): \(display.state.text)")
        }
        let problem = String.problem(with: displays)
        if let place = ParkingPlace(beside: displays), problem == nil {
            lines.append(
                "The parking display would be \(place.frame.text), at the bottom right corner of \(place.neighbor.name).")
        }
        if let problem { lines.append(problem) }
        return ParkingReport(lines: lines, status: problem == nil ? 0 : 2)
    }

    init(_ results: ParkingResults) {
        let ends = results.end.arrangement
        let different = results.start.filter { ends[$0.key] != $0.state }
        let added = results.end.filter { display in !results.start.contains { $0.key == display.key } }
        let lost = results.windows.filter { $0.end != nil }
        let staying = results.windows.filter(\.canStay)
        let leftovers = results.appTrial?.leftovers ?? []
        let didStay = different.isEmpty && added.isEmpty
        let isFinal = results.removal == .inTime && results.notCompared.isEmpty
        let givenName = results.parking.flatMap { $0.hasName ? $0.name : nil }
        let hasRightName = givenName == nil || givenName == ParkingDisplay.name
        let areAllYes = results.shifts.allSatisfy(\.isOnlySleep) && didStay && lost.isEmpty && staying.isEmpty && results.savedNote == nil && isFinal && hasRightName
            && leftovers.isEmpty && results.movedWindows.isEmpty
            && results.windows.allSatisfy { ($0.hiddenSince == nil || $0.didStay) && $0.sizeOnReturn == nil }
        let isMeasured = results.appTrial?.isMeasured ?? true
        status = !areAllYes ? 1 : results.stop == nil && isMeasured ? 0 : 2
        isRefusal = false

        // Otherwise the last list is an old one, and tells nobody what to correct.
        var problems = !results.isEndKnown ? [] : different.map { ends[$0.key] == nil ? Messages.displayGone($0.name) : Messages.displayNotAsBefore($0.name) }
        if results.isEndKnown { problems += added.map { Messages.displayAdded($0.name) } }
        let stop = results.stop.map(Messages.stopped)
        if let stop { problems.append(stop.text) }
        if !results.notCompared.isEmpty { problems.append(Messages.displaysNotCompared(results.notCompared)) }
        problems += Self.lines(about: lost, areOwn: results.areOwnWindows)
        // One that is not back has its own line.
        let changed = results.windows.filter { $0.end == nil && !$0.canStay && ($0.hiddenSince != nil && !$0.didStay || $0.sizeOnReturn != nil) }
        if !changed.isEmpty { problems.append(Messages.windowChanged(changed.map(\.window.application), isOwn: results.areOwnWindows)) }
        if !results.movedWindows.isEmpty { problems.append(Messages.othersMoved(results.movedWindows.map(\.application))) }
        problems += leftovers
        if let note = results.savedNote, !note.text.isEmpty { problems.append(note.text) }
        if results.removal == .stillThere { problems.append(Messages.parkingDisplayLeft) }
        if results.removal == .late { problems.append(Messages.parkingDisplayLate) }
        if let givenName, !hasRightName { problems.append(Messages.wrongName(givenName)) }
        if results.stop == nil, !isMeasured { problems.append(Messages.notMeasured) }

        var others: [String] = []
        let returned = results.windows.count(where: \.hasReturned)
        var outcome = problems.isEmpty ? results.appTrial?.outcome ?? (returned > 0 ? Messages.hiddenAndReturned(returned) : nil) : nil
        if !staying.isEmpty { others.append(Messages.leftInView(staying.map(\.window.application))) }
        for display in results.start where !different.contains(where: { $0.key == display.key }) && results.isEndKnown && results.removal.isDone {
            let shifts = results.shifts.filter { $0.original.key == display.key && !$0.isOnlySleep }
            let wasPutBack = shifts.contains(where: \.wasPutBack)
            guard wasPutBack || [nil, .putBackFailed].contains(results.stop) && !shifts.isEmpty else { continue }
            let hasMoved = shifts.allSatisfy { $0.seen?.isOnlyMoved(from: $0.original.state) == true }
            others.append(Messages.displayIsBack(display.name, hasMoved: hasMoved, wasPutBack: wasPutBack, after: outcome))
            outcome = nil
        }
        lines = problems + [outcome?.line].compactMap(\.self) + others
        details = (stop?.details ?? []) + (results.savedNote?.details ?? [])
            + Self.details(results, different: different, ends: ends, added: added, isSame: didStay && isFinal)
    }

    /// What to do depends on why a window is not back.
    private static func lines(about lost: [TestedWindow], areOwn: Bool) -> [String] {
        guard !areOwn else { return lost.isEmpty ? [] : [Messages.testWindowNotReturned(lost.count)] }
        var (missing, hidden, elsewhere, taken, closed): ([String], [String], [String], [String], [String]) = ([], [], [], [], [])
        for window in lost {
            let name = window.window.application
            switch window.end {
            case .gone: closed.append(name)
            case .notShown: hidden.append(name)
            case .notReported: elsewhere.append(name)
            case .open where window.wasTaken && !window.selfMoves.isGivenUp: taken.append(name)
            case .open, .noAnswer, .noPlace, nil: missing.append(name)
            }
        }
        return (missing.isEmpty ? [] : [Messages.notReturned(missing)])
            + (hidden.isEmpty ? [] : [Messages.notReturnedHidden(hidden, isAgain: false)])
            + (elsewhere.isEmpty ? [] : [Messages.notReturnedElsewhere(elsewhere, isAgain: false)])
            + (taken.isEmpty ? [] : [Messages.movedByOwner(taken)]) + (closed.isEmpty ? [] : [Messages.windowClosed(closed)])
    }

    private static func details(
        _ results: ParkingResults, different: [ConnectedDisplay], ends: Arrangement, added: [ConnectedDisplay], isSame: Bool
    ) -> [String] {
        var lines: [String] = []
        if !different.isEmpty || !added.isEmpty {
            lines.append(
                "\(results.isEndKnown ? "The physical displays are" : "When macOS last listed the physical displays, they were") "
                    + "NOT the same as at the start:")
            for display in different {
                lines.append("  \(display.name): \(ends[display.key]?.text ?? "not connected")")
                lines.append("    At the start: \(display.state.text)")
            }
            lines += added.map { "  \($0.name): was not connected at the start" }
        }
        lines += results.windows.filter(\.canStay).compactMap { window in
            window.final.map { .leftInView(window.window.application, window: window.window.number, times: window.selfMoves.count, at: $0) }
        }
        lines += results.sleepNotes

        if let trial = results.appTrial {
            lines += trial.lines(wasCut: results.stop != nil)
        } else {
            lines.append("1. Did the windows stay where they were put?")
            lines += results.windows.map { "  \($0.label(isOwn: results.areOwnWindows)): \($0.stayText)" }
            lines.append("2. Did the windows return to their place, at the right size?")
            lines += results.windows.map { "  \($0.label(isOwn: results.areOwnWindows)): \($0.returnText)" }
        }
        lines.append("3. Did the physical displays stay where they were?")
        for display in results.start {
            let shifts = results.shifts.filter { $0.original.key == display.key }
            if shifts.isEmpty {
                lines.append("  \(display.name): yes\(results.removal.isDone ? "" : ", while the parking display was there")")
            }
            lines += shifts.map { "  \(display.name): no, \($0.text(ended: results.ended))" }
        }
        if isSame {
            lines.append(
                "All physical displays are the same as at the start: position, resolution and refresh rate.")
        }
        if !results.movedWindows.isEmpty {
            lines.append("macOS moved these windows, which parktest did not choose:")
            lines += results.movedWindows.map { "  \($0.text)" }
        }
        if let parking = results.parking {
            let isRight = parking.name == ParkingDisplay.name
            let name = parking.hasName
                ? "macOS listed it as \(parking.name)\(isRight ? "" : ", not as \(ParkingDisplay.name)"), "
                : "macOS gave this program no name for it. Look in System Settings > Displays during a test. It has "
            lines.append(
                "Parking display: \(name)vendor \(ParkingDisplay.vendor), product \(ParkingDisplay.product), "
                    + "serial \(parking.serial).")
        }
        if results.shifts.contains(where: \.wasPutBack) { lines.append("The put-back lasts only until parktest ends.") }
        return lines + results.changedSettings
    }
}

extension TestedWindow {
    func label(isOwn: Bool) -> String { "\(isOwn ? "Test window" : window.application) from \(home.name)" }
}

extension String {
    /// `ospark-check` reads this line in the log.
    static func leftInView(_ application: String, window: Int, times: Int, at frame: CGRect) -> String {
        "\(application) moved its window \(window) back by itself \(times) times, so it was left there. It is in view \(frame.text)."
    }

    static let notShown = "it is minimized, or its application is hidden"
    static let notReported = "The application does not report it, so it is on another Space, or closed but kept"
    static let noPlaceGiven = "macOS did not say where it is"

    /// Why no parking display can be added beside these displays.
    static func problem(with displays: [ConnectedDisplay]) -> String? {
        if let taken = displays.first(where: \.hasParkingNumbers) { return Messages.parkingDisplayExists(taken.name) }
        if let display = displays.first(where: { !$0.hasMode }) { return Messages.noResolution(display.name) }
        return ParkingPlace(beside: displays) == nil ? Messages.noDisplay : nil
    }
}

extension TestedWindow {
    fileprivate var didStay: Bool { hiddenSince != nil && !wasUnseen && drift <= 1 && changedSize == nil && seenOn.isEmpty }

    fileprivate var stayText: String {
        guard parkedAt != nil else { return "not tested" }
        guard let hiddenSince, let hiddenUntil else { return wasUnseen ? "it was \(unseenText)" : "not measured" }
        let time = "measured for \((hiddenUntil - hiddenSince).text)"
        let place = drift <= 1 ? "within 1 point of its place" : "up to \(drift.text) points from its place"
        let view = seenOn.isEmpty
            ? "no part on a physical display" : "a part of it was on \(seenOn.sorted().joined(separator: ", "))"
        let size = changedSize.map { ", its size changed from \(window.frame.size.text) to \($0.text)" } ?? ""
        return "\(didStay ? "yes" : "no"), \(place)\(size), \(view), \(time)\(wasUnseen ? ", \(end?.isGone == true ? "then" : "and for a time") it was \(unseenText)" : "")"
    }

    private var unseenText: String { end?.isGone == true ? "closed" : "closed, minimized or hidden, or macOS did not say where it was" }

    fileprivate var returnText: String {
        guard parkedAt != nil || end != nil || sizeOnReturn != nil else { return "not tested" }
        guard let sizeOnReturn else { return placeText }
        return "\(placeText). On the way back, its size was \(sizeOnReturn.text)"
    }

    private var placeText: String {
        let original = "At the start: \(window.frame.text), scale \(home.state.scale.text)x"
        guard hasReturned, let final else {
            let place = final.map { "it is \($0.text)" }
            let hasLeft = selfMoves.isGivenUp && final != nil
            switch end {
            case .notShown: return "no, \(String.notShown). \(original)"
            case .notReported: return "no, \(place ?? "it is out of reach"). \(String.notReported). \(original)"
            case .noAnswer: return "no, \(place ?? "it is not known where it is"). The application did not answer. \(original)"
            case .noPlace: return "no, \(String.noPlaceGiven). \(original)"
            case .open where final?.isWithinOnePoint(of: target) == true:
                let doubt = parkedAt != nil && !wasAskedBack
                    ? "its application did not answer the request to return it, so it can still move"
                    : "macOS did not confirm that a display shows it there"
                return "not certain, \(place ?? ""), but \(doubt). \(original)"
            case .open where hasLeft, nil where hasLeft:
                return "no, \(place ?? ""). It moved away by itself \(selfMoves.count.times("time")) after it was back. \(original)"
            case .open where wasTaken:
                return "no, \(place ?? ""). It was back, and was then moved during a click or a key press. \(original)"
            case .open, .gone, nil: return "no, \(place ?? "it was closed"). \(original)"
            }
        }
        if final.isWithinOnePoint(of: window.frame) {
            return final.isWithinOnePoint(of: target)
                ? "yes, \(final.text). \(original)"
                : "yes, \(final.text), but its display changed, so this can be another place on that display. \(original)"
        }
        return "its display changed, so it is now \(final.text). Its original place is not saved any more. \(original)"
    }
}

extension Shift {
    fileprivate func text(ended: Duration) -> String {
        let change: String
        if let seen {
            let x = seen.frame.minX - original.frame.minX
            let y = seen.frame.minY - original.frame.minY
            change = seen.isOnlyMoved(from: original.state)
                ? "moved by \(x.text) across and \(y.text) down" : "changed to \(seen.text)"
        } else {
            change = "not listed by macOS"
        }
        let cause = (step?.text ?? "while parktest was changing no display")
            + (laterStep.map { " and again \($0.text)" } ?? "")
        let time = "for \(((end ?? ended) - start).text)"
        let result = end == nil ? "and it has not gone back" : wasPutBack ? "then it was put back" : "then it went back by itself"
        return "\(change) \(cause), \(time), \(result)"
    }
}

extension DisplayStep {
    fileprivate var text: String {
        switch self {
        case .adding: "while the parking display was added"
        case .placing: "while the parking display was placed"
        case .removing: "while the parking display was removed"
        case .sleeping: "while the Mac slept or woke"
        }
    }
}

extension ConnectedDisplay.State {
    var text: String {
        let scale = pixels == .zero ? "not reported" : "\(self.scale.text)x"
        let refresh = refreshRate > 0 ? "\(CGFloat(refreshRate).text) Hz" : "refresh rate not reported"
        return "\(frame.text), scale \(scale), \(refresh)\(isMirror ? ", mirrored" : "")"
    }
}

extension CGRect {
    var text: String { "at (\(minX.text), \(minY.text)), \(size.text)" }
}

extension CGSize {
    var text: String { "\(width.text) x \(height.text) points" }
}

extension Double {
    fileprivate var text: String { CGFloat(self).text }
}

extension CGFloat {
    var text: String {
        let rounded = (self * 100).rounded() / 100
        // An application can report any number, also one that is too large for an Int.
        return Int(exactly: rounded).map(String.init) ?? "\(rounded)"
    }
}

extension Duration {
    var text: String { String(format: "%.1f seconds", inSeconds) }
    var exactText: String { String(format: "%.2f seconds", inSeconds) }
}
