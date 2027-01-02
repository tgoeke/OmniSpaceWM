import CoreGraphics
import Foundation
import OmniSpaceParkSettings

/// The settings of the group `rescue`, which says what each one is for. Times are measured from the
/// start of the run.
public struct Limits: Sendable {
    /// For one request to an application.
    public var request: Duration
    /// A slow application must leave time to move the windows of the others.
    var reading: Duration
    var moving: Duration
    var whole: Duration
    /// Before the second look at a window whose two places are apart.
    var secondLook: Duration
    var settle: Duration
    /// At least this long for a window list, even after an application used up the time.
    var lastLook: Duration
    /// For macOS to say whether Mission Control is open, after half of the time for the moves.
    var missionControl: Duration
    /// Between two looks at whether the displays have changed.
    var displayLook: Duration
    /// How much longer all of this may take while a slow application still answers.
    var extraTime: Duration
    /// Ends a run in which macOS itself does not answer.
    public var watchdog: Duration

    public init(_ settings: Settings) {
        request = settings.time(.rescueRequest)
        reading = settings.time(.rescueReading)
        moving = settings.time(.rescueMoving)
        whole = settings.time(.rescueWhole)
        secondLook = settings.time(.rescuePauseBeforeSecondLook)
        settle = settings.time(.rescuePauseBeforeLastLook)
        lastLook = settings.time(.rescueLastWindowList)
        missionControl = settings.time(.rescueMissionControlAnswer)
        displayLook = settings.time(.rescuePauseBetweenDisplayLooks)
        extraTime = settings.time(.rescueExtraTime)
        watchdog = settings.time(.rescueMacOSDoesNotAnswer)
    }
}

/// One run of `gather-windows`.
public struct Gather: Sendable {
    let options: GatherOptions
    let limits: Limits
    let start: ContinuousClock.Instant
    let extra: ExtraTime
    private let isAtTerminal: Bool
    /// For a test that must know which list of macOS is the first one that decides.
    var beforeLastLook: @Sendable () -> Void = {}

    /// `isAtTerminal`: whether somebody sees the list of the permission if it opens.
    public init(_ options: GatherOptions, limits: Limits, start: ContinuousClock.Instant, isAtTerminal: Bool = false) {
        self.options = options
        self.limits = limits
        self.start = start
        self.isAtTerminal = isAtTerminal
        extra = ExtraTime(limits)
    }

    /// For whoever ends a run in which macOS itself does not answer. Waits longer while a slow application still answers.
    public func waitForWatchdog() { extra.wait(until: start + limits.watchdog) }

    /// `mayBeSaved`: whether `parktest` may still need its saved positions.
    public func run(mayBeSaved: @autoclosure () -> Bool = false, on mac: any Mac) -> Report {
        // First, because `displays` was read already.
        let changes = DisplayChanges(mac)
        changes.watch(every: limits.displayLook)
        defer { changes.stop() }
        let mayBeSaved = mayBeSaved()
        // Without an answer, the run goes on. A late start must not skip this.
        let before = runTogether([0], until: .now + limits.request) { _ in mac.windowsAtTheStart() }[0] ?? nil
        if before?.isMissionControlOpen == true { return .missionControlIsOpen }
        guard mac.isTrusted else {
            let answer = mac.canNameApplications ? mac.list(until: messageEnd) : ListAnswer()
            if answer.isMissionControlOpen == true { return .missionControlIsOpen }
            // The places mean nothing if the displays are others now.
            let windows = runTogether([0], until: messageEnd) { _ in changes.wereSeen() }[0] == false ? answer.listed?.windows : nil
            let toAllow = applicationsToAllow(among: mac.applications, windows ?? [], on: mac)
            return .noPermission(
                terminal: terminalName(on: mac), for: toAllow.named(namesInSettings(of: toAllow, on: mac)), canNameApplications: mac.canNameApplications,
                listIsOpen: openList(for: toAllow, isTrusted: false, on: mac))
        }
        let managers = mac.applications.windowManagers
        if !options.force, !managers.isEmpty { return .areRunning(managers) }
        guard let target = mac.displays.target else { return .noDisplay }

        guard let first = look(at: mac, target: target, before: before?.windows) else { return .missionControlIsOpen }
        var (findings, seen) = (first.findings, first.seen)
        let moves = first.moves
        if !options.dryRun {
            let mover = Mover(
                mac: mac, changes: changes, displays: mac.displays, target: target, all: options.all,
                usualEnd: start + limits.moving, extra: extra, roundTime: limits.moving - limits.reading, settle: limits.settle,
                request: limits.request, missionControl: limits.missionControl)
            let landings = mover.run(moves)
            // Read once, because a slow application can still add to it.
            let forbidden = mover.forbidden
            findings.forbidden.formUnion(forbidden)
            findings.unchecked += forbidden
            for move in moves {
                let id = move.window.id
                if let landing = landings[id] {
                    if case .skipped(let choice) = landing { findings.count(choice) }
                    if landing == .skipped(.leave) { seen.skipped.insert(id) }
                    if case .at(_, let asked) = landing { (seen.landed[id], seen.targets[id]) = (move.window.frame, (asked, target.usable)) }
                    seen.outcomes[id] = landing.outcome(of: move, on: target)
                } else if !forbidden.contains(move.application) {
                    seen.outcomes[id] = .unconfirmed
                } else if mover.changed.contains(id) {
                    seen.outcomes[id] = .mayHaveMoved
                } else if mac.canNameApplications, !move.application.canBeAllowed {
                    seen.outcomes[id] = .notReported
                }
            }
            seen.update(landings)
            for (id, landing) in landings {
                if landing == .notCompared { seen.notCompared.insert(id) }
            }
            if moves.contains(where: { $0.suspect == nil && landings[$0.window.id] == .notCompared }) { seen.isAnyNotCompared = true }
            // It could be right otherwise.
            if mover.uncorrected.contains(where: { [.stuck, .misfit].contains(seen.outcomes[$0]) }) { seen.isAnyNotCompared = true }
            seen.notInView.subtract(mover.inView)
            seen.inMotion = mover.inMotion
            seen.requested = mover.changed
        }
        beforeLastLook()
        lookAgain(at: mac, changes, seen, &findings)
        findings.mayBeSaved = mayBeSaved
        if !findings.forbidden.isEmpty {
            (findings.terminal, findings.canNameApplications) = (terminalName(on: mac), mac.canNameApplications)
            findings.namesInSettings = namesInSettings(of: findings.toAllow, on: mac)
            findings.listIsOpen = openList(for: findings.toAllow, isTrusted: true, on: mac)
            // All of this took time too.
            if !findings.displaysChanged, haveChanged(changes) { keepOnlyMoves(seen, &findings) }
        }
        return Report(findings, options: options, targetIsMain: target.isMain)
    }

    /// For the last questions. The run ends before the watchdog, which waits at least this long.
    private var lastEnd: Instant { min(wholeEnd, .now) + limits.lastLook }

    private func haveChanged(_ changes: DisplayChanges) -> Bool {
        runTogether([0], until: lastEnd) { _ in changes.wereSeen() }[0] ?? true
    }

    /// Every place was compared with the old displays. So only what the run did counts.
    private func keepOnlyMoves(_ seen: Seen, _ findings: inout Findings) {
        findings.displaysChanged = true
        findings.lost = 0
        (findings.misplaced, findings.wereMisplaced, findings.sawLostWindow) = ([], [], false)
        // An open list needs its explanation.
        if !findings.listIsOpen { findings.toAllow = [] }
        findings.outcomes = [:]
        let done = seen.outcomes.filter { seen.requested.contains($0.key) }
        findings.add(done.mapValues { $0 == .moved || $0 == .mayHaveMoved ? $0 : .unconfirmed }, of: seen.reported)
    }

    private var wholeEnd: Instant { start + limits.whole + extra.used }

    /// For what is only read for the message. Nothing of that is asked after the whole time.
    private var messageEnd: Instant { min(wholeEnd, .now + limits.request) }

    /// A later end for a slow application. Nil if none of those that are left has given an answer within the time of one request.
    /// `answers` has the moment of the last one.
    private func goOn(after usual: Instant, for left: Set<Application>, _ answers: [Application: Instant]) -> Instant? {
        let now = Instant.now
        guard isAnyAnswering(left, answers) else { return nil }
        let end = extra.extend(usual, to: now + limits.request)
        return end > now ? end : nil
    }

    private func isAnyAnswering<Key: Hashable>(_ left: Set<Key>, _ answers: [Key: Instant]) -> Bool {
        left.contains { answers[$0].map { $0 + limits.request > .now } ?? false }
    }

