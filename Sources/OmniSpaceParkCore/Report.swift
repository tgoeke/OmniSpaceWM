import OmniSpaceParkSettings

/// What a run found and did. An application is listed once for each of its windows.
struct Findings: Sendable {
    var lost = 0
    var toMove: [Application] = []
    var moved: [Application] = []
    /// Moved, but not wholly in view, or with the wrong size.
    var misfit: [Application] = []
    var stuck: [Application] = []
    /// Not known where they are, because there was no answer in time.
    var unconfirmed: [Application] = []
    /// The permission was taken back after the request to move, so nobody can say where they are.
    var mayHaveMoved: [Application] = []
    /// The numbers of these windows.
    var mayHaveMovedNumbers: Set<Int> = []
    var unchecked: [Application] = []
    /// Those that the terminal may not control. Each one that matters is in `unchecked` too.
    var forbidden: Set<Application> = []
    /// Those that the terminal may not control, with a window that would be moved.
    var toAllow: [Application] = []
    /// Those that the terminal may not control and that nobody can add in System Settings, with a lost window that no other
    /// message names.
    var cannotBeAllowed: [Application] = []
    /// Whether macOS shows a lost window of one in `unchecked`.
    var sawLostWindow = false
    var terminal: String?
    /// Of those in `toAllow`.
    var namesInSettings: [Int32: String] = [:]
    /// False before macOS 27.3. The permission is then for all applications, and can only go during the run.
    var canNameApplications = true
    /// Whether macOS has just opened the list of the permission.
    var listIsOpen = false
    var leftBehind = LeftBehind()
    var minimized = 0
    var fullscreen = 0
    var inHiddenApplications = 0
    var hasWindowList = true
    var displaysChanged = false
    /// Whether `parktest` may still need its saved positions.
    var mayBeSaved = false

    /// Whether it found, moved or failed to move a window.
    fileprivate var hasWindows: Bool {
        lost > 0 || sawLostWindow || !leftBehind.isEmpty
            || [toMove, moved, misfit, stuck, unconfirmed, mayHaveMoved, toAllow].contains { !$0.isEmpty }
    }
}

public struct Report: Equatable, Sendable {
    public let lines: [String]
    public let status: Int32
    /// With the lines that are not printed.
    private let loggedLines: [String]

    public var text: String { lines.joined(separator: "\n") }
    public var logText: String { loggedLines.joined(separator: "\n") }

    static func noPermission(
        terminal: String?, for applications: [Application] = [], canNameApplications: Bool, listIsOpen: Bool = false
    ) -> Report {
        Report(
            cannotRun: applications.isEmpty
                ? [Messages.noPermission(terminal, canNameApplications: canNameApplications, listIsOpen: listIsOpen)]
                : Messages.noPermission(terminal, for: applications, isTrusted: false, listIsOpen: listIsOpen))
    }
    static func areRunning(_ managers: [WindowManager]) -> Report { Report(cannotRun: managers.map(Messages.isRunning)) }
    static let noDisplay = Report(cannotRun: [Messages.noDisplay, Messages.nothingWasMoved])

    private init(cannotRun lines: [String]) { (self.lines, loggedLines, status) = (lines, lines, 2) }

    init(_ findings: Findings, options: GatherOptions, targetIsMain: Bool) {
        let display = targetIsMain ? "the main display" : "the largest visible display"
        let moving = options.dryRun ? findings.toMove : findings.moved
        let skipped = Messages.skipped(
            minimized: findings.minimized, fullscreen: findings.fullscreen, hidden: findings.inHiddenApplications)
        var hasList = false
        /// The number is the last line. What was skipped belongs to the first list.
        func list(_ header: String, _ applications: [Application], _ code: MessageCode) -> [String] {
            defer { hasList = true }
            return [header] + perApplication(applications) + (hasList ? [] : [skipped].compactMap(\.self)) + [code.text]
        }
        var lines: [String] = []

        if findings.displaysChanged { lines.append(Messages.displaysChanged) }
        if !moving.isEmpty {
            let header = (options.dryRun ? Messages.wouldMove : Messages.moved)(moving.count, display)
            lines += list(header, moving, options.dryRun ? .wouldMove : .moved)
        }
        for (applications, message, code) in [
            (findings.misfit, Messages.notFullyVisible, MessageCode.notFullyVisible),
            (findings.stuck, Messages.notMoved, .notMoved), (findings.unconfirmed, Messages.notInTime, .notFinished),
        ] where !applications.isEmpty {
            lines += list(message(applications.count), applications, code)
        }
        let silent = findings.unchecked.filter { !findings.forbidden.contains($0) }
        if !silent.isEmpty { lines.append(Messages.noAnswer(from: silent)) }
        if !findings.toAllow.isEmpty {
            lines += Messages.noPermission(findings.terminal, for: findings.toAllow.named(findings.namesInSettings), isTrusted: true, listIsOpen: findings.listIsOpen)
        }
        let named = Set(findings.toAllow.map(\.bundleID))
        let forbidden = findings.unchecked.filter {
            findings.forbidden.contains($0) && !named.contains($0.bundleID) && !findings.cannotBeAllowed.contains($0)
        }
        /// Only for the log if 1001 has already said what to do, and the place where it belongs.
        var unprinted: (lines: [String], at: Int) = ([], 0)
        if !forbidden.isEmpty {
            let message = findings.canNameApplications
                ? Messages.mayNotControl(forbidden, findings.terminal, windowsWereFound: findings.hasWindows)
                : [Messages.noPermission(findings.terminal, canNameApplications: false)]
            if findings.toAllow.isEmpty { lines += message } else { unprinted = (message, lines.count) }
        }
        let mayBeSaved = findings.mayBeSaved
        let left: [([Application], (Int, String) -> String)] = [
            (findings.mayHaveMoved, Messages.mayHaveMoved),
            (findings.leftBehind.unreported + findings.cannotBeAllowed, { Messages.notReported($0, of: $1, mayBeSaved: mayBeSaved) }),
            (findings.leftBehind.maybeSheets, { Messages.stillOutOfReach($0, of: $1, mayBeSaved: mayBeSaved) }),
            (findings.leftBehind.dialogs, Messages.dialog), (findings.leftBehind.lostMeanwhile, Messages.nowOutOfReach),
        ]
        for (applications, message) in left {
            lines += counts(applications).map { message($0.count, $0.name) }
        }
        if !findings.hasWindowList { lines.append(Messages.notChecked) }

        let failed = findings.displaysChanged || !findings.misfit.isEmpty || !findings.unconfirmed.isEmpty
            || !findings.stuck.isEmpty || !findings.unchecked.isEmpty || !findings.toAllow.isEmpty || !findings.leftBehind.isEmpty
            || !findings.hasWindowList
        if lines.isEmpty {
            lines.append(options.all ? Messages.allAreThere(on: display, skipped) : Messages.nothingLost(skipped))
        } else if !hasList, forbidden.isEmpty || !unprinted.lines.isEmpty, let skipped {
            lines.append(skipped)
        }

        self.lines = lines
        loggedLines = lines[..<unprinted.at] + unprinted.lines + lines[unprinted.at...]
        status = failed || options.dryRun && findings.lost > 0 ? 1 : 0
    }
}

private func counts(_ applications: [Application]) -> [(name: String, count: Int)] {
    Dictionary(grouping: applications, by: \.name).map { ($0.key, $0.value.count) }.sorted { $0.name < $1.name }
}

private func perApplication(_ applications: [Application]) -> [String] {
    counts(applications).map { "  \($0.name): \($0.count)" }
}
