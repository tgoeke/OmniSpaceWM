import CoreGraphics

/// Which entry of macOS belongs to each reported window. One without a number has it from its place.
struct Matches {
    struct Match {
        var entry: Entry
        /// Another entry of its size is left over, so nobody knows which one is its own.
        var isUncertain = false
    }

    private let windows: [Application: [AppWindow]]
    private let listed: Listed?
    private let displays: [Display]
    /// The numbers of the closed windows. Their entries belong to no other window.
    private let closed: Set<Int>
    private var byPlace: [Int: Match] = [:]
    /// The numbers of the entries that were left over.
    private(set) var uncertainNumbers: Set<Int> = []
    /// Those in view, as in `WindowList`. Another entry of the size of one without a number changes nothing if it is at its place.
    private(set) var fullscreen: [Int32: [TwoPlaces]] = [:]

    /// `windows` is what the applications said at last, without the closed ones.
    init(_ windows: [Application: [AppWindow]], closed: Set<Int> = [], in listed: Listed?, on displays: [Display]) {
        (self.windows, self.closed, self.listed, self.displays) = (windows, closed, listed, displays)
        guard let listed else { return }
        let haveFullscreen = windows.filter { $0.value.contains { $0.kind == .fullscreen } }
        if !haveFullscreen.isEmpty { fullscreen = WindowList(listed.windows.filter { !closed.contains($0.number) }, reported: haveFullscreen).fullscreen }
        for (application, windows) in windows where windows.contains(where: { $0.number == nil }) {
            let list = list(of: application)
            let places = Dictionary(list.reported.map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
            for window in windows where window.number == nil && window.kind != .minimized {
                func lose(_ frame: CGRect) -> Bool { displays.lose(frame, isOrdinary: window.kind != .other) }
                let place = places[window.id]
                let others = list.unreported.filter { other in
                    guard other.looksReal(as: window), other.frame.hasSize(of: window.frame) else { return false }
                    // The report names these anyway, whatever they are.
                    if other.looksReal, displays.lose(other.frame, isOrdinary: false), listed.windows.contains(other) { return false }
                    // A toolbar is no entry of another bar that has its own.
                    if let place, window.frame.isClose(to: place.frame), isHiddenBar(other, of: application) { return false }
                    // Another window at its place can hide where this one is.
                    return place == nil || !lose(window.frame) && TwoPlaces(reported: window.frame, listed: other.frame).areApart
                }
                let other = others.first { !uncertainNumbers.contains($0.number) } ?? others.first
                if let other { uncertainNumbers.insert(other.number) }
                byPlace[window.id] = Match(entry: listed.entry(of: other?.number ?? place?.number), isUncertain: other != nil)
            }
        }
    }

    subscript(_ window: AppWindow) -> Match { byPlace[window.id] ?? Match(entry: listed?.entry(of: window.number) ?? .notKnown) }

    /// Whether an entry of its size is out of reach, and no window that is still open accounts for it.
    func isOneLeftOver(for window: AppWindow, of application: Application) -> Bool {
        list(of: application).unreported.contains {
            $0.looksReal(as: window) && $0.frame.hasSize(of: window.frame) && displays.lose($0.frame, isOrdinary: window.kind != .other)
        }
    }

    /// Whether it is exactly the hidden toolbar of a fullscreen window.
    private func isHiddenBar(_ bar: ListedWindow, of application: Application) -> Bool {
        fullscreen[application.pid]?.contains { displays.hide(TwoPlaces(reported: bar.frame, listed: bar.frame), of: $0) } ?? false
    }

    private func list(of application: Application) -> WindowList {
        let entries = ((listed?.windows ?? []) + (listed?.doubtful ?? [])).filter { $0.pid == application.pid && !closed.contains($0.number) }
        return WindowList(entries, reported: [application: windows[application] ?? []])
    }
}

/// What one reported window looks like at the end, only from what was read then.
enum LastState: Equatable, Sendable {
    /// Both places agree, and at least one of them is in reach. The place is that of macOS.
    case good(CGRect)
    /// Out of reach by both, which can still be apart.
    case lost(TwoPlaces)
    /// They are apart, and at least one of them is in reach. `isLost`: whether the other one is not.
    case split(TwoPlaces, isLost: Bool)
    /// Both agree where it is, but it is in reach with the size of only one of them. The place is that of macOS.
    case halfLost(CGRect)
    /// Closed, minimized or hidden, or nothing that anybody can see.
    case away
    /// On another Space, or behind another tab.
    case notInView
    /// Minimized or hidden for its application, but macOS lists it as open.
    case onlyListed(isLost: Bool)
    /// Closed for its application, but macOS lists its number. That then counts as a window that no application reports.
    case closedButListed
    /// The same, but macOS refuses to say whether it is open, and has it out of reach.
    case closedButDoubtful
    /// Only its application says where it is.
    case onlyReported(isSuspicious: Bool)
    /// Its application was asked and gave no answer, which the report says.
    case notRead