    /// Nil also if the disk is too slow, because windows can have moved already and the result must say so.
    private func terminalName(on mac: any MacReader) -> String? {
        runTogether([0], until: messageEnd) { _ in mac.terminalName }[0] ?? nil
    }

    private func namesInSettings(of applications: [Application], on mac: any MacReader) -> [Int32: String] {
        runTogether(Array(Set(applications.map(\.pid))), until: messageEnd) { pid in
            applications.first { $0.pid == pid }.flatMap(mac.nameInSettings)
        }.compactMapValues(\.self)
    }

    /// The only place that decides whether the list of the permission opens, and says whether it did. If nothing is
    /// allowed yet, it always does, also for a dry run, unless the time is over.
    private func openList(for toAllow: [Application], isTrusted: Bool, on mac: any MacReader) -> Bool {
        guard isAtTerminal, !isTrusted || !options.dryRun && !toAllow.isEmpty else { return false }
        return runTogether([0], until: wholeEnd) { _ in mac.openPermissionList() }[0] ?? false
    }

    /// Those with a window that this run would move, as far as the list of macOS shows it: it does not tell dialogs and
    /// fullscreen windows from others. macOS lists the windows without the permission.
    private func applicationsToAllow(
        among applications: [Application], _ windows: [ListedWindow], isHidden: (Application) -> Bool = \.isHidden, on mac: any MacReader
    ) -> [Application] {
        guard mac.canNameApplications else { return [] }
        return applications.filter { application in
            application.canBeAllowed && windows.contains { wouldMove($0, of: application, isHidden(application), on: mac) != nil }
        }
    }

    /// Whether it is out of reach. Nil if this run would not move it. The list of macOS does not say its kind.
    private func wouldMove(
        _ listed: ListedWindow, as window: AppWindow? = nil, of application: Application, _ isHidden: Bool, on mac: any MacReader
    ) -> Bool? {
        guard let target = mac.displays.target, listed.pid == application.pid, listed.looksReal(as: window) else { return nil }
        let window = AppWindow(id: 0, kind: window?.kind ?? .ordinary, frame: listed.frame)
        let choice = Choice(
            window, inHiddenApplication: isHidden, displays: mac.displays, target: target, all: options.all)
        return if case .move(let isLost) = choice { isLost } else { nil }
    }

    /// What the first look saw, to compare with the last one.
    private struct Seen {
        var reported: [Application: [AppWindow]]
        var listed: [ListedWindow]
        /// Their numbers.
        var known: Set<Int>
        /// The numbers of the open windows that were out of reach at the first look, by at least one of their two places.
        var lost: Set<Int> = []
        /// The numbers of those that an application reported at the first look, as far as is known. They count on any layer for the
        /// whole run, also if it no longer reports them.
        var wereReported: Set<Int> = []
        /// The windows that were there before their application was read, and that it cannot mean, as far as is known. By their numbers.
        /// If it does not report one that was partly behind the Dock, for example, it belongs there.
        var helpers: [Int: ListedWindow] = [:]
        /// Those that were asked to move. By `id`.
        var requested: Set<Int> = []
        /// The number of each reported window that is in `listed`, by its `id`.
        var numbers: [Int: Int]
        /// Those whose own number was only found by their place. By `id`.
        var guessed: Set<Int> = []
        var outcomes: [Int: Outcome] = [:]
        /// Those whose two places were apart at the first look, unless the second one settled it. By `id`.
        var suspects: [Int: MisplacedWindow] = [:]
        /// Those of them whose two places were still apart then.
        var misplaced: [MisplacedWindow] = []
        /// Where those were before their move that were read again after it.
        var landed: [Int: CGRect] = [:]
        /// Where they should have gone, and the usable area there.
        var targets: [Int: (place: CGRect, area: CGRect)] = [:]
        /// Those of the suspects that were not moved, because macOS did not say where they are.
        var notCompared: Set<Int> = []
        /// Those of the misplaced ones that were moving just before they were to be moved.
        var inMotion: Set<Int> = []
        /// Those whose two places were still apart at the second look, but too many others were too. By `id`.
        var amongMany: Set<Int> = []
        /// The dialogs whose two places were apart at the first look, unless that seemed to be a view of macOS. By `id`.
        var apartDialogs: Set<Int> = []
        /// Those that macOS did not list as open here at the first look, for example because they are on another Space. By `id`.
        var notInView: Set<Int> = []
        /// Those that were not moved, because they were in reach just before that. By `id`.
        var skipped: Set<Int> = []
        /// Those that were closed or on another Space at the second look. They are not moved. By `id`.
        var leftOut: Set<Int> = []
        /// The applications that did not give all of their windows in time.
        var partly: Set<Application> = []
        /// Whether the two places of a window could not be compared, or not for a second time.
        var isAnyNotCompared = false

        var all: [(application: Application, window: AppWindow)] { reported.flatMap { application, windows in windows.map { (application, $0) } } }

        /// Whether nobody knows if the window was moved. The report says so.
        func isUnsettled(_ window: AppWindow) -> Bool {
            switch outcomes[window.id] {
            case .unconfirmed, .mayHaveMoved: true
            default: false
            }
        }

        /// Whether it was read after its move, and macOS lists it there. `match` is from that place.
        func isConfirmed(_ window: AppWindow, by match: Matches.Match, on displays: [Display]) -> Bool {
            guard landed[window.id] != nil, suspects[window.id] == nil, displays.reach(window.frame) else { return false }
            guard case .listed(let listed) = match.entry, !match.isUncertain else { return false }
            return displays.reach(listed.frame) && !TwoPlaces(reported: window.frame, listed: listed.frame).areApart
        }

        /// What is known about the windows with a number, also about those that are closed now.
        func lastKinds(_ evidence: Evidence) -> [Int: AppWindow.Kind] {
            Dictionary(all.compactMap { _, window in window.number.map { ($0, evidence.lastKind(of: window)) } }, uniquingKeysWith: { first, _ in first })
        }

        func past(of window: AppWindow, _ evidence: Evidence, on displays: [Display]) -> Past {
            var past = Past(outcome: outcomes[window.id])
            past.landed = landed[window.id].map { ($0, window.frame) }
            past.target = targets[window.id]
            past.wasBroughtBack = past.landed != nil && !displays.lose(window.frame)
            past.wasLost = (window.number ?? numbers[window.id]).map(lost.contains) ?? false
            past.wasInView = !notInView.contains(window.id) || evidence.wereInView.contains(window.id)
            past.isMisplaced = misplaced.contains { $0.id == window.id }
            past.wasDoubted = suspects[window.id] != nil || skipped.contains(window.id)
            past.wasDialogApart = apartDialogs.contains(window.id)
            past.wasAmongMany = amongMany.contains(window.id)
            past.wasInMotion = inMotion.contains(window.id)
            return past
        }

        /// A number that was only found by its place says nothing at the end, except for a window that was moved.
        mutating func forgetGuesses() {
            for (application, windows) in reported {
                for (index, window) in windows.enumerated() where guessed.contains(window.id) && landed[window.id] == nil {
                    reported[application]?[index].number = nil
                }
            }
        }

        /// `window` is what a newer look found.
        mutating func update(_ suspect: MisplacedWindow, _ window: AppWindow) {
            // Its place in the first list is old now.
            listed.removeAll { $0.number == suspect.number }
            guard let index = reported[suspect.application]?.firstIndex(where: { $0.id == window.id }) else { return }
            reported[suspect.application]?[index].kind = window.kind
            reported[suspect.application]?[index].frame = window.frame
        }

        /// The last look finds out whether it is back.
        mutating func leaveOut(_ gone: MisplacedWindow) {
            leftOut.insert(gone.id)
            notInView.insert(gone.id)
            listed.removeAll { $0.number == gone.number }
        }

        mutating func update(_ landings: [Int: Landing]) {
            // The first list says nothing about these any more.
            let landed = Set(landings.keys.compactMap { numbers[$0] })
            listed.removeAll { landed.contains($0.number) }
            reported = reported.mapValues { windows in
                windows.map { window in
                    var window = window
                    switch landings[window.id] {
                    case .at(let frame, _): window.frame = frame
                    case .skipped(.other), nil: break
                    // It was not moved because of Mission Control, and can still be where it was.
                    case .notCompared: break
                    // It is in view, hidden or closed now, and its place is not known. So only its number can
                    // tell it from another window, as for a minimized one.
                    case .closed, .skipped, .inMotion: window.kind = .minimized
                    }
                    return window
                }
            }
        }
    }

