import Foundation

/// What a run of `gather-windows` said. Only a whole line with its own number counts, because an application can have
/// any name, also one that looks like a part of a message.
struct GatherAnswer {
    enum List { case moved, wouldMove, notFullyVisible, notMoved, notInTime }
    enum Cause { case noAnswer, mayNotControl, notReported, stillOutOfReach, dialog, nowOutOfReach, mayHaveMoved, wrongPosition }

    /// "  Mail: 2". Nil if there is no number behind the name.
    struct Row {
        let list: List?
        let name: String
        let count: Int?
    }

    struct Problem {
        let cause: Cause
        /// How many it names at most. Nil if the line names one application, whose name can have a comma.
        let applications: Int?
        let text: String
        /// 0 if the line says nothing about windows.
        let windows: Int

        /// Several names stand behind each other, in order. If they can be read in no way or in more than one, the
        /// answer is the whole text, so that no application is named that has nothing to do with it.
        func names(among known: Set<String>) -> [String] {
            guard let applications else { return [text] }
            func readings(_ parts: ArraySlice<String>, after last: String?) -> [[String]] {
                guard !parts.isEmpty else { return [[]] }
                return parts.indices.flatMap { end -> [[String]] in
                    let name = parts[parts.startIndex...end].joined(separator: ", ")
                    guard known.contains(name), last.map({ $0 < name }) ?? true else { return [] }
                    return readings(parts[(end + 1)...], after: name).map { [name] + $0 }
                }
            }
            let found = readings(text.split(separator: ", ", omittingEmptySubsequences: false).map(String.init)[...], after: nil)
                .filter { $0.count <= applications }
            return found.count == 1 ? found[0] : [text]
        }
    }

    private(set) var rows: [Row] = []
    private(set) var problems: [Problem] = []
    /// Whether it says that the permission is missing, without the name of an application.
    private(set) var isPermissionMissing = false
    /// Whether it says in any way that the terminal may not control something.
    var hasMissingPermission: Bool {
        isPermissionMissing || forbiddenApplications > 0 || problems.contains { [.mayNotControl, .mayHaveMoved].contains($0.cause) }
    }
    /// Zeros if a result does not mention it. Nil if this is no result, or if there is only a missing permission in its place.
    private(set) var skipped: (minimized: Int, fullscreen: Int, hidden: Int)?
    private(set) var didMacOSAnswer = true
    private(set) var mayDisplaysHaveChanged = false
    private(set) var wereAllWindowsChecked = true
    /// How many applications the terminal may not control, besides those that are named. Each can be a test application.
    private(set) var forbiddenApplications = 0
    /// False if any line is not known or not at its place, if a list does not add up, or if two parts of the answer never
    /// stand together. Then it is not certain what the command did or would do.
    private(set) var areListsComplete = true
    /// Whether it says that anything went wrong. Then the exit status must not be 0. A log that is missing does not count.
    private(set) var reportsAProblem = false
    /// Whether it has at least one known result.
    private(set) var hasResult = false
    var namesApplicationsToAllow: Bool { problems.contains { $0.cause == .mayNotControl } }
    var isOfADryRun: Bool { hasResult && areListsComplete && rows.allSatisfy { $0.list == .wouldMove } }
    var isOfARealRun: Bool { hasResult && areListsComplete && !rows.contains { $0.list == .wouldMove } }