    /// `window` is nil if its application says that it is closed. `lastKind` is what it was before that.
    init(
        _ window: AppWindow?, lastKind: AppWindow.Kind, _ entry: Entry, inHiddenApplication isHidden: Bool, on displays: [Display],
        isHiddenBar: (TwoPlaces) -> Bool
    ) {
        guard let window else {
            self = switch entry {
            case .listed: .closedButListed
            case .doubtful(let listed) where displays.lose(listed.frame, isOrdinary: lastKind != .other): .closedButDoubtful
            default: .away
            }
            return
        }
        func lose(_ frame: CGRect) -> Bool { displays.lose(frame, isOrdinary: window.kind != .other) }
        if isHidden || window.kind == .minimized {
            self = if case .listed(let listed) = entry {
                .onlyListed(isLost: listed.looksReal(as: window) && lose(listed.frame))
            } else { .away }
            return
        }
        switch entry {
        case .notInView: self = .notInView
        case .notKnown: self = .onlyReported(isSuspicious: false)
        case .listed(let listed), .doubtful(let listed):
            let places = TwoPlaces(reported: window.frame, listed: listed.frame)
            let (isReportedLost, isListedLost) = (lose(places.reported), lose(places.listed))
            self = if !listed.looksReal(as: window) || window.kind != .ordinary && isHiddenBar(places) {
                .away
            } else if case .doubtful = entry {
                .onlyReported(isSuspicious: isReportedLost || isListedLost || places.areApart)
            } else if isReportedLost, isListedLost {
                .lost(places)
            // macOS can list a fullscreen window in reach a little aside, for example while its size changes.
            } else if places.areApart, window.kind != .fullscreen || isReportedLost || isListedLost {
                .split(places, isLost: isReportedLost || isListedLost)
            } else if isReportedLost != isListedLost,
                places.lose(window.frame.size, besides: listed.frame.size, lose) != places.lose(listed.frame.size, besides: window.frame.size, lose) {
                .halfLost(places.listed)
            } else {
                // A few points more or less at the limit decide nothing.
                .good(places.listed)
            }
        }
    }

    /// Whether only a second look can settle it.
    var isOpen: Bool {
        switch self {
        case .split, .halfLost, .onlyListed, .closedButListed, .closedButDoubtful: true
        default: false
        }
    }

    /// Whether the report has to say something because of it.
    var isBad: Bool {
        switch self {
        case .lost, .split(_, isLost: true), .halfLost, .onlyListed(isLost: true), .closedButDoubtful, .onlyReported(isSuspicious: true): true
        default: false
        }
    }
}

/// What was read at the end.
struct Evidence {
    /// The newest one.
    var list = ListAnswer()
    /// What the applications said at last. Nil for a closed window. There is no entry for one without an answer.
    var windows: [Int: AppWindow?] = [:]
    /// What each was when its application last had it, also of a closed one.
    private var kinds: [Int: AppWindow.Kind] = [:]
    /// Each from the last look at the window.
    var states: [Int: LastState] = [:]
    /// Those for which another entry of macOS can be meant.
    var uncertain: Set<Int> = []
    /// Those whose two places were the same at both looks.
    var steady: Set<Int> = []
    /// Those for which an answer was needed, but did not come in time, or that the last one did not settle.
    var unread: Set<Int> = []
    /// Those that were asked in vain.
    var silent: Set<Application> = []
    /// Those of them for which the question has ended. The other ones can still be busy with it.
    var unanswered: Set<Application> = []
    var forbidden: Set<Application> = []
    /// The newest answer, if there was a question.
    var hidden: [Application: Bool] = [:]
    /// Whether any of the lists was read while Mission Control was open.
    var sawMissionControl = false
    /// Those that macOS had in view at the first look.
    var wereInView: Set<Int> = []
    /// Whether the entry of a window without a number went to another one between the two looks.
    var isEntryGone = false