    /// Nil if Mission Control was opened meanwhile. Nothing was moved then. `before` is from before the applications are read, if macOS answered
    /// in time.
    private func look(at mac: any MacReader, target: Display, before: [ListedWindow]?) -> (findings: Findings, moves: [Move], seen: Seen)? {
        let applications = mac.applications
        let end = start + limits.reading
        let read = Shared<[Application: Result<[AppWindow], NoAnswer>]>([:])
        /// What each application has given so far.
        let soFar = Shared<[Application: [AppWindow]]>([:])
        let answeredAt = Shared<[Application: Instant]>([:])
        /// Those that were asked for the number of every window.
        let numbered = Shared<Set<Application>>([])
        let isOver = Shared(false)
        _ = runTogether(
            applications, until: end, extend: { left in goOn(after: end, for: left, answeredAt.value.withLock { $0 }) }
        ) { application in
            func note(_ answer: Result<[AppWindow], NoAnswer>) { read.value.withLock { $0[application] = answer } }
            do throws(NoAnswer) {
                // It is asked after each answer, also after one that gives no window.
                func goesOn() -> Bool {
                    answeredAt.value.withLock { $0[application] = .now }
                    return !isOver.value.withLock { $0 }
                }
                try mac.readWindows(of: application, while: goesOn) { window in soFar.value.withLock { $0[application, default: []].append(window) } }
                var windows = soFar.value.withLock { $0[application] ?? [] }
                // A slow application must not lose its windows because of their numbers.
                note(.success(windows))
                for index in windows.indices {
                    guard .now < end, !isOver.value.withLock({ $0 }) else { return }
                    windows[index].number = try mac.number(of: windows[index].id)
                    note(.success(windows))
                }
                numbered.value.withLock { _ = $0.insert(application) }
            } catch { note(.failure(error)) }
        }
        isOver.value.withLock { $0 = true }
        // First these, because a slow application can still add to both. `answers` then has all of their numbers.
        let allNumbered = numbered.value.withLock { $0 }
        let answers = read.value.withLock { $0 }
        var reported = answers.compactMapValues { try? $0.get() }
        let answer = mac.list(until: lastAnswer)
        if answer.isMissionControlOpen == true { return nil }
        let listed = answer.listed?.windows

        var findings = Findings()
        findings.hasWindowList = answer.listed?.isComplete ?? false
        findings.forbidden = Set(
            answers.compactMap { if case .failure(let error) = $1, error.isForbidden { $0 } else { nil } })
        let silent = applications.filter { reported[$0] == nil && mac.isRunning($0) }
        // The windows of a slow application that were read in time can still be moved.
        let partly = soFar.value.withLock { soFar in
            soFar.filter { silent.contains($0.key) && !findings.forbidden.contains($0.key) }
        }
        // Many background helpers never answer, and have no window to lose.
        findings.unchecked = silent.filter { !$0.isBackground || partly[$0] != nil || answer.owners?.contains($0.pid) ?? true }
        reported.merge(partly) { all, _ in all }

        let list = WindowList(listed ?? [], reported: reported)
        let numbers = Dictionary(list.reported.map { ($1.id, $0.number) }, uniquingKeysWith: { first, _ in first })
        // An application that does not give the number of a window has it from its place, if no other one is there. One that has
        // just closed can be missing in the list.
        var guessed: Set<Int> = []
        for application in reported.keys {
            for index in reported[application, default: []].indices {
                guard let window = reported[application]?[index], window.number == nil, let number = numbers[window.id] else { continue }
                let isAlone = list.all.count { $0.pid == application.pid && $0.frame.isClose(to: window.frame) } == 1
                    && reported[application, default: []].count { $0.kind != .minimized && $0.frame.isClose(to: window.frame) } == 1
                guard isAlone else { continue }
                reported[application]?[index].number = number
                guessed.insert(window.id)
            }
        }
        var seen = Seen(reported: reported, listed: listed ?? [], known: Set((listed ?? []).map(\.number)), numbers: numbers)
        seen.guessed = guessed
        seen.partly = Set(partly.keys)
        for (application, windows) in reported {
            // Without a number, a window can have any entry of its size.
            let unnumbered = windows.filter { $0.number == nil || guessed.contains($0.id) }
            // The first list has to do if there is none from before.
            for listed in before ?? list.all where listed.pid == application.pid && !unnumbered.contains(where: { $0.frame.hasSize(of: listed.frame) }) {
                seen.helpers[listed.number] = listed
            }
        }
        for (application, windows) in reported {
            // Without a number, it can be any of its size, because another one can be at its place.
            seen.wereReported.formUnion(list.all.filter { listed in
                listed.pid == application.pid && windows.contains { window in
                    let number = guessed.contains(window.id) ? nil : window.number
                    let isSame = number.map { $0 == listed.number }
                        ?? (window.kind != .minimized && window.frame.hasSize(of: listed.frame))
                    return isSame && listed.looksReal(as: window)
                }
            }.map(\.number))
        }
        // Also those that macOS did not list then, such as a minimized one.
        seen.wereReported.formUnion(reported.values.joined().filter { !guessed.contains($0.id) }.compactMap(\.number))
        seen.lost = Set(list.all.filter { ($0.looksReal || seen.wereReported.contains($0.number)) && mac.displays.lose($0.frame) }.map(\.number))
        for (application, windows) in reported where !application.isHidden {
            seen.lost.formUnion(windows.filter { $0.kind == .ordinary && mac.displays.lose($0.frame) }.compactMap(\.number))
        }

        if let listed = answer.listed {
            let known = Set(list.reported.map(\.window.id) + WindowList(listed.doubtful, reported: reported).reported.map(\.window.id))
            for (application, windows) in reported {
                // Without a number, it can be any of its size, because another one can be at its place. So macOS must have answered for all.
                let others = (list.all + listed.doubtful).filter { $0.pid == application.pid }
                seen.notInView.formUnion(windows.filter { window in
                    guard window.number == nil else { return listed.entry(of: window.number) == .notInView }
                    return listed.isComplete && !known.contains(window.id)
                        && !others.contains { $0.looksReal(as: window) && $0.frame.hasSize(of: window.frame) }
                }.map(\.id))
            }
        }
        // The last list can be complete, but it is too late to compare the places then.
        if answer.listed?.isComplete != true {
            seen.isAnyNotCompared = reported.contains { application, windows in
                !application.isHidden && windows.contains { $0.kind == .ordinary && numbers[$0.id] == nil }
            }
        }
        // One that was read only partly is named for that.
        let complete = reported.filter { partly[$0.key] == nil }
        // There was no time for the numbers, and another window at its place can hide where macOS lists this one, also if its number
        // was guessed from that.
        let isAnyWithoutNumber = complete.contains { application, windows in
            !allNumbered.contains(application) && !application.isHidden
                && windows.contains { ($0.number == nil || guessed.contains($0.id)) && [.ordinary, .other].contains($0.kind) }
                && list.unreported.contains {
                    $0.pid == application.pid && $0.canBeDialog && seen.helpers[$0.number] == nil && !mac.displays.lose($0.frame, isOrdinary: false)
                }
        }
        if isAnyWithoutNumber { seen.isAnyNotCompared = true }
        findMisplaced(in: list, on: mac, &findings, &seen)
        let misplaced = Set(seen.misplaced.map(\.id))

        let places = Dictionary(list.reported.map { ($1.id, $0.frame) }, uniquingKeysWith: { first, _ in first })
        var chosen: [(application: Application, window: AppWindow)] = []
        for application in applications {
            for window in seen.reported[application] ?? [] where !seen.leftOut.contains(window.id) {
                let choice = misplaced.contains(window.id) ? .move(isLost: true) : Choice(
                    window, inHiddenApplication: application.isHidden, displays: mac.displays, target: target,
                    all: options.all)
                if choice == .move(isLost: true), !options.all, seen.suspects[window.id] == nil, let place = places[window.id],
                    TwoPlaces(reported: window.frame, listed: place).agreeInReach(on: mac.displays) { continue }
                if case .move(let isLost) = choice {
                    if isLost { findings.lost += 1 }
                    chosen.append((application, window))
                    if options.dryRun { seen.outcomes[window.id] = .toMove }
                } else {
                    findings.count(choice)
                }
            }
        }

        // Back to front, so that each window leaves the title bar of the one behind it in view.
        let depths = list.depths
        chosen.sort { depths[$0.window.id] ?? .max > depths[$1.window.id] ?? .max }
        var placement = Placement(area: target.usable)
        let moves = chosen.map {
            Move(
                application: $0.application, window: $0.window, target: placement.place($0.window.frame.size),
                suspect: seen.suspects[$0.window.id], isMisplaced: misplaced.contains($0.window.id))
        }
        return (findings, moves, seen)
    }