    init(_ output: String) {
        var list: (kind: List, code: String, left: Int)?
        var lists = 0
        /// Each message can come once, and the ones that name an application once for each, except 1021, which names
        /// them all. All about the permission count as one.
        var messages: Set<String> = []
        /// The messages that never stand beside another one: there was nothing to do, or macOS did not answer.
        var isAlone = false
        func note(_ message: String, isProblem: Bool = true) {
            if !messages.insert(message).inserted { areListsComplete = false }
            if isProblem { reportsAProblem = true }
        }
        /// The list of the applications to allow: the two lines of which one must follow, none after it came, and how
        /// many applications it has named.
        var toAllow: (isOne: Bool, ends: [String], names: Int)?
        /// Those without names, and the lines that must still follow.
        var forbidden: (count: Int, ends: [String])?
        var hasLogProblem = false
        for line in output.split(separator: "\n") {
            if let (count, ends) = forbidden {
                if ends.count == 2 ? line.hasPrefix(ends[0]) && line.hasSuffix(ends[1]) : line == ends[0] {
                    if ends.count == 1 {
                        forbiddenApplications = count
                        note(Self.permissionCode)
                    }
                    forbidden = ends.count == 1 ? nil : (count, [Self.forbiddenCode])
                    continue
                }
                (areListsComplete, forbidden) = (false, nil)
            }
            if let (isOne, ends, names) = toAllow {
                if !ends.isEmpty, line.hasPrefix("  "), !isOne || names == 0 {
                    problems.append(Problem(cause: .mayNotControl, applications: nil, text: String(line.dropFirst(2)), windows: 0))
                    toAllow = (isOne, ends, names + 1)
                    continue
                }
                if ends.contains(String(line)), names > (isOne ? 0 : 1) {
                    toAllow = (isOne, [], names)
                    continue
                }
                if ends.isEmpty, line == Self.permissionCode {
                    toAllow = nil
                    note(Self.permissionCode)
                    continue
                }
                (areListsComplete, toAllow) = (false, nil)
            }
            if let (kind, code, left) = list {
                if left == 0, lists == 1, skipped == nil, let counts = Self.skipped(line, isAlone: true) {
                    skipped = counts
                    continue
                }
                if left == 0, line == code {
                    list = nil
                    note(code, isProblem: code.hasPrefix("ERR"))
                    continue
                }
                if left > 0, let row = Self.row(line, in: kind), let count = row.count, (1...left).contains(count) {
                    rows.append(row)
                    list = (kind, code, left - count)
                    continue
                }
                (areListsComplete, list) = (false, nil)
            }
            if line.hasPrefix(" ") {
                areListsComplete = false
                if let row = Self.row(line, in: nil) { rows.append(row) }
            } else if Self.codes.contains(String(line)) {
                areListsComplete = false
            } else if let (isOne, ends) = Self.startsApplicationsToAllow(line) {
                toAllow = (isOne, ends, 0)
            } else if let count = Self.forbiddenCount(line) {
                let them = count == 1 ? "it" : "them"
                forbidden = (count, [
                    "To include \(them), add \(them) for ", " in System Settings > Privacy & Security > System & App Protection Override and set \(them) to Always.",
                ])
            } else if let start = Self.start(line) {
                if lists == 0, skipped != nil { areListsComplete = false }
                (list, lists) = (start, lists + 1)
            } else if let problem = Self.problem(line) {
                problems.append(problem)
                note("\(problem.cause) \(problem.windows > 0 && problem.cause != .wrongPosition ? problem.text : "")")
            } else if let found = Self.mayBeInvisible.groups(in: line) {
                note("invisible \(found)", isProblem: false)
            } else if Self.permissionMissing.groups(in: line) != nil {
                isPermissionMissing = true
                note(Self.permissionCode)
            } else if Self.nothingToDo.contains(where: { $0.groups(in: line) != nil }) {
                isAlone = true
                note("nothing to do", isProblem: false)
            } else if let counts = Self.skipped(line, isAlone: false) {
                if lists > 0 || skipped != nil { areListsComplete = false }
                skipped = counts
                if Self.skipped(line, isAlone: true) == nil {
                    isAlone = true
                    note("nothing to do", isProblem: false)
                }
            } else if Self.aboutTheLog.groups(in: line) != nil {
                if hasLogProblem { areListsComplete = false }
                hasLogProblem = true
            } else {
                switch line {
                case "macOS did not answer. Nothing was moved. ERR: 1004": 
                    (didMacOSAnswer, isAlone) = (false, true)
                    note("no answer")
                case "The displays may have changed. Run the command again. ERR: 1005":
                    mayDisplaysHaveChanged = true
                    note("displays")
                case "Some windows could not be checked. Run the command again. ERR: 1015":
                    wereAllWindowsChecked = false
                    note("not all")
                default: areListsComplete = false
                }
            }
        }
        if list != nil || toAllow != nil || forbidden != nil { areListsComplete = false }
        if isAlone, messages.count > 1 { areListsComplete = false }
        let hasPlaceForCounts = lists > 0 || !messages.contains(Self.permissionCode)
        if skipped != nil, !hasPlaceForCounts { areListsComplete = false }
        // The line is left out instead.
        if let skipped, skipped == (0, 0, 0) { areListsComplete = false }
        hasResult = !messages.isEmpty
        if skipped == nil, hasResult, didMacOSAnswer, hasPlaceForCounts, areListsComplete { skipped = (0, 0, 0) }
    }

    private static func row(_ line: Substring, in list: List?) -> Row? {
        guard line.hasPrefix("  ") else { return nil }
        let colon = line.lastIndex(of: ":") ?? line.endIndex
        let count = Int(line[colon...].dropFirst(2)).flatMap { line[colon...] == ": \($0)" && countRange.contains($0) ? $0 : nil }
        return Row(list: list, name: String(line[..<colon].dropFirst(2)), count: count)
    }