    mutating func add(_ answers: [Int: AppWindow?]) {
        windows.merge(answers) { $1 }
        kinds.merge(answers.compactMapValues { $0?.kind }) { $1 }
    }

    func lastKind(of window: AppWindow) -> AppWindow.Kind { kinds[window.id] ?? window.kind }

    /// Whether its application calls it closed or minimized.
    func isGone(_ window: AppWindow) -> Bool {
        guard let now = windows[window.id] else { return false }
        return now == nil || now?.kind == .minimized
    }

    func isHidden(_ application: Application) -> Bool { hidden[application] ?? application.isHidden }

    /// Whether the newest list says anything else about the window than the one before, so that what was known about it no longer counts.
    /// One without a number can have any entry of its application.
    func hasChanged(_ window: AppWindow, of application: Application, since earlier: Evidence) -> Bool {
        guard let newest = list.listed else { return false }
        guard let before = earlier.list.listed else { return true }
        guard window.number == nil else { return newest.entry(of: window.number) != before.entry(of: window.number) }
        return newest.entries(of: application) != before.entries(of: application)
    }

    /// `reported` with the newest answers, without the closed ones.
    func newest(_ reported: [Application: [AppWindow]]) -> [Application: [AppWindow]] {
        reported.mapValues { windows in
            windows.compactMap { window in
                guard var now = self.windows[window.id] ?? window else { return nil }
                now.number = window.number
                return now
            }
        }
    }

    func matches(_ reported: [Application: [AppWindow]], on displays: [Display]) -> Matches {
        let closed = reported.values.joined().filter { windows[$0.id] == .some(nil) }.compactMap(\.number)
        return Matches(newest(reported), closed: Set(closed), in: list.listed, on: displays)
    }

    /// By the newest list. Nil without an answer of its application.
    func state(of window: AppWindow, in application: Application, _ matches: Matches, on displays: [Display]) -> LastState? {
        guard var now = windows[window.id] else { return nil }
        now?.number = window.number
        return LastState(now, lastKind: lastKind(of: window), matches[now ?? window].entry, inHiddenApplication: isHidden(application), on: displays) { places in
            matches.fullscreen[application.pid]?.contains { displays.hide(places, of: $0) } ?? false
        }
    }
}

/// What the run did with a window before the last look, and what was known about it then.
struct Past: Sendable {
    var outcome: Outcome?
    /// Where it was before its move, if it was read again after that, and where it was then.
    var landed: (before: CGRect, after: CGRect)?
    /// Where that should have taken it, and the usable area there.
    var target: (place: CGRect, area: CGRect)?
    /// Whether it was in reach then.
    var wasBroughtBack = false
    /// Whether it was out of reach at the first look, by at least one of its places.
    var wasLost = false
    var wasInView = true
    /// Its two places were apart twice, and it was to be moved because of that.
    var isMisplaced = false
    /// Something was not right with its two places already, or it was left alone just before its move.
    var wasDoubted = false
    var wasDialogApart = false
    var wasAmongMany = false
    var wasInMotion = false
}

/// What the report says about a reported window.
struct Verdict: Equatable, Sendable {
    enum Misplaced: Sendable { case now, before }

    var outcome: Outcome?
    /// Something could not be checked.
    var isIncomplete = false
    /// Whether the report says that the window may be invisible, or may have been.
    var misplaced: Misplaced?

