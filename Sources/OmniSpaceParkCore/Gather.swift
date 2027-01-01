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
        if mac.isMissionControlOpen(until: .now + limits.request) == true { return .missionControlIsOpen }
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

        guard let first = look(at: mac, target: target) else { return .missionControlIsOpen }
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
                    if case .at = landing { seen.landed[id] = move.window.frame }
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
            seen.inMotion = mover.inMotion
            seen.requested = mover.changed
        }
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
        guard left.contains(where: { application in answers[application].map { $0 + limits.request > now } ?? false }) else { return nil }
        let end = extra.extend(usual, to: now + limits.request)
        return end > now ? end : nil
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
    private func applicationsToAllow(among applications: [Application], _ windows: [ListedWindow], on mac: any MacReader) -> [Application] {
        guard mac.canNameApplications else { return [] }
        return applications.filter { application in
            application.canBeAllowed && windows.contains { wouldMove($0, of: application, on: mac) != nil }
        }
    }

    /// Whether it is out of reach. Nil if this run would not move it. The list of macOS does not say its kind.
    private func wouldMove(
        _ listed: ListedWindow, as window: AppWindow? = nil, of application: Application, on mac: any MacReader
    ) -> Bool? {
        guard let target = mac.displays.target, listed.pid == application.pid, listed.looksReal(as: window) else { return nil }
        let window = AppWindow(id: 0, kind: window?.kind ?? .ordinary, frame: listed.frame)
        let choice = Choice(
            window, inHiddenApplication: application.isHidden, displays: mac.displays, target: target, all: options.all)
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
        /// Those that were asked to move. By `id`.
        var requested: Set<Int> = []
        /// The number of each reported window that is in `listed`, by its `id`.
        var numbers: [Int: Int]
        /// Those whose own number was only found by their place. By `id`.
        var guessed: Set<Int> = []
        var outcomes: [Int: Outcome] = [:]
        /// Those whose two places were apart at the first look, unless the second one settled it. By `id`.
        var suspects: [Int: MisplacedWindow] = [:]
        /// Those of them that were moving at the second look.
        var restless: Set<Int> = []
        /// Those of them whose two places were still apart then.
        var misplaced: [MisplacedWindow] = []
        /// Where those were before their move that were read again after it.
        var landed: [Int: CGRect] = [:]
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
        /// Those that a dry run was to name, but that were somewhere else or gone at the end. By `id`.
        var changed: Set<Int> = []
        /// The applications that did not give all of their windows in time.
        var partly: Set<Application> = []
        /// Whether the two places of a window could not be compared, or not for a second time.
        var isAnyNotCompared = false

        /// The windows to compare at the end, besides the misplaced ones. `last` is the last list. Usually none, because
        /// a window counts only if its place there is another one than its application reported at last. One that was moved also counts
        /// if it is missing in a complete list although it was in the first one.
        /// One that was skipped just before its move, or changed, always counts, and so does one that is out of reach there: those in
        /// `lost`, by `id`. None of these is moved then.
        func othersToCompare(_ last: [ListedWindow], isComplete: Bool, lost: Set<Int>, on displays: [Display]) -> [MisplacedWindow] {
            let last = Dictionary(last.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
            var others = suspects.filter { restless.contains($0.key) || amongMany.contains($0.key) || notCompared.contains($0.key) }
            for (application, windows) in reported {
                for window in windows {
                    guard let number = window.number else { continue }
                    let (listed, wasMoved) = (last[number], landed[window.id] != nil)
                    let isMissing = isComplete && listed == nil && wasMoved && !notInView.contains(window.id)
                    guard listed != nil || isMissing || changed.contains(window.id) else { continue }
                    let places = TwoPlaces(reported: window.frame, listed: listed?.frame ?? window.frame)
                    let mayBeInvisible = switch window.kind {
                    case _ where listed?.looksReal(as: window) != true: false
                    case .other: !isHiddenBar(places, of: application, on: displays)
                    // It is listed, so it may be an ordinary one again.
                    case .fullscreen, .minimized: true
                    // They can have come apart since the first look. Something was said already about one that could not be compared then.
                    case .ordinary: suspects[window.id] == nil
                    }
                    if isMissing || lost.contains(window.id) || skipped.union(changed).contains(window.id) || (wasMoved || mayBeInvisible) && places.areApart {
                        others[window.id] = MisplacedWindow(
                            application: application, id: window.id, number: number, places: places,
                            isNumberGuessed: guessed.contains(window.id))
                    }
                }
            }
            for window in misplaced { others[window.id] = nil }
            return Array(others.values)
        }

        /// Whether it is a bar of a fullscreen window, which can be in view at one of the two places.
        func isHiddenBar(_ places: TwoPlaces, of application: Application, on displays: [Display]) -> Bool {
            reported[application, default: []].contains { $0.kind == .fullscreen && displays.hide(places, of: $0.frame) }
        }

        /// Whether nothing was wrong with it before the last list.
        func isNew(_ window: MisplacedWindow) -> Bool {
            suspects[window.id] == nil && landed[window.id] == nil && !skipped.contains(window.id)
        }

        /// Whether nobody knows if the window was moved.
        func isUnsettled(_ window: MisplacedWindow) -> Bool {
            switch outcomes[window.id] {
            case .unconfirmed, .mayHaveMoved: true
            default: false
            }
        }

        /// Whether its application took it back after the move. One that was there before the move and was to stay there
        /// is where the move left it.
        func wasTakenBack(_ window: MisplacedWindow, to place: CGRect) -> Bool {
            guard let before = landed[window.id], place.isClose(to: before),
                let after = reported[window.application]?.first(where: { $0.id == window.id })
            else { return false }
            return TwoPlaces(reported: after.frame, listed: place).areApart
        }

        /// `window` is what a newer look found.
        mutating func update(_ suspect: MisplacedWindow, _ window: AppWindow) {
            // Its place in the first list is old now.
            listed.removeAll { $0.number == suspect.number }
            guard let index = reported[suspect.application]?.firstIndex(where: { $0.id == window.id }) else { return }
            reported[suspect.application]?[index].kind = window.kind
            reported[suspect.application]?[index].frame = window.frame
        }

        /// `now` is what the last look found.
        mutating func updateKinds(_ now: [Int: AppWindow]) {
            reported = reported.mapValues { windows in
                windows.map { window in
                    var window = window
                    switch (window.kind, now[window.id]?.kind) {
                    case (_, .other): window.kind = .other
                    // Its place is not known as that of an ordinary window, so it counts like one that was minimized.
                    case (.other, .ordinary): window.kind = .minimized
                    // It is only judged by its place now.
                    case (.ordinary, .fullscreen): (window.kind, window.frame) = (.fullscreen, now[window.id]?.frame ?? window.frame)
                    default: break
                    }
                    return window
                }
            }
        }

        /// For one that is gone while macOS still lists its number. That then counts as a window that no application reports.
        mutating func takeNumber(from id: Int) {
            for (application, windows) in reported {
                guard let index = windows.firstIndex(where: { $0.id == id }) else { continue }
                reported[application]?[index].number = nil
                reported[application]?[index].kind = .minimized
            }
        }

        /// For one that macOS lists where its application says that it is now.
        mutating func give(_ number: Int, to id: Int) {
            guessed.remove(id)
            for (application, windows) in reported {
                if let index = windows.firstIndex(where: { $0.id == id }) { reported[application]?[index].number = number }
            }
        }

        /// If it comes back, it counts as a new one.
        mutating func remove(_ gone: MisplacedWindow) {
            reported[gone.application]?.removeAll { $0.id == gone.id }
            listed.removeAll { $0.number == gone.number }
            known.remove(gone.number)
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

    /// Nil if Mission Control was opened meanwhile. Nothing was moved then.
    private func look(at mac: any MacReader, target: Display) -> (findings: Findings, moves: [Move], seen: Seen)? {
        let applications = mac.applications
        let end = start + limits.reading
        let read = Shared<[Application: Result<[AppWindow], NoAnswer>]>([:])
        /// What each application has given so far, and when.
        let soFar = Shared<[Application: (windows: [AppWindow], at: Instant)]>([:])
        /// Those that were asked for the number of every window.
        let numbered = Shared<Set<Application>>([])
        let isOver = Shared(false)
        _ = runTogether(
            applications, until: end, extend: { left in goOn(after: end, for: left, soFar.value.withLock { $0.mapValues(\.at) }) }
        ) { application in
            func note(_ answer: Result<[AppWindow], NoAnswer>) { read.value.withLock { $0[application] = answer } }
            do throws(NoAnswer) {
                try mac.readWindows(of: application, while: { !isOver.value.withLock { $0 } }) { window in
                    soFar.value.withLock { $0[application] = (($0[application]?.windows ?? []) + [window], .now) }
                }
                var windows = soFar.value.withLock { $0[application]?.windows ?? [] }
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
            soFar.filter { silent.contains($0.key) && !findings.forbidden.contains($0.key) }.mapValues(\.windows)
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
        seen.lost = Set(list.all.filter { ($0.looksReal || seen.wereReported.contains($0.number)) && mac.displays.lose($0.frame) }.map(\.number))
        for (application, windows) in reported where !application.isHidden {
            seen.lost.formUnion(windows.filter { $0.kind == .ordinary && mac.displays.lose($0.frame) }.compactMap(\.number))
        }

        if let listed = answer.listed, listed.isComplete {
            let known = Set(list.reported.map(\.window.id) + WindowList(listed.doubtful, reported: reported).reported.map(\.window.id))
            for (application, windows) in reported {
                // Without a number, it can be any of its size, because another one can be at its place.
                let others = (list.all + listed.doubtful).filter { $0.pid == application.pid }
                seen.notInView.formUnion(windows.filter { window in
                    !known.contains(window.id) && !(window.number == nil && others.contains { $0.looksReal(as: window) && $0.frame.hasSize(of: window.frame) })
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
                && list.unreported.contains { $0.pid == application.pid && $0.canBeDialog && !mac.displays.lose($0.frame) }
        }
        if isAnyWithoutNumber { seen.isAnyNotCompared = true }
        findMisplaced(in: list, on: mac, &findings, &seen)
        let misplaced = Set(seen.misplaced.map(\.id))

        var chosen: [(application: Application, window: AppWindow)] = []
        for application in applications {
            for window in seen.reported[application] ?? [] {
                let choice = misplaced.contains(window.id) ? .move(isLost: true) : Choice(
                    window, inHiddenApplication: application.isHidden, displays: mac.displays, target: target,
                    all: options.all)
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

    /// The windows whose two places can be apart without anyone noticing: their application does not give their number,
    /// and macOS lists a window of the application at the same size that nothing else explains. One of another size is
    /// another window, such as a helper. An ordinary one that is out of reach is found anyway. Each comes with a listed window
    /// that it can be, if possible with one of its own. One that macOS did not list as open here at first can still be somewhere else,
    /// unless it was minimized or hidden then.
    private func windowsWithoutNumber(in list: WindowList, _ seen: Seen, on displays: [Display]) -> [MisplacedWindow] {
        // One that was read only partly is named for that.
        seen.reported.filter { !seen.partly.contains($0.key) }.flatMap { application, windows -> [MisplacedWindow] in
            // `judge` names the others.
            let listed = list.unreported.filter { $0.pid == application.pid && !($0.looksReal && displays.lose($0.frame, isOrdinary: false)) }
            guard !listed.isEmpty else { return [] }
            var taken: Set<Int> = []
            return windows.compactMap { window in
                let wasAway = window.kind == .minimized || application.isHidden
                guard window.number == nil || seen.guessed.contains(window.id), wasAway || !seen.notInView.contains(window.id),
                    window.kind != .ordinary || !displays.lose(window.frame)
                else { return nil }
                // Also if another window is at its place, because that can hide where this one is.
                let others = listed.filter { $0.looksReal(as: window) && $0.frame.hasSize(of: window.frame) }
                // Nothing else names one that is back, if it is not on the layer of ordinary windows.
                let lostOne = wasAway ? others.first { displays.lose($0.frame, isOrdinary: window.kind != .other) } : nil
                guard let other = lostOne ?? others.first(where: { !taken.contains($0.number) }) ?? others.first else { return nil }
                let places = TwoPlaces(reported: window.frame, listed: other.frame)
                let mayBeInvisible = switch window.kind {
                case .other: !seen.isHiddenBar(places, of: application, on: displays)
                case .ordinary, .fullscreen, .minimized: true
                }
                let areApart = others.allSatisfy { TwoPlaces(reported: window.frame, listed: $0.frame).areApart }
                guard mayBeInvisible, areApart || lostOne != nil else { return nil }
                taken.insert(other.number)
                return MisplacedWindow(application: application, id: window.id, number: other.number, places: places, isNumberGuessed: true)
            }
        }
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
                seen.restless.insert(suspect.id)
            case .agrees(let window, _), .notOrdinary(let window, _): seen.update(suspect, window)
            case .closed, .notInView: seen.remove(suspect)
            case .notCompared(let window):
                if mayHaveLeft {
                    seen.remove(suspect)
                } else {
                    seen.update(suspect, window)
                    seen.suspects[suspect.id] = suspect
                }
                seen.isAnyNotCompared = true
            case .notAsked(let listing):
                if listing == .notInView || listing == .notKnown && mayHaveLeft {
                    seen.remove(suspect)
                } else {
                    // Then its move asks macOS whether it is still on this Space.
                    seen.suspects[suspect.id] = suspect
                }
                if listing != .notInView { seen.isAnyNotCompared = true }
            case .noAnswer(let isForbidden, let listing):
                if listing == .notInView || listing == .notKnown && mayHaveLeft {
                    seen.remove(suspect)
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
            case .success(let now): now.map { Look($0, listing, kinds: window.kinds) } ?? .closed(listing)
            case _ where !mac.isRunning(window.application): .closed(.notInView)
            case .failure(let error): .noAnswer(isForbidden: error.isForbidden, listing)
            // It was not asked about this window, because it did not answer for another one.
            case nil where silent.contains(window.application): .noAnswer(isForbidden: false, listing)
            case nil: .notAsked(listing)
            }
        }
    }

    private enum LastLook: Equatable {
        case stillApart, inMotion, notInView, notKnown
        /// Closed or minimized.
        case gone
        /// The same, but macOS still lists its number.
        case goneButListed
        /// Where macOS lists it.
        case agrees(CGRect)
    }

    /// Looks at both places of each window after the moves. `windows` gets the newer places. Also gives what the applications
    /// answered, those that did not, and those of them that the terminal may not control any more.
    private func compareAgain(
        _ suspects: [MisplacedWindow], _ windows: inout [ListedWindow], on mac: any MacReader, until usual: Instant
    ) -> (looks: [Int: LastLook], reported: [Int: AppWindow], silent: Set<Application>, forbidden: Set<Application>) {
        var results: [Int: LastLook] = [:]
        var reported: [Int: AppWindow] = [:]
        var silent: Set<Application> = []
        var forbidden: Set<Application> = []
        var apart: [MisplacedWindow] = []
        /// Nil for a window that is gone.
        func update(_ suspect: MisplacedWindow, _ place: CGRect?) {
            let index = windows.firstIndex { $0.number == suspect.number }
            if let index, let place {
                windows[index].frame = place
            } else if let index {
                windows.remove(at: index)
            } else if let place {
                windows.append(ListedWindow(number: suspect.number, pid: suspect.application.pid, layer: 0, alpha: 1, frame: place))
            }
        }
        /// `isUnclear` gets no places if the window is gone, but macOS still lists its number.
        func note(_ looks: [Look], of suspects: [MisplacedWindow], isUnclear: (MisplacedWindow, TwoPlaces?) -> Void) {
            for (suspect, look) in zip(suspects, looks) {
                switch look {
                case .apart(let window, let places):
                    reported[suspect.id] = window
                    isUnclear(suspect, places)
                    update(suspect, places.listed)
                case .agrees(let window, let place):
                    reported[suspect.id] = window
                    results[suspect.id] = .agrees(place)
                    update(suspect, place)
                case .closed(.at(let place)):
                    isUnclear(suspect, nil)
                    update(suspect, place)
                case .notOrdinary(_, .at(let place)) where suspect.isNumberGuessed:
                    isUnclear(suspect, nil)
                    update(suspect, place)
                case .closed(.notKnown): results[suspect.id] = .notKnown
                case .notOrdinary(_, .notKnown) where suspect.isNumberGuessed: results[suspect.id] = .notKnown
                case .notInView, .closed, .notOrdinary:
                    results[suspect.id] = if case .notInView = look { .notInView } else { .gone }
                    update(suspect, nil)
                case .notCompared, .notAsked: results[suspect.id] = .notKnown
                case .noAnswer(let isForbidden, _):
                    results[suspect.id] = .notKnown
                    silent.insert(suspect.application)
                    if isForbidden { forbidden.insert(suspect.application) }
                }
            }
        }
        // An ordinary window can have become a dialog or fullscreen.
        let suspects = suspects.map { suspect in
            var suspect = suspect
            suspect.kinds.formUnion([.other, .fullscreen])
            return suspect
        }
        // An application that does not answer must leave time for the second look at the windows of the others. A slow one
        // needs more than the time of one request for several windows.
        let firstEnd = max(min(usual, .now + limits.request - extra.used), usual - limits.secondLook - limits.request)
        note(look(at: suspects, on: mac, until: firstEnd), of: suspects) { suspect, places in
            var suspect = suspect
            if let places { suspect.places = places }
            apart.append(suspect)
        }
        note(lookOnceMore(at: apart, on: mac, until: usual), of: apart) { suspect, places in
            results[suspect.id] = places.map { $0.areSame(as: suspect.places) ? .stillApart : .inMotion } ?? .goneButListed
        }
        return (results, reported, silent, forbidden)
    }

    /// A window can be on its way somewhere during the first look, and a sheet follows the
    /// window that was moved. And any window can get lost during the run, also one that was minimized before.
    private func lookAgain(at mac: any MacReader, _ changes: DisplayChanges, _ seen: Seen, _ findings: inout Findings) {
        var seen = seen
        if options.dryRun, !judge(seen.listed, seen, findings, on: mac).isEmpty { Thread.sleep(forTimeInterval: limits.settle.inSeconds) }
        let deadline = lastAnswer
        findings.displaysChanged = runTogether([0], until: deadline) { _ in changes.wereSeen() }[0] ?? true
        let last = mac.list(until: deadline)
        findings.hasWindowList = last.listed?.isComplete ?? false
        var windows = last.listed?.windows ?? []
        // Only a complete list shows that a window has closed. But an old place is no reason to say where a window is now.
        let numbers = Set(windows.map(\.number))
        var oldOnes = findings.hasWindowList ? [] : seen.listed.filter { !numbers.contains($0.number) }
        func hasLostWindow(_ application: Application) -> Bool {
            !findings.displaysChanged && (windows + oldOnes).contains { wouldMove($0, of: application, on: mac) == true }
        }
        func hasLostDialog(_ application: Application) -> Bool {
            !findings.displaysChanged && !application.isHidden && windows.contains {
                $0.pid == application.pid && $0.canBeDialog && mac.displays.lose($0.frame, isOrdinary: false)
            }
        }
        // A silent helper had no window before.
        findings.unchecked += mac.applications.filter {
            seen.reported[$0] == nil && !findings.unchecked.contains($0) && (hasLostWindow($0) || hasLostDialog($0))
        }
        if options.dryRun, !findings.displaysChanged { readAgain(on: mac, &seen, &findings) }
        // macOS does not say whether these are open. Those of an application that is still hidden do not count.
        var doubtful = last.listed?.doubtful ?? []
        let hiddenOnes = mac.applications.filter { application in application.isHidden && doubtful.contains { $0.pid == application.pid } }
        let areHidden = runTogether(hiddenOnes, until: messageEnd) { (try? mac.isHidden($0)) ?? false }
        doubtful.removeAll { window in hiddenOnes.contains { $0.pid == window.pid && areHidden[$0] == true } }
        let isAnyShownAgainLost = doubtful.contains { window in
            hiddenOnes.contains { $0.pid == window.pid } && window.looksReal && mac.displays.lose(window.frame)
        }
        let isAnyDoubtful = WindowList(windows + doubtful, reported: seen.reported).reported.contains { listed, window in
            doubtful.contains(listed) && window.kind != .minimized && listed.looksReal(as: window)
                && (mac.displays.lose(listed.frame, isOrdinary: window.kind != .other)
                    || TwoPlaces(reported: window.frame, listed: listed.frame).areApart)
        }
        if isAnyDoubtful || isAnyShownAgainLost { seen.isAnyNotCompared = true }

        // The questions about an application that did not answer need some of the time.
        let isAnyoneLeft = !findings.unchecked.isEmpty || !findings.forbidden.isEmpty
        let lost = Set(judge(windows, seen, findings, on: mac).compactMap { _, window, outcome in
            [.nowLost, .lostAllAlong, .dialog].contains(outcome) ? window?.id : nil
        })
        let numbered = seen.othersToCompare(windows, isComplete: findings.hasWindowList, lost: lost, on: mac.displays)
        let found = Set((seen.misplaced + numbered).map(\.id))
        let list = WindowList(windows, reported: seen.reported)
        let atTheirPlace = Set(list.reported.map(\.window.id))
        let withoutNumber = windowsWithoutNumber(in: list, seen, on: mac.displays).filter { !found.union(atTheirPlace).contains($0.id) }
        let others = numbered + withoutNumber
        // Nobody knows where the unsettled ones are, and the report says so.
        let toCompare = findings.displaysChanged ? [] : ((options.dryRun ? [] : seen.misplaced) + others).filter { !seen.isUnsettled($0) }
        let (places, now, silentOnes, forbidden) = compareAgain(
            toCompare, &windows, on: mac, until: start + limits.whole - (isAnyoneLeft ? limits.lastLook : .zero))
        seen.updateKinds(now)
        for case (let id, .goneButListed) in places { seen.takeNumber(from: id) }
        for window in withoutNumber { if case .agrees = places[window.id] { seen.give(window.number, to: window.id) } }
        // The number was probably that of another window, which then can be one that no application reports.
        let wrongGuesses = numbered.filter { $0.isNumberGuessed && places[$0.id] == .stillApart && seen.landed[$0.id] == nil }.map(\.id)
        for id in wrongGuesses { seen.takeNumber(from: id) }
        /// Those for which nobody knows whether it is the same window in both places.
        let unclear = Set(withoutNumber.map(\.id) + wrongGuesses)
        /// Whether nothing was wrong with it, its application calls it fullscreen, and neither place is out of reach.
        func isGoodFullscreen(_ window: MisplacedWindow) -> Bool {
            guard seen.isNew(window), let now = now[window.id], now.kind == .fullscreen, !mac.displays.lose(now.frame)
            else { return false }
            return !windows.contains { $0.number == window.number && mac.displays.lose($0.frame) }
        }
        let fullscreenOnes = Set(list.reported.filter { $0.window.kind == .fullscreen }.map(\.window.id))
        /// Whether the last look leaves nothing to say about it, or it was not needed for a fullscreen window at its place.
        func isSettled(_ window: MisplacedWindow) -> Bool {
            guard let last = places[window.id] else {
                return fullscreenOnes.contains(window.id) && !mac.displays.lose(window.places.reported) && !mac.displays.lose(window.places.listed)
            }
            return last == .gone || last == .goneButListed || isGoodFullscreen(window)
        }
        // Another window can have gone, or can hide where one is. It can also be one for which macOS refuses.
        let unknown = windowsWithoutNumber(in: WindowList(windows + doubtful, reported: seen.reported), seen, on: mac.displays)
        if !findings.displaysChanged, !unknown.allSatisfy(isSettled) { seen.isAnyNotCompared = true }
        oldOnes.removeAll { old in toCompare.contains { $0.number == old.number } }
        findings.forbidden.formUnion(forbidden)
        findings.unchecked += silentOnes.filter { !findings.unchecked.contains($0) }

        // A missing permission can look like silence, also of one that has not answered yet. Asked only now, because a
        // rescue must not wait for it, and because only the request for the windows makes macOS show its dialog for
        // "Ask First".
        let silent = findings.unchecked.filter { !findings.forbidden.contains($0) }
        let mayControl = runTogether(Array(Set(silent)), until: messageEnd) { mac.mayControl($0) }
        findings.forbidden.formUnion(silent.filter { (mayControl[$0] ?? nil) == false })

        // Not even its place says which window of the list it is.
        let lastOnes = Set(WindowList(windows, reported: seen.reported).reported.map(\.window.id))
        let missing = findings.hasWindowList
            ? seen.reported.filter { _, windows in
                windows.contains {
                    $0.number == nil && seen.landed[$0.id] != nil && !seen.notInView.contains($0.id) && !lastOnes.contains($0.id)
                }
            }.map(\.key) : []
        let left = (seen.misplaced + others).filter { places[$0.id] == .notInView && seen.landed[$0.id] != nil }.map(\.application)
        // The owner can have hidden it after the move.
        let hidden = runTogether(Array(Set(missing + left)), until: messageEnd) { (try? mac.isHidden($0)) ?? false }

        // All of this took time.
        if findings.displaysChanged || haveChanged(changes) { return keepOnlyMoves(seen, &findings) }
        // An application that was opened meanwhile was not asked for its windows. Those of a background program do not count.
        let known = Set(mac.applications.map(\.pid))
        let newOwners = Array(Set((windows + doubtful).filter { mac.isLostWindowOfNewOwner($0, known) }.map(\.pid)))
        let areApplications = runTogether(newOwners, until: lastEnd) { mac.isApplication($0) }
        // Also without an answer in time.
        if newOwners.contains(where: { areApplications[$0] != false }) { findings.hasWindowList = false }
        // While Mission Control is open, nobody knows whether a place from before still counts.
        let placed = last.isMissionControlOpen == true ? [] : windows + oldOnes
        findings.toAllow = applicationsToAllow(among: mac.applications.filter(findings.forbidden.contains), placed, on: mac)
        findings.sawLostWindow = findings.unchecked.contains(where: hasLostWindow)

        var outcomes = seen.outcomes
        /// The windows of which both places say that they are out of reach now.
        var lostNow: Set<Int> = []
        for (application, window, outcome) in judge(windows, seen, findings, on: mac) {
            if let window, [.nowLost, .lostAllAlong, .dialog].contains(outcome), let last = places[window.id] {
                guard last != .notKnown, let now = now[window.id], mac.displays.lose(now.frame, isOrdinary: now.kind != .other) else {
                    if last == .inMotion { findings.hasWindowList = false }
                    continue
                }
                lostNow.insert(window.id)
            }
            if outcome == .lostAllAlong {
                findings.hasWindowList = false
            } else if let window {
                outcomes[window.id] = outcome
            } else {
                findings[outcome].append(application)
            }
        }
        for window in seen.misplaced {
            let last = places[window.id]
            if case .agrees(let place) = last, seen.wasTakenBack(window, to: place), !mac.displays.lose(place) { outcomes[window.id] = .stuck }
            let (wasMoved, wasInMotion) = (seen.outcomes[window.id] != nil, seen.inMotion.contains(window.id))
            // One that was left alone can be on another Space, or still in motion.
            let isUnknown = last == .notKnown || last == .notInView && wasMoved && hidden[window.application] != true
                || last == .inMotion && (wasMoved || !wasInMotion)
            if isUnknown { findings.hasWindowList = false }
            if last == .stillApart {
                outcomes[window.id] = .wrongPosition
            } else if last == .inMotion || wasInMotion {
                // Somebody is dragging it, so it can be seen. Or it was apart only because of that, as far as is known.
                continue
            } else if isUnknown || options.dryRun || seen.isUnsettled(window) {
                findings.misplaced.append(window.application)
            } else {
                findings.wereMisplaced.append(window.application)
            }
        }
        for window in others {
            switch places[window.id] {
            case .stillApart where isGoodFullscreen(window), .inMotion where isGoodFullscreen(window): break
            case .stillApart where options.dryRun && seen.amongMany.contains(window.id): findings.misplaced.append(window.application)
            case .stillApart where seen.apartDialogs.contains(window.id):
                if !lostNow.contains(window.id) { outcomes[window.id] = .wrongPosition }
            // Somebody is dragging it, so it can be seen.
            case .inMotion where seen.isNew(window) && now[window.id]?.kind != .fullscreen && !lost.contains(window.id): break
            // It is named already, or its application says that it is in reach. That can be a view of macOS.
            case .stillApart where seen.isNew(window) || unclear.contains(window.id), .inMotion where seen.isNew(window):
                if !lostNow.contains(window.id) { findings.hasWindowList = false }
            // It was not to be moved, so another run is needed for that.
            case .stillApart where options.dryRun: findings.hasWindowList = false
            case .stillApart: outcomes[window.id] = .wrongPosition
            case .notKnown: findings.hasWindowList = false
            // One that was not moved can be on another Space, or somebody is dragging it.
            case .notInView where hidden[window.application] == true: break
            case .notInView, .inMotion: if seen.landed[window.id] != nil { findings.hasWindowList = false }
            // Its application took it back. At any other place in reach, somebody can have taken it there.
            case .agrees(let place):
                if seen.wasTakenBack(window, to: place), !mac.displays.lose(place) { outcomes[window.id] = .stuck }
            case .gone, .goneButListed, nil: break
            }
        }
        // With `--all`, such a window can still have to go to the main display, even if its two places agree now.
        let mayBeElsewhere = options.all && seen.notCompared.contains { id in
            switch places[id] {
            case .gone, .goneButListed, .notInView: false
            case .agrees(let place): mac.displays.target.map { !place.isInside($0.usable) } ?? true
            default: true
            }
        }
        let isAnyMissing = missing.contains { hidden[$0] != true }
        if seen.isAnyNotCompared || mayBeElsewhere || isAnyMissing { findings.hasWindowList = false }
        findings.add(outcomes, of: seen.reported)
    }

    /// Reads the windows that a dry run would name once more, because somebody can have brought them back. Their applications know
    /// the places also while Mission Control is open. macOS is only asked about those whose two places were apart. One that has
    /// changed is then compared like any other.
    private func readAgain(on mac: any MacReader, _ seen: inout Seen, _ findings: inout Findings) {
        guard let target = mac.displays.target else { return }
        let groups = seen.reported.mapValues { $0.filter { seen.outcomes[$0.id] == .toMove } }.filter { !$0.value.isEmpty }
        // What an application has answered counts, even if it does not answer for its next window.
        let answers = Shared<[Int: AppWindow?]>([:])
        // A slow one needs more than the time of one request. But there must be time left to compare the places.
        let used = extra.used
        let end = max(min(wholeEnd, .now + limits.request), wholeEnd - limits.lastLook - limits.secondLook - limits.request)
        let answeredAt = Shared<[Application: Instant]>([:])
        let isOver = Shared(false)
        defer { isOver.value.withLock { $0 = true } }
        var list = ListAnswer()
        let errors = runTogether(
            Array(groups.keys), until: end,
            meanwhile: {
                let numbers = Set(seen.misplaced.map(\.number))
                if !numbers.isEmpty { list = mac.list(numbers, until: min(end, .now + limits.request)) }
            },
            extend: { left in goOn(after: end - used, for: left, answeredAt.value.withLock { $0 }) }
        ) { application -> NoAnswer? in
            for window in groups[application] ?? [] where !isOver.value.withLock({ $0 }) {
                do throws(NoAnswer) {
                    let now = try mac.look(at: window.id, inHiddenApplication: application.isHidden)
                    answeredAt.value.withLock { $0[application] = .now }
                    answers.value.withLock { $0[window.id] = .some(now) }
                } catch { return error }
            }
            return nil
        }
        let answered = answers.value.withLock { $0 }
        for (application, windows) in groups {
            let hasQuit = !mac.isRunning(application)
            // Without an answer, its windows stay in the list.
            if !hasQuit, let error = errors[application] ?? NoAnswer() {
                if error.isForbidden { findings.forbidden.insert(application) }
                if !findings.unchecked.contains(application) { findings.unchecked.append(application) }
            }
            for window in windows {
                guard let now = hasQuit ? .some(nil) : answered[window.id] else { continue }
                let suspect = seen.misplaced.first { $0.id == window.id }
                let choice = now.map {
                    Choice($0, inHiddenApplication: application.isHidden, displays: mac.displays, target: target, all: options.all)
                }
                let wasLost = suspect != nil || mac.displays.lose(window.frame)
                if let suspect {
                    let isStillApart = switch list.listing(of: suspect.number) {
                    case .at(let place): now.map { TwoPlaces(reported: $0.frame, listed: place).areApart } ?? false
                    case .notInView: false
                    case .notKnown: true
                    }
                    if let now, now.kind == .ordinary, now.frame.origin == suspect.places.reported.origin, isStillApart { continue }
                } else if case .move(let isLost) = choice {
                    if isLost != wasLost { findings.lost += isLost ? 1 : -1 }
                    continue
                }
                if wasLost { findings.lost -= 1 }
                if let choice { findings.count(choice) }
                seen.outcomes[window.id] = nil
                seen.misplaced.removeAll { $0.id == window.id }
                seen.changed.insert(window.id)
                guard let index = seen.reported[application]?.firstIndex(where: { $0.id == window.id }) else { continue }
                // Only its number can tell a closed one from another window at its place.
                seen.reported[application]?[index].kind = now?.kind ?? .minimized
                seen.reported[application]?[index].frame = now?.frame ?? window.frame
            }
        }
    }

    /// What there is to say about the listed windows, besides the outcomes in `seen`. One with an outcome gets another only
    /// if it was in reach after it, and is lost now.
    private func judge(
        _ windows: [ListedWindow], _ seen: Seen, _ findings: Findings, on mac: any MacReader
    ) -> [(Application, AppWindow?, Outcome)] {
        let displays = mac.displays
        let applications = Dictionary(mac.applications.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let list = WindowList(windows, reported: seen.reported)

        func isHiddenBar(_ listed: ListedWindow) -> Bool {
            list.reported.contains { $1.kind == .fullscreen && $0.pid == listed.pid && displays.hide(listed.frame, of: $0.frame) }
        }

        func outcome(of listed: ListedWindow, _ window: AppWindow?, _ application: Application) -> Outcome? {
            let reported = seen.reported[application]
            let looksReal = listed.looksReal(as: window) || window == nil && listed.isOpaque && seen.wereReported.contains(listed.number)
            let isLost = looksReal && displays.lose(listed.frame, isOrdinary: window.map { $0.kind != .other } ?? (reported == nil))
            let nowLost = seen.lost.contains(listed.number) && window.flatMap { seen.landed[$0.id] } == nil ? Outcome.lostAllAlong : .nowLost
            if let window {
                // Its two places are apart, and it is counted already.
                if options.dryRun, seen.misplaced.contains(where: { $0.id == window.id }) { return nil }
                if isLost, window.kind == .other { return isHiddenBar(listed) ? nil : .dialog }
                // It is not moved, so the report only says that something was not checked.
                if isLost, window.kind == .fullscreen, !application.isHidden, !isHiddenBar(listed), displays.lose(window.frame) { return .lostAllAlong }
                if isLost, application.isHidden || window.kind == .minimized || !displays.lose(window.frame) { return nowLost }
                if seen.outcomes[window.id] != nil { return nil }
                if isLost, window.kind == .ordinary, !options.dryRun || seen.changed.contains(window.id), !findings.forbidden.contains(application) { return .lostAllAlong }
            } else if let reported {
                // An application that did not give all of its windows is named for that.
                guard isLost, !seen.partly.contains(application), !isHiddenBar(listed) || listed.frame.height > Reach.largestBarHeight else { return nil }
                let parents = application.isHidden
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
                wouldMove(listed, as: window, of: application, on: mac) != nil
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