    // MARK: The messages

    /// No real count is higher, and no sum of those that are not can be too large.
    private static let countRange = 0...999_999
    private static let several = "([2-9]|[1-9][0-9]{1,5})"
    private static let display = "(?:the main display|the largest visible display)"
    private static let again = "Run the command again\\."
    private static let reopen = "(?:Quit and reopen the application|Run \"parktest restore\" first)\\."

    private static let center = "then choose Window > Center in the menu bar\\."

    /// `#` stands for the number of windows or applications, in a line for one and in a line for several.
    private static func message<Kind>(_ kind: Kind, _ one: String, _ more: String, _ code: String = "") -> (Kind, Pattern, Pattern) {
        (kind, Pattern(one + code), Pattern(more.replacing("#", with: several) + code))
    }

    private static let starts: [(List, Pattern, Pattern)] = [
        message(.moved, "Moved one window to \(display):", "Moved # windows to \(display):"),
        message(.wouldMove, "Would move one window to \(display):", "Would move # windows to \(display):"),
        message(
            .notFullyVisible, "Moved one window, but it's not fully visible or has the wrong size:",
            "Moved # windows, but they're not fully visible or have the wrong size:"),
        message(.notMoved, "Could not move one window:", "Could not move # windows:"),
        message(
            .notInTime, "One window may not have moved in time\\. Run this again:",
            "# windows may not have moved in time\\. Run this again:"),
    ]

    private static func code(behind list: List) -> String {
        switch list {
        case .moved: "MSG: 1104"
        case .wouldMove: "MSG: 1103"
        case .notFullyVisible: "ERR: 1006"
        case .notMoved: "ERR: 1007"
        case .notInTime: "ERR: 1008"
        }
    }

    private static let permissionCode = "ERR: 1001"
    private static let forbiddenCode = "ERR: 1010"
    private static let codes = Set(starts.map { code(behind: $0.0) } + [permissionCode, forbiddenCode])

    private static let oneForbidden = Pattern("(?:No windows out of reach were found, but one|One) application could not be checked\\.")
    private static let moreForbidden = Pattern("(?:No windows out of reach were found, but )?\(several) applications could not be checked\\.")

    private static func forbiddenCount(_ line: Substring) -> Int? {
        oneForbidden.groups(in: line) != nil ? 1 : moreForbidden.groups(in: line)?.first.flatMap(Int.init)
    }

    private static let permissionMissing = Pattern(
        ".+ needs permission to control other applications\\. Allow it in System Settings > Privacy & Security > "
            + "(?:System & App Protection Override|Device Control and Data Access), then run the command again\\. ERR: 1001")
    private static let toAllowOne = Pattern("(.+) needs permission to move the windows of this application:")
    private static let toAllowSeveral = Pattern("(.+) needs permission to move the windows of these applications:")

    /// Whether it is one application, and how the list can end: if the terminal may control nothing yet, or only others.
    /// Nil for any other line. The text for a list that `gather-windows` has opened never reaches a program.
    private static func startsApplicationsToAllow(_ line: Substring) -> (isOne: Bool, ends: [String])? {
        let one = toAllowOne.groups(in: line)
        guard let terminal = (one ?? toAllowSeveral.groups(in: line))?.first else { return nil }
        let add = one == nil ? "add the applications and set them to Always" : "add the application and set it to Always"
        let name = terminal == "The application that runs this command" ? "the application that runs this command" : terminal
        let path = "System Settings > Privacy & Security > System & App Protection Override"
        return (one != nil, [
            "Add \(name) in \(path), then run the command again.",
            "In \(path), click ⓘ beside \(name), \(add). Then run the command again.",
        ])
    }

    private static let applications: [(Cause, Pattern, Pattern)] = [
        message(
            .noAnswer, "One application did not answer \\((.+)\\)\\.", "# applications did not answer \\((.+)\\)\\.", " ERR: 1009"),
    ]