    /// `window` is the newest answer of its application. `isSteady`: whether both places were the same at the second look. `isUncertain`:
    /// whether another window can be meant.
    init(_ state: LastState, _ window: AppWindow, _ past: Past, isSteady: Bool, isUncertain: Bool, isHiddenNow: Bool, isDryRun: Bool) {
        outcome = past.outcome
        /// Whether nobody knows if a misplaced one is right now.
        var isUnknown = false
        switch state {
        case .good(let place), .halfLost(let place):
            if let newest = Self.outcome(at: [place, window.frame], past) {
                outcome = newest
            // Its application took it back. At any other place in reach, somebody can have taken it there.
            } else if let landed = past.landed, TwoPlaces(reported: landed.after, listed: place).areApart {
                if place.isClose(to: landed.before) { outcome = .stuck } else if outcome == .stuck, !past.wasBroughtBack { outcome = nil }
            }
            if case .halfLost = state { isIncomplete = outcome != .toMove }
        // It is not moved, whatever it was before, so the report only says that something was not checked.
        case .lost where window.kind == .fullscreen, .split where window.kind == .fullscreen: isIncomplete = true
        case .lost(let places) where past.isMisplaced && past.landed != nil && places.areApart: outcome = .wrongPosition
        case .lost where window.kind == .other: outcome = .dialog
        case .lost where outcome == nil && past.wasLost && past.landed == nil: isIncomplete = true
        case .lost: if outcome == nil || past.wasBroughtBack { outcome = .nowLost }
        // Somebody is dragging it, so it can be seen.
        case .split(_, let isLost) where !isSteady:
            isUnknown = past.landed != nil || past.isMisplaced && !past.wasInMotion
            isIncomplete = isUnknown || isLost
        case .split where isUncertain: (isUnknown, isIncomplete) = (true, true)
        case .split:
            let wasWrong = past.isMisplaced || past.landed != nil || past.wasDoubted
            if past.wasDialogApart || wasWrong && !isDryRun { outcome = .wrongPosition } else { isIncomplete = outcome != .toMove }
        case .away, .closedButListed: break
        case .notInView:
            isUnknown = past.landed != nil && past.wasInView && !isHiddenNow
            isIncomplete = isUnknown
        case .closedButDoubtful: isIncomplete = true
        case .onlyListed(let isLost): if isLost { outcome = .nowLost }
        case .onlyReported(let isSuspicious):
            isUnknown = true
            isIncomplete = isSuspicious || past.landed != nil || past.isMisplaced
        case .notRead:
            isUnknown = true
            isIncomplete = past.isMisplaced
        }
        // For a fullscreen one, the places mean nothing. The message can only say why it was moved.
        if window.kind == .fullscreen {
            if past.isMisplaced, past.landed != nil { misplaced = .before }
            return
        }
        var (isSplit, isMoving) = (false, false)
        if case .split = state { (isSplit, isMoving) = (isSteady, !isSteady) }
        if past.wasAmongMany, isDryRun, isSplit { misplaced = .now }
        // One that somebody is dragging can be seen. Or it was apart only because of that, as far as is known.
        guard past.isMisplaced, !past.wasInMotion, !isMoving, outcome != .wrongPosition else { return }
        misplaced = isUnknown || isDryRun ? .now : .before
    }

    /// Whether it has the right size now, or no longer, by both of its places. Nil if that is as it was, or if somebody took it elsewhere.
    private static func outcome(at frames: [CGRect], _ past: Past) -> Outcome? {
        guard let (place, area) = past.target, let landed = past.landed else { return nil }
        let isThere = frames.allSatisfy { $0.hasOrigin(of: place) }
        if isThere || past.outcome == .misfit, frames.allSatisfy({ $0.fits(place, in: area) }) { return .moved }
        guard isThere, !frames.contains(where: { $0.fits(place, in: area) }) else { return nil }
        // Somebody can have changed its size since, and it is still wholly in view.
        if past.outcome == .moved, frames.allSatisfy({ $0.isInside(area) }) { return nil }
        return frames.contains { $0.isClose(to: landed.before) } ? .stuck : .misfit
    }
}
