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
        watchdog = settings.time(.rescueMacOSDoesNotAnswer)
    }
}

/// One run of `gather-windows`.
public struct Gather: Sendable {
    let options: GatherOptions
    let limits: Limits
    let start: ContinuousClock.Instant
    private let mayBeSaved: Bool
    private let isAtTerminal: Bool

    /// `mayBeSaved`: whether `parktest` may still need its saved positions. `isAtTerminal`: whether somebody sees
    /// the list of the permission if it opens.
    public init(
        _ options: GatherOptions, limits: Limits, start: ContinuousClock.Instant, mayBeSaved: Bool = false,
        isAtTerminal: Bool = false
    ) {
        self.options = options
        self.limits = limits
        self.start = start
        self.mayBeSaved = mayBeSaved
        self.isAtTerminal = isAtTerminal
    }

    public func run(on mac: any Mac) -> Report {
        guard mac.isTrusted else {
            let windows = mac.canNameApplications ? listedWindows(on: mac, until: lastAnswer)?.windows : nil
            let toAllow = applicationsToAllow(among: mac.applications, windows ?? [], on: mac)
            return .noPermission(
                terminal: terminalName(on: mac), for: toAllow.named(namesInSettings(of: toAllow, on: mac)), canNameApplications: mac.canNameApplications,
                listIsOpen: openList(for: toAllow, isTrusted: false, on: mac))
        }
        let managers = mac.applications.windowManagers
        if !options.force, !managers.isEmpty { return .areRunning(managers) }
        guard let target = mac.displays.target else { return .noDisplay }

        var (findings, moves, seen) = look(at: mac, target: target)
        let changes = DisplayChanges(mac)
        if !options.dryRun {
            let mover = Mover(
                mac: mac, changes: changes, displays: mac.displays, target: target, all: options.all,
                deadline: start + limits.moving, settle: limits.settle)
            let landings = mover.run(moves)
            // Read once, because a slow application can still add to it.
            let forbidden = mover.forbidden
            findings.forbidden.formUnion(forbidden)
            findings.unchecked += forbidden
            for move in moves {
                let id = move.window.id
                if let landing = landings[id] {
                    if case .skipped(let choice) = landing { findings.count(choice) }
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
        }
        lookAgain(at: mac, changes, seen, &findings)
        findings.mayBeSaved = mayBeSaved
        if !findings.forbidden.isEmpty {
            (findings.terminal, findings.canNameApplications) = (terminalName(on: mac), mac.canNameApplications)
            findings.namesInSettings = namesInSettings(of: findings.toAllow, on: mac)
        }
        findings.listIsOpen = openList(for: findings.toAllow, isTrusted: true, on: mac)
        return Report(findings, options: options, targetIsMain: target.isMain)
    }

    /// For what is only read for the message.
    private var messageEnd: Instant { min(lastAnswer, start + limits.whole + limits.lastLook) }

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
    /// allowed yet, it always does, also for a dry run. The limit is below the one that ends a run without an answer.
    private func openList(for toAllow: [Application], isTrusted: Bool, on mac: any MacReader) -> Bool {
        guard isAtTerminal, !isTrusted || !options.dryRun && !toAllow.isEmpty else { return false }
        return runTogether([0], until: start + limits.whole + limits.lastLook) { _ in mac.openPermissionList() }[0] ?? false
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
        _ listed: ListedWindow, _ kind: AppWindow.Kind = .ordinary, of application: Application, on mac: any MacReader
    ) -> Bool? {
        guard let target = mac.displays.target, listed.pid == application.pid, listed.looksReal else { return nil }
        let window = AppWindow(id: 0, kind: kind, frame: listed.frame)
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
        /// The number of each reported window that is in `listed`, by its `id`.
        var numbers: [Int: Int]
        var outcomes: [Int: Outcome] = [:]
        /// With the place that the application reported last.
        var misplaced: [MisplacedWindow] = []
        /// Whether two places were apart, but there was no time or no window list for the second look.
        var isAnyNotCompared = false

        /// Whether nobody knows if the window was moved.
        func isUnsettled(_ window: MisplacedWindow) -> Bool {
            switch outcomes[window.id] {
            case .unconfirmed, .mayHaveMoved: true
            default: false
            }
        }

        mutating func update(_ landings: [Int: Landing]) {
            // The first list says nothing about these any more.
            let landed = Set(landings.keys.compactMap { numbers[$0] })
            listed.removeAll { landed.contains($0.number) }
            for index in misplaced.indices {
                if case .at(let frame, _) = landings[misplaced[index].id] { misplaced[index].places.reported = frame }
            }
            reported = reported.mapValues { windows in
                windows.map { window in
                    var window = window
                    switch landings[window.id] {
                    case .at(let frame, _): window.frame = frame
                    case .skipped(.other), nil: break
                    // It is in view, hidden or closed now, and its place is not known. So only its number can
                    // tell it from another window, as for a minimized one.
                    case .closed, .skipped: window.kind = .minimized
                    }
                    return window
                }
            }
        }
    }

    private struct Listed {
        var windows: [ListedWindow]
        /// False if macOS did not say of every window whether it is open.
        var isComplete: Bool
    }

    private func look(at mac: any MacReader, target: Display) -> (Findings, [Move], Seen) {
        let applications = mac.applications
        // A slow application must not lose its windows because of their numbers.
        let numbersEnd = start + limits.reading - limits.request
        let answers = runTogether(applications, until: start + limits.reading) { application -> Result<[AppWindow], NoAnswer> in
            do throws(NoAnswer) {
                var windows = try mac.windows(of: application)
                for index in windows.indices where .now < numbersEnd {
                    windows[index].number = try mac.number(of: windows[index].id)
                }
                return .success(windows)
            } catch { return .failure(error) }
        }
        var reported = answers.compactMapValues { try? $0.get() }
        let answer = listedWindows(on: mac, until: lastAnswer)
        let listed = answer?.windows

        var findings = Findings()
        findings.hasWindowList = answer?.isComplete ?? false
        findings.forbidden = Set(
            answers.compactMap { if case .failure(let error) = $1, error.isForbidden { $0 } else { nil } })
        findings.unchecked = applications.filter { application in
            guard reported[application] == nil, mac.isRunning(application) else { return false }
            // Many background helpers never answer, and have no window to lose.
            guard application.isBackground, let listed else { return true }
            return listed.contains { $0.pid == application.pid && $0.looksReal }
        }

        let list = WindowList(listed ?? [], reported: reported)
        let numbers = Dictionary(list.reported.map { ($1.id, $0.number) }, uniquingKeysWith: { first, _ in first })
        // An application that does not give the number of a window has it from its place, if no other one is there.
        for application in reported.keys {
            for index in reported[application, default: []].indices {
                guard let window = reported[application]?[index], window.number == nil, let number = numbers[window.id] else { continue }
                let isAlone = list.all.count { $0.pid == application.pid && $0.frame.isClose(to: window.frame) } == 1
                if isAlone { reported[application]?[index].number = number }
            }
        }
        var seen = Seen(reported: reported, listed: listed ?? [], known: Set((listed ?? []).map(\.number)), numbers: numbers)

        seen.misplaced = findMisplaced(in: list, on: mac, &findings, isAnyNotCompared: &seen.isAnyNotCompared)
        let misplaced = Set(seen.misplaced.map(\.id))

        var chosen: [(application: Application, window: AppWindow)] = []
        for application in applications {
            for window in reported[application] ?? [] {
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
                isMisplaced: misplaced.contains($0.window.id))
        }
        return (findings, moves, seen)
    }

    /// Those whose two places are apart, and that did not move until a second look.
    private func findMisplaced(
        in list: WindowList, on mac: any MacReader, _ findings: inout Findings, isAnyNotCompared: inout Bool
    ) -> [MisplacedWindow] {
        let applications = Dictionary(mac.applications.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let suspects = list.reported.compactMap { listed, window -> MisplacedWindow? in
            let places = TwoPlaces(reported: window.frame, listed: listed.frame)
            guard window.kind == .ordinary, listed.looksReal, places.areApart, let application = applications[listed.pid], !application.isHidden
            else { return nil }
            return MisplacedWindow(application: application, id: window.id, number: listed.number, places: places)
        }
        // There must be time left to move the windows.
        let looks = lookOnceMore(at: suspects, on: mac, until: start + limits.moving - limits.request - limits.settle)
        return zip(suspects, looks).compactMap { suspect, look in
            switch look {
            case .at(let places) where places.areApart && places.areSame(as: suspect.places): return suspect
            case .at, .gone: break
            case .notKnown: isAnyNotCompared = true
            case .noAnswer(let isForbidden):
                // It can have quit during the pause.
                guard mac.isRunning(suspect.application) else { break }
                findings.unchecked.append(suspect.application)
                if isForbidden { findings.forbidden.insert(suspect.application) }
            }
            return nil
        }
    }

    private enum SecondLook {
        case at(TwoPlaces)
        /// Closed, or not in view any more.
        case gone
        /// There was no time, or macOS gave no complete list.
        case notKnown
        case noAnswer(isForbidden: Bool)
    }

    /// Reads both places of each window again, after a pause. Gives one answer for each, in the same order.
    private func lookOnceMore(at windows: [MisplacedWindow], on mac: any MacReader, until deadline: Instant) -> [SecondLook] {
        guard !windows.isEmpty else { return [] }
        guard .now + limits.secondLook < deadline else { return windows.map { _ in .notKnown } }
        Thread.sleep(forTimeInterval: limits.secondLook.inSeconds)
        let groups = Dictionary(grouping: windows, by: \.application)
        let answers = runTogether(Array(groups.keys), until: deadline) { application -> Result<[Int: AppWindow], NoAnswer> in
            do throws(NoAnswer) {
                var found: [Int: AppWindow] = [:]
                for window in groups[application] ?? [] {
                    guard .now < deadline else { throw NoAnswer() }
                    found[window.id] = try mac.look(at: window.id, inHiddenApplication: application.isHidden)
                }
                return .success(found)
            } catch { return .failure(error) }
        }
        let list = listedWindows(on: mac, until: deadline)
        let listed = Dictionary((list?.windows ?? []).map { ($0.number, $0.frame) }, uniquingKeysWith: { first, _ in first })
        return windows.map { window in
            switch answers[window.application] {
            case nil: return .noAnswer(isForbidden: false)
            case .failure(let error): return .noAnswer(isForbidden: error.isForbidden)
            case .success(let found):
                guard let now = found[window.id], now.kind == .ordinary else { return .gone }
                guard let place = listed[window.number] else { return list?.isComplete == true ? .gone : .notKnown }
                return .at(TwoPlaces(reported: now.frame, listed: place))
            }
        }
    }

    /// Those whose places are still apart after the moves, or for which nobody can say. `windows` gets the newer places.
    private func stillMisplaced(in seen: Seen, _ windows: inout [ListedWindow], on mac: any MacReader) -> Set<Int> {
        let places = Dictionary(windows.map { ($0.number, $0.frame) }, uniquingKeysWith: { first, _ in first })
        let suspects = seen.misplaced.filter { window in
            // Nobody knows where these are, and the report says so.
            guard !seen.isUnsettled(window) else { return false }
            return places[window.number].map { TwoPlaces(reported: window.places.reported, listed: $0).areApart } ?? false
        }
        var still: Set<Int> = []
        for (suspect, look) in zip(suspects, lookOnceMore(at: suspects, on: mac, until: start + limits.whole)) {
            switch look {
            case .at(let places):
                if places.areApart { still.insert(suspect.id) }
                for index in windows.indices where windows[index].number == suspect.number { windows[index].frame = places.listed }
            case .gone: break
            case .notKnown, .noAnswer: still.insert(suspect.id)
            }
        }
        return still
    }

    /// A window can be on its way somewhere during the first look, and a sheet follows the
    /// window that was moved. And any window can get lost during the run, also one that was minimized before.
    private func lookAgain(at mac: any MacReader, _ changes: DisplayChanges, _ seen: Seen, _ findings: inout Findings) {
        if options.dryRun, !judge(seen.listed, seen, findings, on: mac).isEmpty { Thread.sleep(forTimeInterval: limits.settle.inSeconds) }
        let deadline = lastAnswer
        findings.displaysChanged = runTogether([0], until: deadline) { _ in changes.wereSeen() }[0] ?? true
        let last = listedWindows(on: mac, until: deadline)
        findings.hasWindowList = last?.isComplete ?? false
        var windows = last?.windows ?? []
        // Only a complete list shows that a window has closed.
        if !findings.hasWindowList {
            let now = Set(windows.map(\.number))
            windows += seen.listed.filter { !now.contains($0.number) }
        }
        let misplaced = options.dryRun ? [] : stillMisplaced(in: seen, &windows, on: mac)
        func hasLostWindow(_ application: Application) -> Bool { windows.contains { wouldMove($0, of: application, on: mac) == true } }
        // A silent helper had no window before.
        findings.unchecked += mac.applications.filter {
            seen.reported[$0] == nil && !findings.unchecked.contains($0) && hasLostWindow($0)
        }

        // A missing permission can look like silence, also of one that has not answered yet. Asked only now, because a
        // rescue must not wait for it, and because only the request for the windows makes macOS show its dialog for
        // "Ask First".
        let silent = findings.unchecked.filter { !findings.forbidden.contains($0) }
        let mayControl = runTogether(Array(Set(silent)), until: messageEnd) { mac.mayControl($0) }
        findings.forbidden.formUnion(silent.filter { (mayControl[$0] ?? nil) == false })
        findings.toAllow = applicationsToAllow(among: mac.applications.filter(findings.forbidden.contains), windows, on: mac)
        findings.sawLostWindow = findings.unchecked.contains(where: hasLostWindow)

        var outcomes = seen.outcomes
        for (application, window, outcome) in judge(windows, seen, findings, on: mac) {
            if let window { outcomes[window.id] = outcome } else { findings[outcome].append(application) }
        }
        for id in misplaced { outcomes[id] = .wrongPosition }
        for window in seen.misplaced where !misplaced.contains(window.id) {
            if options.dryRun || seen.isUnsettled(window) {
                findings.misplaced.append(window.application)
            } else {
                findings.wereMisplaced.append(window.application)
            }
        }
        if seen.isAnyNotCompared { findings.hasWindowList = false }
        for (application, reported) in seen.reported {
            for window in reported { if let outcome = outcomes[window.id] { findings[outcome].append(application) } }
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
            let isLost = listed.looksReal && displays.lose(listed.frame, isOrdinary: window.map { $0.kind != .other } ?? (reported == nil))
            if let window {
                // Its two places are apart, and it is counted already.
                if options.dryRun, seen.misplaced.contains(where: { $0.id == window.id }) { return nil }
                if isLost, window.kind == .other { return isHiddenBar(listed) ? nil : .dialog }
                if isLost, application.isHidden || window.kind == .minimized || !displays.lose(window.frame) { return .nowLost }
                if seen.outcomes[window.id] != nil { return nil }
            } else if let reported {
                guard isLost else { return nil }
                let parents = application.isHidden
                    ? [] : reported.filter { $0.kind != .minimized && displays.lose($0.frame) }.map(\.frame)
                // Windows parked at the same place are not sheets of each other.
                let isOverParent = parents.contains { $0.intersects(listed.frame) } && !parents.contains { $0.isClose(to: listed.frame) }
                return isOverParent ? .maybeSheet : seen.known.contains(listed.number) ? .notReported : .nowLost
            }
            guard findings.forbidden.contains(application), mac.canNameApplications, !application.canBeAllowed,
                wouldMove(listed, window?.kind ?? .ordinary, of: application, on: mac) != nil
            else { return nil }
            return .notReported
        }

        return (list.reported.map { ($0, Optional($1)) } + list.unreported.map { ($0, nil) }).compactMap { listed, window in
            applications[listed.pid].flatMap { application in
                outcome(of: listed, window, application).map { (application, window, $0) }
            }
        }
    }

    private var lastAnswer: Instant { max(min(start + limits.whole, .now + limits.request), .now + limits.lastLook) }

    /// Those on the screen, front to back, and then the open ones that macOS does not list there, because
    /// they are wholly outside every display. Nil if macOS gives no list of those on the screen.
    private func listedWindows(on mac: any MacReader, until deadline: Instant) -> Listed? {
        // Each has its own answer, so that one without an answer does not take the others with it.
        let onScreen = runTogether([0], until: deadline) { _ in mac.listedWindows() }[0] ?? nil
        guard var windows = onScreen else { return nil }
        let offScreen = { runTogether([0], until: deadline) { _ in mac.offScreenWindows() }[0] ?? nil }
        let first = offScreen()
        let refused = refusedNumbers(first ?? [], on: mac)
        // A window that has just closed is gone now. For any other one, it is not known if it is lost, also if it was
        // not there before.
        let again = refused.isEmpty ? [] : offScreen()
        let answered = Set((first ?? []).filter { $0.isOpenHere != nil }.map(\.window.number))
        let isAnswered = again.map { refusedNumbers($0, on: mac).isSubset(of: answered) } ?? false
        var numbers = Set(windows.map(\.number))
        for other in (first ?? []) + (again ?? [])
        where other.isOpenHere == true && numbers.insert(other.window.number).inserted {
            windows.append(other.window)
        }
        return Listed(windows: windows, isComplete: first != nil && isAnswered)
    }

    /// The windows that would be out of reach if they are open, but macOS refused to say whether they are.
    private func refusedNumbers(_ windows: [OffScreenWindow], on mac: any MacReader) -> Set<Int> {
        let pids = Set(mac.applications.filter { !$0.isHidden }.map(\.pid))
        return Set(
            windows.filter { $0.isOpenHere == nil && pids.contains($0.window.pid) && $0.window.looksReal && mac.displays.lose($0.window.frame) }
                .map(\.window.number))
    }
}

extension Findings {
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
        case .closed, .skipped: nil
        case .at(let frame, let asked) where target.reaches(frame) && frame.fits(asked, in: target.usable): .moved
        case .at(let frame, _) where target.reaches(frame) && !frame.isClose(to: move.window.frame): .misfit
        case .at: .stuck
        }
    }
}