    private static let windows: [(Cause, Pattern, Pattern)] = [
        message(
            .notReported, "Could not move one application window \\((.+)\\)\\. \(reopen)",
            "Could not move # application windows \\((.+)\\)\\. \(reopen)", " ERR: 1011"),
        message(
            .stillOutOfReach, "One application window \\((.+)\\) is still out of reach\\. \(reopen)",
            "# application windows \\((.+)\\) are still out of reach\\. \(reopen)", " ERR: 1012"),
        message(
            .dialog, "Could not move one application dialog or panel \\((.+)\\)\\.",
            "Could not move # application dialogs or panels \\((.+)\\)\\.", " ERR: 1013"),
        message(
            .nowOutOfReach, "One application window \\((.+)\\) is now out of reach\\. \(again)",
            "# application windows \\((.+)\\) are now out of reach\\. \(again)", " ERR: 1014"),
        message(
            .mayHaveMoved, "One application window \\((.+)\\) may have moved\\.",
            "# application windows \\((.+)\\) may have moved\\.", " ERR: 1020"),
        message(
            .wrongPosition, "One application window \\((.+)\\) may still be invisible\\. Click \\1 in the Dock, \(center)",
            "# application windows \\((.+)\\) may still be invisible\\. Click \\2 in the Dock, \(center)", " ERR: 1021"),
    ]
    private static let wrongPositions = Pattern(
        "\(several) application windows \\((.+, .+)\\) may still be invisible\\. Click each application in the Dock, \(center) ERR: 1021")

    /// Beside a list, for a window that was found because of its position. One can still be so, and another one not any more.
    private static let mayBeInvisible = Pattern(
        "((?:One application window|\(several) application windows) \\((?:.+)\\)) may (be|have been) invisible\\. MSG: 1105")

    /// At the end of a run, which does not change its result.
    private static let aboutTheLog = Pattern("The log of this run is not complete: .+ ERR: 1016|The log could not be written in .+ ERR: 1017")

    private static let counts = "\\[Skipped: ([0-9]{1,6}) minimized, ([0-9]{1,6}) fullscreen, ([0-9]{1,6}) hidden\\]"
    private static let nothingToDo = [
        Pattern("No windows out of reach on the visible Spaces\\. MSG: 1101"),
        Pattern("Every standard window is already on \(display)\\. MSG: 1102"),
    ]
    /// Alone, or in one of the two sentences for a run that had nothing to do.
    private static let alone = Pattern(counts)
    private static let summaries = [
        alone, Pattern("No windows out of reach on the visible Spaces\\. \(counts) MSG: 1101"),
        Pattern("Every standard window is already on \(display)\\. \(counts) MSG: 1102"),
    ]

    private static func start(_ line: Substring) -> (List, String, Int)? {
        for (list, one, more) in starts {
            if one.groups(in: line) != nil { return (list, code(behind: list), 1) }
            if let found = more.groups(in: line), let count = Int(found[0]) { return (list, code(behind: list), count) }
        }
        return nil
    }

    private static func problem(_ line: Substring) -> Problem? {
        for (cause, one, more) in applications {
            if let found = one.groups(in: line) { return Problem(cause: cause, applications: nil, text: found[0], windows: 0) }
            if let found = more.groups(in: line) {
                return Problem(cause: cause, applications: Int(found[0]), text: found[1], windows: 0)
            }
        }
        for (cause, one, more) in windows {
            if let found = one.groups(in: line) { return Problem(cause: cause, applications: nil, text: found[0], windows: 1) }
            if let found = more.groups(in: line), let count = Int(found[0]) {
                return Problem(cause: cause, applications: nil, text: found[1], windows: count)
            }
        }
        if let found = wrongPositions.groups(in: line), let count = Int(found[0]) {
            return Problem(cause: .wrongPosition, applications: count, text: found[1], windows: count)
        }
        return nil
    }

    private static func skipped(_ line: Substring, isAlone: Bool) -> (minimized: Int, fullscreen: Int, hidden: Int)? {
        guard let found = (isAlone ? [alone] : summaries).lazy.compactMap({ $0.groups(in: line) }).first, let minimized = Int(found[0]),
            let fullscreen = Int(found[1]), let hidden = Int(found[2])
        else { return nil }
        return (minimized, fullscreen, hidden)
    }
}

/// Fits a whole line only.
struct Pattern: Sendable {
    private let expression: NSRegularExpression

    /// Only for fixed texts.
    init(_ text: String) { expression = try! NSRegularExpression(pattern: "\\A(?:\(text))\\z") }

    /// What each group stands for.
    func groups(in line: some StringProtocol) -> [String]? {
        let line = String(line)
        return expression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)).map { match in
            (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: line).map { String(line[$0]) } }
        }
    }
}

extension Run {
    var answer: GatherAnswer { GatherAnswer(output) }
    var isOfADryRun: Bool { answer.isOfADryRun && isStatusPossible }
    var isOfARealRun: Bool { answer.isOfARealRun && isStatusPossible }
    private var isStatusPossible: Bool { status != 0 || !answer.reportsAProblem }
}
