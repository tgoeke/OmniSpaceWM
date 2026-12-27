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
            for move in moves { findings.add(landings[move.window.id], of: move, on: target, wasChanged: mover.changed.contains(move.window.id)) }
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
    /// fullscreen windows from others. Nobody can add an application without a bundle ID. macOS lists the windows
    /// without the permission.
    private func applicationsToAllow(among applications: [Application], _ windows: [ListedWindow], on mac: any MacReader) -> [Application] {
        guard mac.canNameApplications else { return [] }
        return applications.filter { application in
            application.bundleID != nil && windows.contains { isLost($0, of: application, on: mac) != nil }
        }
    }

    /// Nil if this run would not move it, as far as the list of macOS shows it.
    private func isLost(_ listed: ListedWindow, of application: Application, on mac: any MacReader) -> Bool? {
        guard let target = mac.displays.target, listed.pid == application.pid, listed.looksReal else { return nil }
        let window = AppWindow(id: 0, kind: .ordinary, frame: listed.frame)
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

        mutating func update(_ landings: [Int: Landing]) {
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
        let reported = answers.compactMapValues { try? $0.get() }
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
        let known = Set((listed ?? []).map(\.number))
        findings.leftBehind = LeftBehind(list, reported: reported, known: known, displays: mac.displays)
        let seen = Seen(reported: reported, listed: listed ?? [], known: known)

        var chosen: [(application: Application, window: AppWindow)] = []
        for application in applications {
            for window in reported[application] ?? [] {
                let choice = Choice(
                    window, inHiddenApplication: application.isHidden, displays: mac.displays, target: target,
                    all: options.all)
                if case .move(let isLost) = choice {
                    if isLost { findings.lost += 1 }
                    chosen.append((application, window))
                } else {
                    findings.count(choice)
                }
            }
        }
        findings.toMove = chosen.map(\.application)

        // Back to front, so that each window leaves the title bar of the one behind it in view.
        let depths = list.depths
        chosen.sort { depths[$0.window.id] ?? .max > depths[$1.window.id] ?? .max }
        var placement = Placement(area: target.usable)
        let moves = chosen.map {
            Move(application: $0.application, window: $0.window, target: placement.place($0.window.frame.size))
        }
        return (findings, moves, seen)
    }

    /// A window can be on its way somewhere during the first look, and a sheet follows the
    /// window that was moved. And any window can get lost during the run, also one that was minimized before.
    private func lookAgain(
        at mac: any MacReader, _ changes: DisplayChanges, _ seen: Seen, _ findings: inout Findings
    ) {
        if options.dryRun, !findings.leftBehind.isEmpty { Thread.sleep(forTimeInterval: limits.settle.inSeconds) }
        let deadline = lastAnswer
        findings.displaysChanged = runTogether([0], until: deadline) { _ in changes.wereSeen() }[0] ?? true
        guard let listed = listedWindows(on: mac, until: deadline) else {
            findings.hasWindowList = false
            findPermissions(in: seen.listed, on: mac, &findings)
            return
        }
        if !listed.isComplete { findings.hasWindowList = false }
        var windows = listed.windows
        // Only a complete list shows that a window has closed.
        if !listed.isComplete {
            let now = Set(windows.map(\.number))
            windows += seen.listed.filter { !now.contains($0.number) && $0.isLost(on: mac.displays) }
        }
        let list = WindowList(windows, reported: seen.reported)
        findings.leftBehind = LeftBehind(list, reported: seen.reported, known: seen.known, displays: mac.displays)
        let now = Set(windows.map(\.number))
        let earlier = listed.isComplete ? [] : seen.listed.filter { !now.contains($0.number) }
        // A silent helper had no window before.
        let lost = Set(windows.filter { $0.isLost(on: mac.displays) }.map(\.pid))
        findings.unchecked += mac.applications.filter {
            seen.reported[$0] == nil && lost.contains($0.pid) && !findings.unchecked.contains($0)
        }
        findPermissions(in: windows + earlier, on: mac, &findings)
    }

    /// What the applications without an answer have to do with the permission, and with a window that macOS shows.
    private func findPermissions(in windows: [ListedWindow], on mac: any MacReader, _ findings: inout Findings) {
        // A missing permission can look like silence, also of one that has not answered yet. Asked only now, because a
        // rescue must not wait for it, and because only the request for the windows makes macOS show its dialog for
        // "Ask First".
        let silent = findings.unchecked.filter { !findings.forbidden.contains($0) }
        let mayControl = runTogether(Array(Set(silent)), until: messageEnd) { mac.mayControl($0) }
        findings.forbidden.formUnion(silent.filter { (mayControl[$0] ?? nil) == false })

        let forbidden = mac.applications.filter(findings.forbidden.contains)
        findings.toAllow = applicationsToAllow(among: forbidden, windows, on: mac)
        findings.sawLostWindow = findings.unchecked.contains { application in
            windows.contains { isLost($0, of: application, on: mac) == true }
        }
        guard mac.canNameApplications else { return }
        let named = findings.leftBehind.numbers.union(findings.mayHaveMovedNumbers)
        findings.cannotBeAllowed = forbidden.filter { $0.bundleID == nil }.flatMap { application in
            windows.filter { !named.contains($0.number) && isLost($0, of: application, on: mac) == true }.map { _ in application }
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
            windows.filter { $0.isOpenHere == nil && pids.contains($0.window.pid) && $0.window.isLost(on: mac.displays) }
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

    fileprivate mutating func add(_ landing: Landing?, of move: Move, on target: Display, wasChanged: Bool) {
        switch landing {
        case .closed: break
        case .skipped(.other): stuck.append(move.application)
        case .skipped(let choice): count(choice)
        case .at(let frame, let asked) where target.reaches(frame) && frame.fits(asked, in: target.usable):
            moved.append(move.application)
        case .at(let frame, _) where target.reaches(frame) && !frame.isClose(to: move.window.frame):
            misfit.append(move.application)
        case .at: stuck.append(move.application)
        case nil:
            // Not a matter of time if the permission has gone.
            if !forbidden.contains(move.application) {
                unconfirmed.append(move.application)
            } else if wasChanged {
                mayHaveMoved.append(move.application)
                if let number = move.window.number { mayHaveMovedNumbers.insert(number) }
            }
        }
    }
}