    /// Notes those whose two places are apart, and that did not move until a second look. For the others, that look is
    /// newer than the first one.
    private func findMisplaced(in list: WindowList, on mac: any MacReader, _ findings: inout Findings, _ seen: inout Seen) {
        let applications = Dictionary(mac.applications.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let compared = list.reported.compactMap { listed, window -> MisplacedWindow? in
            guard window.kind == .ordinary, listed.looksReal(as: window), let application = applications[listed.pid], !application.isHidden
            else { return nil }
            return MisplacedWindow(
                application: application, id: window.id, number: listed.number, places: TwoPlaces(reported: window.frame, listed: listed.frame))
        }
        let suspects = compared.filter(\.places.areApart)
        // There must be time left to move the windows.
        let looks = lookOnceMore(at: suspects, on: mac, until: start + limits.moving - limits.request - limits.settle)
        let apart = zip(suspects, looks).compactMap { suspect, look in if case .apart = look { suspect } else { nil } }
        let isView = isViewOfMacOS(apart: apart, ofCompared: compared.count)
        let dialogs = list.reported.compactMap { listed, window -> MisplacedWindow? in
            guard window.kind == .other, listed.looksReal(as: window), let application = applications[listed.pid], !application.isHidden
            else { return nil }
            return MisplacedWindow(
                application: application, id: window.id, number: listed.number, places: TwoPlaces(reported: window.frame, listed: listed.frame))
        }
        let apartDialogs = dialogs.filter(\.places.areApart)
        if !isView, !isViewOfMacOS(apart: apart + apartDialogs, ofCompared: compared.count + dialogs.count) {
            seen.apartDialogs = Set(apartDialogs.map(\.id))
        }
        for (suspect, look) in zip(suspects, looks) {
            // Without an answer from macOS, it can be on another Space now, unless it was out of reach from the start.
            let mayHaveLeft = !mac.displays.lose(suspect.places.reported)
            switch look {
            case .apart(let window, _) where isView:
                seen.update(suspect, window)
                seen.suspects[suspect.id] = suspect
                seen.amongMany.insert(suspect.id)
                seen.isAnyNotCompared = true
            case .apart(_, let places) where places.areSame(as: suspect.places):
                seen.misplaced.append(suspect)
                seen.suspects[suspect.id] = suspect
            case .apart(let window, _):
                seen.update(suspect, window)
                seen.suspects[suspect.id] = suspect
            case .agrees(let window, _), .notOrdinary(let window): seen.update(suspect, window)
            case .closed, .notInView: seen.leaveOut(suspect)
            case .notCompared(let window):
                if mayHaveLeft {
                    seen.leaveOut(suspect)
                } else {
                    seen.update(suspect, window)
                    seen.suspects[suspect.id] = suspect
                }
                seen.isAnyNotCompared = true
            case .notAsked(let listing):
                if listing == .notInView || listing == .notKnown && mayHaveLeft {
                    seen.leaveOut(suspect)
                } else {
                    // Then its move asks macOS whether it is still on this Space.
                    seen.suspects[suspect.id] = suspect
                }
                if listing != .notInView { seen.isAnyNotCompared = true }
            case .noAnswer(let isForbidden, let listing):
                if listing == .notInView || listing == .notKnown && mayHaveLeft {
                    seen.leaveOut(suspect)
                } else {
                    seen.suspects[suspect.id] = suspect
                }
                findings.unchecked.append(suspect.application)
                guard isForbidden else { continue }
                findings.forbidden.insert(suspect.application)
                // The report leaves out an application that nobody can add to the list of the permission.
                if mac.canNameApplications, !suspect.application.canBeAllowed, listing != .notInView { seen.isAnyNotCompared = true }
            }
        }
    }

    /// The same as `look`, after a pause.
    private func lookOnceMore(at windows: [MisplacedWindow], on mac: any MacReader, until usual: Instant) -> [Look] {
        guard !windows.isEmpty else { return [] }
        guard .now + limits.secondLook < usual + extra.used else { return windows.map { _ in .notAsked(nil) } }
        Thread.sleep(forTimeInterval: limits.secondLook.inSeconds)
        return look(at: windows, on: mac, until: usual)
    }

    /// Reads both places of each window again, at the same time. Gives one answer for each, in the same order. `usual` is the end
    /// without any extra time.
    private func look(at windows: [MisplacedWindow], on mac: any MacReader, until usual: Instant) -> [Look] {
        guard !windows.isEmpty else { return [] }
        let deadline = usual + extra.used
        let answeredAt = Shared<[Application: Instant]>([:])
        let isOver = Shared(false)
        defer { isOver.value.withLock { $0 = true } }
        var list = ListAnswer()
        let groups = Dictionary(grouping: windows, by: \.application)
        // What an application has answered counts, even if it does not answer for its next window.
        let answers = Shared<[Int: Result<AppWindow?, NoAnswer>]>([:])
        _ = runTogether(
            Array(groups.keys), until: deadline,
            meanwhile: { list = mac.list(Set(windows.map(\.number)), until: min(deadline, .now + limits.request)) },
            extend: { left in goOn(after: usual, for: left, answeredAt.value.withLock { $0 }) }
        ) { application in
            for window in groups[application] ?? [] where !isOver.value.withLock({ $0 }) {
                // Until it answers.
                answers.value.withLock { $0[window.id] = .failure(NoAnswer()) }
                let answer: Result<AppWindow?, NoAnswer>
                do throws(NoAnswer) {
                    answer = .success(try mac.look(at: window.id, inHiddenApplication: application.isHidden))
                } catch { answer = .failure(error) }
                answeredAt.value.withLock { $0[application] = .now }
                answers.value.withLock { $0[window.id] = answer }
                if case .failure = answer { return }
            }
        }
        let answered = answers.value.withLock { $0 }
        let silent = Set(windows.filter { if case .failure = answered[$0.id] { true } else { false } }.map(\.application))
        return windows.map { window in
            let listing = list.listing(of: window.number)
            return switch answered[window.id] {
            case .success(let now): now.map { Look($0, listing) } ?? .closed
            case _ where !mac.isRunning(window.application): .closed
            case .failure(let error): .noAnswer(isForbidden: error.isForbidden, listing)
            // It was not asked about this window, because it did not answer for another one.
            case nil where silent.contains(window.application): .noAnswer(isForbidden: false, listing)
            case nil: .notAsked(listing)
            }
        }
    }

    // MARK: The last look

    /// Everything that decides is read again here: the lists of macOS, and then each window that is in them. `seen` only says what the
    /// run did before. A window can be on its way somewhere during the first look, a sheet follows the window that was moved, and any
    /// window can get lost during the run.
    private func lookAgain(at mac: any MacReader, _ changes: DisplayChanges, _ seen: Seen, _ findings: inout Findings) {
        var seen = seen
        if options.dryRun, !judge(seen.listed, seen, seen.lastKinds(Evidence()), Evidence(), findings, on: mac).isEmpty {
            Thread.sleep(forTimeInterval: limits.settle.inSeconds)
        }
        let deadline = lastAnswer
        findings.displaysChanged = runTogether([0], until: deadline) { _ in changes.wereSeen() }[0] ?? true
        if findings.displaysChanged {
            findForbidden(&findings, on: mac)
            return keepOnlyMoves(seen, &findings)
        }
        seen.forgetGuesses()
        var evidence = readEvidence(seen, findings, until: deadline, on: mac)
        findings.hasWindowList = evidence.list.listed?.isComplete ?? false
        findings.forbidden.formUnion(evidence.forbidden)
        findings.unchecked += evidence.silent.filter { !findings.unchecked.contains($0) }
        let windows = evidence.list.listed?.windows ?? []
        // One that its application says something good about is no reason.
        let good = Set(evidence.states.filter { !$0.value.isBad }.keys.compactMap { seen.numbers[$0] })
        // The place from the start counts only if macOS says nothing newer about that window.
        let placed = windows + seen.listed.filter { !good.contains($0.number) }.compactMap { window in
            switch evidence.list.listed?.entry(of: window.number) ?? .notKnown {
            case .doubtful(let newest): newest
            case .notKnown: window
            case .listed, .notInView: nil
            }
        }
        func hasLostWindow(_ application: Application) -> Bool {
            placed.contains { wouldMove($0, of: application, evidence.isHidden(application), on: mac) == true }
        }
        func hasLostDialog(_ application: Application) -> Bool {
            !evidence.isHidden(application) && windows.contains {
                $0.pid == application.pid && $0.canBeDialog && mac.displays.lose($0.frame, isOrdinary: false)
            }
        }
        // A silent helper had no window before.
        findings.unchecked += mac.applications.filter {
            seen.reported[$0] == nil && !findings.unchecked.contains($0) && (hasLostWindow($0) || hasLostDialog($0))
        }
        findForbidden(&findings, on: mac)
        readMovedOnesThatLeft(seen, &evidence, on: mac)
        if let listed = evidence.list.listed, isAnyNewOneLost(in: listed, evidence, seen, findings, on: mac) { findings.hasWindowList = false }

        // All of this took time.
        if haveChanged(changes) { return keepOnlyMoves(seen, &findings) }
        // While Mission Control is open, nobody knows whether a place from before still counts.
        findings.toAllow = applicationsToAllow(
            among: mac.applications.filter(findings.forbidden.contains), evidence.sawMissionControl ? [] : placed, isHidden: evidence.isHidden, on: mac)
        findings.sawLostWindow = findings.unchecked.contains(where: hasLostWindow)
        report(evidence, seen, &findings, on: mac)
    }

    /// A missing permission can look like silence, also of an application that has not answered yet. Asked only at the end, because a
    /// rescue must not wait for it, and because only the request for the windows makes macOS show its dialog for "Ask First".
    private func findForbidden(_ findings: inout Findings, on mac: any MacReader) {
        let silent = findings.unchecked.filter { !findings.forbidden.contains($0) }
        let mayControl = runTogether(Array(Set(silent)), until: messageEnd) { mac.mayControl($0) }
        findings.forbidden.formUnion(silent.filter { (mayControl[$0] ?? nil) == false })
    }

    /// For the applications that were opened meanwhile, which were not asked for their windows, and for the windows that no application
    /// has said anything about, although they were not there before. Those of a background program do not count. True also if nobody can
    /// say so in time.
    private func isAnyNewOneLost(in listed: Listed, _ evidence: Evidence, _ seen: Seen, _ findings: Findings, on mac: any MacReader) -> Bool {
        let known = Dictionary(mac.applications.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let ofNewOnes = (listed.windows + listed.doubtful).filter { mac.isLostWindowOfNewOwner($0, Set(known.keys)) }
        let kinds = seen.lastKinds(evidence)
        // The report names any other one that is out of reach. An application that did not give all of its windows is named for that.
        let newest = evidence.newest(seen.reported)
        let list = WindowList(listed.windows, reported: newest, known: Set(kinds.keys))
        // One that was found by its place can hide another one of its size.
        let guesses = list.reported.filter { listed, window in
            window.number == nil && list.unreported.contains { $0.pid == listed.pid && $0.frame.hasSize(of: listed.frame) }
        }
        /// Somebody can show it with the pointer. Otherwise it is hidden past the top edge. Only macOS says where it is.
        @Sendable func isToolbar(_ window: ListedWindow, of fullscreen: [TwoPlaces]) -> Bool {
            fullscreen.flatMap(\.forMacOS).contains { window.frame.isBarInView(of: $0) || mac.displays.hide(window.frame, of: $0) }
        }
        let fullscreen = list.fullscreen
        let others = (list.unreported + guesses.map(\.listed)).filter { window in
            guard let application = known[window.pid], seen.reported[application] != nil, !findings.unchecked.contains(application) else { return false }
            return kinds[window.number] == nil && !(seen.helpers[window.number].map(mac.canBeLost) ?? false) && mac.canBeLost(window)
                && !mac.displays.lose(window.frame, isOrdinary: false) && !isToolbar(window, of: fullscreen[window.pid] ?? [])
        }
        let windows = Dictionary(grouping: ofNewOnes + others, by: \.pid)
        let isOver = Shared(false)
        defer { isOver.value.withLock { $0 = true } }
        @Sendable func goesOn() -> Bool { !isOver.value.withLock { $0 } }
        let answeredAt = Shared<[Int32: Instant]>([:])
        /// The questions after this one need some of the time.
        func goOn(for left: Set<Int32>) -> Instant? {
            guard isAnyAnswering(left, answeredAt.value.withLock { $0 }) else { return nil }
            let end = min(wholeEnd - limits.lastLook, .now + limits.request)
            return end > .now ? end : nil
        }
        let areLost = runTogether(Array(windows.keys), until: lastAnswer, extend: goOn) { pid in
            guard var application = known[pid] ?? mac.application(pid) else { return false }
            application.isHidden = evidence.isHidden(application)
            let windows = windows[pid] ?? []
            /// Those that have a hidden toolbar among `windows`, if they are fullscreen.
            let parents = listed.windows.filter { parent in parent.pid == pid && windows.contains { mac.displays.hide($0.frame, of: parent.frame) } }
            // Only its application knows whether one that is partly behind the Dock, for example, is a bar that belongs there. If it has
            // quit meanwhile, its windows are gone.
            guard !parents.isEmpty || windows.allSatisfy({ !mac.displays.lose($0.frame, isOrdinary: false) }), goesOn(),
                known[pid] != nil || !mac.canNameApplications || mac.mayControl(application) == true, goesOn(),
                let reported = ask(
                    application, for: windows + parents, while: goesOn, answered: { answeredAt.value.withLock { $0[pid] = .now } }, on: mac)
            else { return mac.isRunning(application) }
            let list = WindowList(listed.windows, reported: [application: reported])
            let fullscreen = list.fullscreen[pid] ?? []
            func isHiddenBar(_ places: TwoPlaces) -> Bool { fullscreen.contains { mac.displays.hide(places, of: $0) } }
            func isBad(_ window: ListedWindow, as reported: AppWindow) -> Bool {
                let state = LastState(
                    reported, lastKind: reported.kind, .listed(window), inHiddenApplication: application.isHidden, on: mac.displays,
                    isHiddenBar: isHiddenBar)
                if case .split = state { return true }
                return state.isBad
            }
            let numbers = Set(reported.compactMap(\.number))
            let entries = (listed.windows + listed.doubtful).filter { $0.pid == pid && !numbers.contains($0.number) }
            func isAt(_ own: AppWindow, _ entry: ListedWindow) -> Bool { !TwoPlaces(reported: own.frame, listed: entry.frame).areApart }
            /// Whether it is a toolbar with an entry of its own. Only for one of the same size, because those are counted.
            func isOtherToolbar(_ own: AppWindow, than window: ListedWindow) -> Bool {
                own.kind == .other && own.frame.hasSize(of: window.frame) && list.reported.contains {
                    $1.id == own.id && $0.number != window.number && isHiddenBar(TwoPlaces(reported: own.frame, listed: $0.frame))
                }
            }
            let withoutNumber = reported.filter { $0.number == nil }
            /// The ordinary ones that have no entry at their place. Any other one can be theirs.
            let withoutEntry = withoutNumber.filter { own in own.kind == .ordinary && !entries.contains { isAt(own, $0) } }
            let isLost = windows.contains { window in
                if let own = reported.first(where: { $0.number == window.number }) { return isBad(window, as: own) }
                if isToolbar(window, of: fullscreen) { return false }
                // Without its number, it can be any one of its size. If there is none, one at its place has another size.
                let candidates = [withoutNumber.filter { $0.frame.hasSize(of: window.frame) }, withoutNumber.filter { isAt($0, window) }, withoutEntry]
                    .first { !$0.isEmpty } ?? []
                // What a new application does not report belongs there, as for the others at the start. One without any window can still be starting.
                if known[pid] == nil, !reported.isEmpty, candidates.isEmpty, !mac.displays.lose(window.frame, isOrdinary: false) { return false }
                // Each of its size needs an entry of its own.
                return candidates.count < entries.count { $0.frame.hasSize(of: window.frame) }
                    || candidates.contains { isBad(window, as: $0) && !isOtherToolbar($0, than: window) }
            }
            return isLost && mac.isRunning(application)
        }
        return windows.keys.contains { areLost[$0] != false }
    }

    /// What an application says about these windows, and about some others. It is asked for no other one once it has given all of their
    /// numbers, because a slow one can have many. Nil if it gave no answer, or not in time.
    private func ask(
        _ application: Application, for windows: [ListedWindow], while goesOn: () -> Bool, answered: () -> Void, on mac: any MacReader
    ) -> [AppWindow]? {
        var left = Set(windows.map(\.number))
        var reported: [AppWindow] = []
        var (isForbidden, hasNumber) = (false, Set<Int>())
        func readNumber(at index: Int) {
            do throws(NoAnswer) {
                reported[index].number = try mac.number(of: reported[index].id)
                answered()
                hasNumber.insert(index)
                if let number = reported[index].number { left.remove(number) }
            } catch { isForbidden = true }
        }
        func isNeeded() -> Bool { !left.isEmpty && !isForbidden && goesOn() }
        // Before the first request, which then has all of its time.
        answered()
        do throws(NoAnswer) {
            // It is asked after each answer, also after one that gives no window.
            func goesOnReading() -> Bool {
                answered()
                return isNeeded()
            }
            try mac.readWindows(of: application, while: goesOnReading) { window in
                answered()
                reported.append(window)
                // Probably one of them. The other ones only have to say that they are not.
                if windows.contains(where: { $0.frame.hasSize(of: window.frame) }), isNeeded() { readNumber(at: reported.count - 1) }
            }
        } catch { if !left.isEmpty { return nil } }
        for index in reported.indices where !hasNumber.contains(index) && isNeeded() { readNumber(at: index) }
        return isForbidden || !left.isEmpty && !goesOn() ? nil : reported
    }

    private typealias Reported = (application: Application, window: AppWindow)

    /// Reads the lists, and then every window that counts. Only what one look cannot settle is read a second time, after a pause.
    private func readEvidence(_ seen: Seen, _ findings: Findings, until deadline: Instant, on mac: any MacReader) -> Evidence {
        var evidence = Evidence(list: mac.list(until: deadline))
        evidence.sawMissionControl = evidence.list.isMissionControlOpen == true
        let listed = evidence.list.listed
        askWhoIsHidden(&evidence, on: mac)
        let toRead = windowsThatCount(in: listed, seen, findings)
        // The questions about an application that did not answer need some of the time.
        let isAnyoneLeft = !findings.unchecked.isEmpty || !findings.forbidden.isEmpty
        func usualEnd() -> Instant { start + limits.whole - (isAnyoneLeft || !evidence.silent.isEmpty ? limits.lastLook : .zero) }
        let usual = usualEnd()
        let firstEnd = max(min(usual, .now + limits.request - extra.used), usual - limits.secondLook - limits.request)
        // Last those that were read after their move, because macOS confirms their place. Then they need no other answer if there is no time.
        let atFirst = evidence.matches(seen.reported, on: mac.displays)
        let confirmed = Set(toRead.filter { seen.isConfirmed($0.window, by: atFirst[$0.window], on: mac.displays) }.map(\.window.id))
        read(toRead.filter { !confirmed.contains($0.window.id) } + toRead.filter { confirmed.contains($0.window.id) }, &evidence, until: firstEnd, on: mac)
        evidence.unread = Set(toRead.map(\.window.id).filter { evidence.windows[$0] == nil && !confirmed.contains($0) })
        let matches = evidence.matches(seen.reported, on: mac.displays)
        evidence.wereInView = Set(toRead.map(\.window).filter { if case .listed = matches[$0].entry { true } else { false } }.map(\.id))
        judgePlaces(of: toRead, matches, seen, &evidence, on: mac)

        let open = needsSecondLook(toRead, matches, seen, evidence)
        if !open.isEmpty { lookTwice(at: open, of: toRead, seen, findings, &evidence, until: usualEnd(), on: mac) }
        // Nobody is silent whose windows needed no answer.
        evidence.silent.formIntersection(seen.all.filter { evidence.unread.contains($0.window.id) }.map(\.application))
        return evidence
    }

    private func windowsThatCount(in listed: Listed?, _ seen: Seen, _ findings: Findings) -> [Reported] {
        seen.all.filter { application, window in
            if findings.forbidden.contains(application) || seen.isUnsettled(window) { return false }
            if seen.outcomes[window.id] == .toMove { return true }
            // One that was read only partly is named for that.
            let isPartly = seen.partly.contains(application) && seen.landed[window.id] == nil && seen.suspects[window.id] == nil
            guard let listed, !isPartly else { return false }
            return switch listed.entry(of: window.number) {
            case .listed, .doubtful: true
            case .notInView, .notKnown: window.number == nil
            }
        }
    }

    /// Only those that were hidden at the start. One that was shown again has its windows in the list.
    private func askWhoIsHidden(_ evidence: inout Evidence, on mac: any MacReader) {
        let pids = Set(((evidence.list.listed?.windows ?? []) + (evidence.list.listed?.doubtful ?? [])).map(\.pid))
        evidence.hidden.merge(areHidden(mac.applications.filter { $0.isHidden && pids.contains($0.pid) }, on: mac)) { $1 }
    }

    private func areHidden(_ applications: [Application], on mac: any MacReader) -> [Application: Bool] {
        runTogether(applications, until: messageEnd) { (try? mac.isHidden($0)) ?? false }
    }

    private func judgePlaces(of windows: [Reported], _ matches: Matches, _ seen: Seen, _ evidence: inout Evidence, on mac: any MacReader) {
        for (application, window) in windows {
            guard let state = evidence.state(of: window, in: application, matches, on: mac.displays) else { continue }
            evidence.states[window.id] = state
            if matches[window].isUncertain { evidence.uncertain.insert(window.id) } else { evidence.uncertain.remove(window.id) }
        }
    }

    /// In an ordinary run, there are none. An application that gave no answer can have been busy only for a moment.
    private func needsSecondLook(_ windows: [Reported], _ matches: Matches, _ seen: Seen, _ evidence: Evidence) -> [Reported] {
        func isOpen(_ application: Application, _ window: AppWindow) -> Bool {
            guard let state = evidence.states[window.id] else {
                return evidence.unread.contains(window.id) && evidence.unanswered.contains(application)
            }
            if state.isOpen { return true }
            guard window.number == nil else { return false }
            // Another window can have taken its entry, or macOS still has it from a moment before.
            return state == .notInView ? !seen.notInView.contains(window.id)
                : evidence.isGone(window) && matches.isOneLeftOver(for: window, of: application)
        }
        let open = windows.filter(isOpen)
        // Each of those without a number can have the entry of another one.
        let unnumbered = Set(open.filter { $0.window.number == nil }.map(\.application))
        let ids = Set(open.map(\.window.id))
        return windows.filter { ids.contains($0.window.id) || $0.window.number == nil && unnumbered.contains($0.application) }
    }

    /// Reads the windows in `open` again, and each one that the newer list says something else about: whether it is open, and where. Then
    /// everything is judged by that list. There is no third look, so what that leaves open is only said.
    private func lookTwice(
        at open: [Reported], of read: [Reported], _ seen: Seen, _ findings: Findings, _ evidence: inout Evidence, until usual: Instant,
        on mac: any MacReader
    ) {
        let before = evidence
        guard .now + limits.secondLook < usual + extra.used else { return evidence.unread.formUnion(open.map(\.window.id)) }
        Thread.sleep(forTimeInterval: limits.secondLook.inSeconds)
        evidence.list = mac.list(until: lastAnswer)
        if evidence.list.isMissionControlOpen == true { evidence.sawMissionControl = true }
        askWhoIsHidden(&evidence, on: mac)
        let (openOnes, readOnes) = (Set(open.map(\.window.id)), Set(read.map(\.window.id)))
        // One can have come back only now.
        let all = read + windowsThatCount(in: evidence.list.listed, seen, findings).filter { !readOnes.contains($0.window.id) }
        let again = all.filter { openOnes.contains($0.window.id) || evidence.hasChanged($0.window, of: $0.application, since: before) }
        let answered = self.read(again, &evidence, until: usual, on: mac)
        let unanswered = again.filter { !answered.contains($0.window.id) }
        evidence.unread = evidence.unread.subtracting(answered).union(unanswered.map(\.window.id))
        evidence.silent.subtract(Set(again.map(\.application)).subtracting(unanswered.map(\.application)))
        // Without another list, the first one still counts for the others.
        let toJudge = evidence.list.listed == nil ? again : all
        judgePlaces(of: toJudge.filter { !evidence.unread.contains($0.window.id) }, evidence.matches(seen.reported, on: mac.displays), seen, &evidence, on: mac)
        for (_, window) in again where answered.contains(window.id) { settle(window, since: before, &evidence, on: mac.displays) }
    }

    /// After the second look. Two places that are apart, or an application that calls a window closed or minimized while macOS lists it out
    /// of reach, need both looks. Otherwise nobody knows whether it stays like that.
    private func settle(_ window: AppWindow, since before: Evidence, _ evidence: inout Evidence, on displays: [Display]) {
        let earlier = before.states[window.id]
        switch evidence.states[window.id] {
        case .split(let now, _):
            // Only its application can say that somebody moves it, with two answers. Without its number, macOS can list another one each time.
            let hasMoved = (before.windows[window.id] ?? nil).map { $0.frame.origin != now.reported.origin } ?? false
            if case .split(let first, _) = earlier, evidence.uncertain.contains(window.id) ? !hasMoved : now.areSame(as: first) {
                evidence.steady.insert(window.id)
            } else if !hasMoved { evidence.unread.insert(window.id) }
        case .onlyListed(isLost: true): if case .onlyListed = earlier {} else { evidence.unread.insert(window.id) }
        case .closedButListed where earlier != .closedButListed:
            let isOrdinary = evidence.lastKind(of: window) != .other
            guard let listed = evidence.list.listed?.entry(of: window.number).window, displays.lose(listed.frame, isOrdinary: isOrdinary) else { return }
            evidence.unread.insert(window.id)
        case .notInView: if window.number == nil, case .split = earlier { evidence.isEntryGone = true }
        default: break
        }
    }

    /// Asks for the windows once, all applications at the same time. `usual` is the end without any extra time. Gives those that were answered.
    @discardableResult
    private func read(_ windows: [Reported], _ evidence: inout Evidence, until usual: Instant, on mac: any MacReader) -> Set<Int> {
        guard !windows.isEmpty else { return [] }
        let groups = Dictionary(grouping: windows, by: \.application)
        // What an application has answered counts, even if it does not answer for its next window.
        let answers = Shared<[Int: AppWindow?]>([:])
        let answeredAt = Shared<[Application: Instant]>([:])
        let isOver = Shared(false)
        defer { isOver.value.withLock { $0 = true } }
        let hidden = evidence.hidden
        // Nobody is silent who was not asked.
        let isInTime = .now < usual + extra.used
        let errors = runTogether(
            Array(groups.keys), until: usual + extra.used, extend: { left in goOn(after: usual, for: left, answeredAt.value.withLock { $0 }) }
        ) { application -> NoAnswer? in
            for (_, window) in groups[application] ?? [] where !isOver.value.withLock({ $0 }) {
                do throws(NoAnswer) {
                    let now = try mac.look(at: window.id, inHiddenApplication: hidden[application] ?? application.isHidden)
                    answeredAt.value.withLock { $0[application] = .now }
                    answers.value.withLock { $0[window.id] = .some(now) }
                } catch { return error }
            }
            return nil
        }
        var answered = answers.value.withLock { $0 }
        for (application, windows) in groups {
            // Nil if it was too slow, and a nil in that if there was no error.
            guard let error = errors[application] ?? NoAnswer() else { continue }
            if !mac.isRunning(application) {
                for (_, window) in windows { answered[window.id] = .some(nil) }
            } else if errors[application] != nil || isInTime && answeredAt.value.withLock({ $0[application] }) == nil {
                evidence.silent.insert(application)
                if error.isForbidden { evidence.forbidden.insert(application) } else if errors[application] != nil { evidence.unanswered.insert(application) }
            }
        }
        evidence.add(answered)
        return Set(answered.keys)
    }

    /// A window that macOS does not have in view can be closed or minimized, or the owner can have hidden its application. For those that were
    /// moved, or that a dry run names.
    private func readMovedOnesThatLeft(_ seen: Seen, _ evidence: inout Evidence, on mac: any MacReader) {
        let left = seen.all.filter { _, window in
            guard seen.landed[window.id] != nil, !seen.isUnsettled(window) else { return false }
            return evidence.windows[window.id] == nil
                ? evidence.list.listed?.entry(of: window.number) == .notInView : evidence.states[window.id] == .notInView
        }
        read(left.filter { evidence.windows[$0.window.id] == nil }, &evidence, until: start + limits.whole, on: mac)
        // The run would not move one of an application that was hidden meanwhile either.
        let toMove = seen.all.filter { application, window in
            seen.outcomes[window.id] == .toMove && evidence.states[window.id] == .notInView && !evidence.silent.contains(application)
        }
        evidence.hidden.merge(areHidden(Array(Set((left + toMove).map(\.application))), on: mac)) { $1 }
    }

    /// Says what the evidence shows about each window.
    private func report(_ evidence: Evidence, _ seen: Seen, _ findings: inout Findings, on mac: any MacReader) {
        let displays = mac.displays
        var outcomes = seen.outcomes
        let matches = evidence.matches(seen.reported, on: displays)
        var isIncomplete = seen.isAnyNotCompared || evidence.isEntryGone
        for (application, window) in seen.all {
            // Nothing was asked of one that the terminal could not control before.
            if findings.forbidden.contains(application), !evidence.forbidden.union(evidence.silent).contains(application) { continue }
            var past = seen.past(of: window, evidence, on: displays)
            guard !seen.isUnsettled(window) else {
                if past.isMisplaced { findings.misplaced.append(application) }
                continue
            }
            let state = lastState(of: window, in: application, evidence, matches, seen, findings, on: displays)
            // The report leaves out an application that nobody can add to the list of the permission.
            if state == .notRead, evidence.forbidden.contains(application), mac.canNameApplications, !application.canBeAllowed { isIncomplete = true }
            if past.outcome == .toMove, !stillToMove(window, of: application, state, evidence, seen, &findings, on: mac) {
                (past.outcome, past.wasDoubted) = (nil, true)
                // Nothing is wrong with it any more, unless its two places are still apart.
                if case .split = state {} else { past.isMisplaced = false }
            }
            let verdict = Verdict(
                state, (evidence.windows[window.id] ?? nil) ?? window, past, isSteady: evidence.steady.contains(window.id),
                isUncertain: evidence.uncertain.contains(window.id) || window.number == nil,
                isHiddenNow: evidence.isHidden(application), isDryRun: options.dryRun)
            outcomes[window.id] = verdict.outcome
            if verdict.isIncomplete { isIncomplete = true }
            switch verdict.misplaced {
            case .now: findings.misplaced.append(application)
            case .before: findings.wereMisplaced.append(application)
            case nil: break
            }
        }

        var named: Set<Application> = []
        for (application, window, outcome) in judgeOthers(evidence, matches, seen, findings, on: mac) {
            if outcome == .lostAllAlong {
                isIncomplete = true
                continue
            }
            named.insert(application)
            if let window { outcomes[window.id] = outcome } else { findings[outcome].append(application) }
        }
        if isAnyOverlooked(evidence, matches, seen, named, outcomes, on: displays) { isIncomplete = true }
        // With `--all`, such a window can still have to go to the main display, even if its two places agree now.
        let mayBeElsewhere = options.all && seen.all.contains { application, window in
            guard seen.notCompared.contains(window.id) else { return false }
            return switch lastState(of: window, in: application, evidence, matches, seen, findings, on: displays) {
            case .away, .notInView, .onlyListed, .closedButListed, .closedButDoubtful: false
            case .good(let place): displays.target.map { !place.isInside($0.usable) } ?? true
            case .lost, .split, .halfLost, .onlyReported, .notRead: true
            }
        }
        if isIncomplete || mayBeElsewhere { findings.hasWindowList = false }
        findings.add(outcomes, of: seen.reported)
    }

    private func lastState(
        of window: AppWindow, in application: Application, _ evidence: Evidence, _ matches: Matches, _ seen: Seen, _ findings: Findings,
        on displays: [Display]
    ) -> LastState {
        // macOS is sure, whether its application has answered or not.
        if window.number != nil, evidence.list.listed?.entry(of: window.number) == .notInView, !evidence.isGone(window) { return .notInView }
        if evidence.unread.contains(window.id) { return findings.unchecked.contains(application) ? .notRead : .onlyReported(isSuspicious: true) }
        if let state = evidence.states[window.id] { return state }
        // These were not in the first of the last lists.
        if evidence.isGone(window) { return .away }
        if seen.isConfirmed(window, by: matches[window], on: displays) { return .good(window.frame) }
        return evidence.list.listed?.entry(of: window.number) == .notInView ? .notInView : .onlyReported(isSuspicious: false)
    }

    /// Whether a dry run still names the window as one to move. Corrects the counts of `findings`.
    private func stillToMove(
        _ window: AppWindow, of application: Application, _ state: LastState, _ evidence: Evidence, _ seen: Seen, _ findings: inout Findings,
        on mac: any MacReader
    ) -> Bool {
        guard let target = mac.displays.target else { return true }
        let suspect = seen.misplaced.first { $0.id == window.id }
        let choice = (evidence.windows[window.id] ?? nil).map {
            Choice($0, inHiddenApplication: evidence.isHidden(application), displays: mac.displays, target: target, all: options.all)
        }
        let isToMove = if case .move = choice { true } else { false }
        let isStill = switch state {
        // It is fullscreen or a dialog now, for example.
        case _ where choice.map { !$0.mayMove } ?? false: false
        case .lost(let places): suspect.map { places.areSame(as: $0.places) } ?? isToMove
        case .split(let places, _) where suspect != nil || window.number != nil:
            suspect.map { places.areSame(as: $0.places) } ?? (isToMove && seen.amongMany.contains(window.id) && evidence.steady.contains(window.id))
        // If any other entry can be its own, the run moves it all the same.
        case .good: isToMove && (options.all || evidence.uncertain.contains(window.id))
        // The size that its application reports decides.
        case .halfLost: isToMove
        // A transparent one is moved too. Any other one is closed, minimized or hidden, or not an ordinary window.
        case .away: isToMove
        case .onlyReported(let isSuspicious): isToMove || suspect != nil && isSuspicious && choice == .leave
        case .notRead: true
        // One that was not in view from the start is moved too, wherever it is.
        case .notInView where seen.notInView.contains(window.id): isToMove || choice == nil
        // Without a number, nobody knows which entry of macOS belongs to it, and the run moves it all the same. Not if the one at its place
        // has left.
        case .split, .notInView:
            window.number == nil && isToMove && seen.numbers[window.id].map { evidence.list.listed?.entry(of: $0) == .notInView } != true
        case .onlyListed, .closedButListed, .closedButDoubtful: false
        }
        let wasLost = suspect != nil || mac.displays.lose(window.frame)
        let isLost = isStill && (suspect != nil || choice.map { $0 == .move(isLost: true) } ?? wasLost)
        if isLost != wasLost { findings.lost += isLost ? 1 : -1 }
        if !isStill, let choice { findings.count(choice) }
        return isStill
    }

    /// What there is to say about the listed windows that no application reports, and about those that were not read.
    private func judgeOthers(
        _ evidence: Evidence, _ matches: Matches, _ seen: Seen, _ findings: Findings, on mac: any MacReader
    ) -> [(Application, AppWindow?, Outcome)] {
        var now = seen
        now.reported = seen.reported.mapValues { windows in
            windows.map { window in
                var newest = (evidence.windows[window.id] ?? window) ?? window
                newest.number = window.number
                // Its place says nothing any more.
                if evidence.windows[window.id] == .some(nil) || evidence.uncertain.contains(window.id) { (newest.kind, newest.number) = (.minimized, nil) }
                return newest
            }
        }
        let unread = Set(seen.all.filter { evidence.unread.contains($0.window.id) }.compactMap(\.window.number))
        let windows = (evidence.list.listed?.windows ?? []).filter { !matches.uncertainNumbers.contains($0.number) && !unread.contains($0.number) }
        return judge(windows, now, seen.lastKinds(evidence), evidence, findings, matches.fullscreen, on: mac).filter { _, window, _ in
            window.map { evidence.windows[$0.id] == nil && !evidence.unread.contains($0.id) } ?? true
        }
    }

    /// Whether something is out of reach that no window explains.
    private func isAnyOverlooked(
        _ evidence: Evidence, _ matches: Matches, _ seen: Seen, _ named: Set<Application>, _ outcomes: [Int: Outcome], on displays: [Display]
    ) -> Bool {
        // Another window of its size can have the entry of one without a number.
        let isAnyMissed = seen.all.contains { application, window in
            guard window.number == nil, outcomes[window.id] != .toMove, let state = evidence.states[window.id] else { return false }
            let now = evidence.windows[window.id] ?? nil
            if state == .notInView, !seen.notInView.contains(window.id), let now, displays.lose(now.frame, isOrdinary: now.kind != .other),
                !evidence.isHidden(application) { return true }
            return now == nil && !named.contains(application) && matches.isOneLeftOver(for: window, of: application)
        }
        if isAnyMissed { return true }
        // An application that was shown again can have one that it does not report.
        return evidence.list.listed?.doubtful.contains { window in
            window.looksReal && displays.lose(window.frame) && evidence.hidden.contains { $0.key.isHidden && $0.key.pid == window.pid && !$0.value }
        } ?? false
    }

    /// What there is to say about the listed windows, besides the outcomes in `seen`. One with an outcome gets another only
    /// if it was in reach after it, and is lost now. `fullscreen`: those of `Matches`, if it is not enough to look for them in `windows`.
    private func judge(
        _ windows: [ListedWindow], _ seen: Seen, _ kinds: [Int: AppWindow.Kind], _ evidence: Evidence, _ findings: Findings,
        _ fullscreen: [Int32: [TwoPlaces]]? = nil, on mac: any MacReader
    ) -> [(Application, AppWindow?, Outcome)] {
        let displays = mac.displays
        let applications = Dictionary(mac.applications.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let list = WindowList(windows, reported: seen.reported, known: Set(kinds.keys))

        let fullscreen = fullscreen ?? list.fullscreen
        /// `panels`: each that can have this entry. Then its application has to allow it too.
        func isHiddenBar(_ listed: ListedWindow, _ panels: [AppWindow]) -> Bool {
            fullscreen[listed.pid]?.contains { parent in
                parent.forMacOS.contains { displays.hide(listed.frame, of: $0) }
                    && panels.allSatisfy { displays.hide(TwoPlaces(reported: $0.frame, listed: listed.frame), of: parent) }
            } ?? false
        }
        /// Whether it is a panel without a number that has no entry, and either is lost or has the size of this one.
        func canHave(_ listed: ListedWindow, _ panel: AppWindow) -> Bool {
            panel.number == nil && panel.kind == .other && !list.reported.contains { $1.id == panel.id }
                && (displays.lose(panel.frame, isOrdinary: false) || panel.frame.hasSize(of: listed.frame))
        }

        func outcome(of listed: ListedWindow, _ window: AppWindow?, _ application: Application) -> Outcome? {
            let reported = seen.reported[application]
            /// Nil if no application has said it. Then the kind is settled elsewhere, if it decides.
            let kind = window?.kind ?? kinds[listed.number]
            let looksReal = listed.looksReal(as: window) || window == nil && listed.isOpaque && seen.wereReported.contains(listed.number)
            let isLost = looksReal && displays.lose(listed.frame, isOrdinary: kind.map { $0 != .other } ?? (reported == nil))
            let nowLost = seen.lost.contains(listed.number) && window.flatMap { seen.landed[$0.id] } == nil ? Outcome.lostAllAlong : .nowLost
            if let window {
                // Its two places are apart, and it is counted already.
                if options.dryRun, seen.misplaced.contains(where: { $0.id == window.id }) { return nil }
                if isLost, window.kind == .other { return isHiddenBar(listed, [window]) ? nil : .dialog }
                if isLost, application.isHidden || window.kind == .minimized || !displays.lose(window.frame) { return nowLost }
                if seen.outcomes[window.id] != nil { return nil }
                // It is not moved, so the report only says that something was not checked.
                if isLost, !findings.forbidden.contains(application) { return .lostAllAlong }
            } else if let reported {
                // An application that did not give all of its windows is named for that.
                guard isLost, !seen.partly.contains(application), !isHiddenBar(listed, reported.filter { canHave(listed, $0) }) else { return nil }
                let parents = evidence.isHidden(application)
                    ? [] : reported.filter { $0.kind != .minimized && displays.lose($0.frame) }.map(\.frame)
                // Windows parked at the same place are not sheets of each other.
                let isOverParent = parents.contains { $0.intersects(listed.frame) } && !parents.contains { $0.isClose(to: listed.frame) }
                if isOverParent { return .maybeSheet }
                guard seen.known.contains(listed.number) else { return nowLost }
                // It can be one that its application reported without a number, at a slightly different place.
                let isUncertain = reported.contains { window in
                    window.number == nil && window.kind != .minimized && window.frame.hasSize(of: listed.frame)
                        && !list.reported.contains { $1.id == window.id }
                }
                return isUncertain ? .lostAllAlong : .notReported
            }
            guard findings.forbidden.contains(application), mac.canNameApplications, !application.canBeAllowed,
                wouldMove(listed, as: window, of: application, evidence.isHidden(application), on: mac) != nil
            else { return nil }
            return .notReported
        }

        return (list.reported.map { ($0, Optional($1)) } + list.unreported.map { ($0, nil) }).compactMap { listed, window in
            applications[listed.pid].flatMap { application in
                outcome(of: listed, window, application).map { (application, window, $0) }
            }
        }
    }

    private var lastAnswer: Instant { max(min(wholeEnd, .now + limits.request), .now + limits.lastLook) }
}

extension Findings {
    /// `outcomes` by the `id` of the window.
    fileprivate mutating func add(_ outcomes: [Int: Outcome], of reported: [Application: [AppWindow]]) {
        for (application, windows) in reported {
            for window in windows { if let outcome = outcomes[window.id] { self[outcome].append(application) } }
        }
    }

    mutating func count(_ choice: Choice) {
        switch choice {
        case .inHiddenApplication: inHiddenApplications += 1
        case .minimized: minimized += 1
        case .fullscreen: fullscreen += 1
        case .other, .leave, .move: break
        }
    }
}

extension Landing {
    fileprivate func outcome(of move: Move, on target: Display) -> Outcome? {
        switch self {
        case .skipped(.other): .stuck
        case .closed, .skipped, .inMotion, .notCompared: nil
        case .at(let frame, let asked) where target.reaches(frame) && frame.fits(asked, in: target.usable): .moved
        case .at(let frame, _) where target.reaches(frame) && !frame.isClose(to: move.window.frame): .misfit
        case .at: .stuck
        }
    }
}
