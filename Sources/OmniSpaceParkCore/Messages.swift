import OmniSpaceParkSettings

/// Every text of `gather-windows`, except the usage and the version. Those of `parktest` are in ParkingMessages.swift.
/// A changed text must also change in docs/message-codes.md and in KnownLines.swift, and the tests say so.
public enum Messages {
    // MARK: Nothing is wrong

    static func nothingLost(_ skipped: String?) -> String {
        coded(.nothingLost, "No windows out of reach on the visible Spaces." + (skipped.map { " " + $0 } ?? ""))
    }
    static func allAreThere(on display: String, _ skipped: String?) -> String {
        coded(.allAreThere, "Every standard window is already on \(display)." + (skipped.map { " " + $0 } ?? ""))
    }
    // A list and the line of its code follow the next two.
    static func moved(_ count: Int, to display: String) -> String { "Moved \(windows(count)) to \(display):" }
    static func wouldMove(_ count: Int, to display: String) -> String { "Would move \(windows(count)) to \(display):" }
    /// Beside one of the two. `isPast`: the application and macOS agree again.
    static func mayBeInvisible(_ count: Int, of name: String, isPast: Bool) -> String {
        coded(.mayBeInvisible, "\(number(count, "One")) application \(plural("window", count)) (\(name)) may \(isPast ? "have been" : "be") invisible.")
    }
    /// Nil if there is nothing to say.
    static func skipped(minimized: Int, fullscreen: Int, hidden: Int) -> String? {
        minimized + fullscreen + hidden == 0
            ? nil : "[Skipped: \(minimized) minimized, \(fullscreen) fullscreen, \(hidden) hidden]"
    }

    // MARK: Nothing was done

    /// macOS 27.3 has another list in System Settings than the versions before it. The list "Accessibility" is a wrong one.
    static func noPermission(_ terminal: String?, canNameApplications: Bool, listIsOpen: Bool = false) -> String {
        let name = terminal ?? sameTerminal
        let step = !listIsOpen
            ? "Allow it in System Settings > Privacy & Security > "
                + (canNameApplications ? "System & App Protection Override" : "Device Control and Data Access")
            : inOpenList + (canNameApplications ? "click + and add \(name)" : "turn on \(name) or add it with +")
        return coded(
            .noPermission, "\(terminal ?? unknownTerminal) needs permission to control other applications. \(step), then run the command again.")
    }
    /// From macOS 27.3. The same number, because the same permission is missing. Two can have the same name.
    /// `isTrusted`: the terminal is in the list already, because it may control others.
    static func noPermission(
        _ terminal: String?, for applications: [Application], isTrusted: Bool, listIsOpen: Bool = false
    ) -> [String] {
        let names = Dictionary(applications.map { ($0.bundleID, $0.name) }, uniquingKeysWith: { first, _ in first }).values.sorted()
        let isOne = names.count == 1
        let name = terminal ?? sameTerminal
        let path = "System Settings > Privacy & Security > System & App Protection Override"
        let add = isOne ? "add the application and set it to Always" : "add the applications and set them to Always"
        let step = switch (isTrusted, listIsOpen) {
        case (false, false): "Add \(name) in \(path), then run the command again."
        case (false, true): inOpenList + "click + and add \(name), then run the command again."
        case (true, _): (listIsOpen ? inOpenList : "In \(path), ") + "click ⓘ beside \(name), \(add). Then run the command again."
        }
        return ["\(terminal ?? unknownTerminal) needs permission to move the windows of \(isOne ? "this application" : "these applications"):"]
            + names.map { "  \($0)" }
            + [step, MessageCode.noPermission.text]
    }
    static func isRunning(_ manager: WindowManager) -> String {
        coded(.windowManagerIsRunning, "\(manager.rawValue) is running. Quit it first, or use --force.")
    }
    static let missionControlIsOpen = coded(.missionControlIsOpen, "Mission Control is open. Close it, then run the command again.")
    static let noDisplay = coded(.noDisplay, "No visible display was found.")
    static let nothingWasMoved = "Nothing was moved."
    public static let noAnswerFromMacOS = coded(.noAnswerFromMacOS, "macOS did not answer. Nothing was moved.")

    // MARK: A list and the line of its code follow

    static func notFullyVisible(_ count: Int) -> String {
        "Moved \(windows(count)), but \(count == 1 ? "it's" : "they're") not fully visible or \(count == 1 ? "has" : "have") the wrong size:"
    }
    static func notMoved(_ count: Int) -> String { "Could not move \(windows(count)):" }
    static func notInTime(_ count: Int) -> String {
        "\(number(count, "One")) \(plural("window", count)) may not have moved in time. Run this again:"
    }

    // MARK: Something may be left

    static let displaysChanged = coded(.displaysChanged, "The displays may have changed. Run the command again.")
    static let notChecked = coded(.notChecked, "Some windows could not be checked. Run the command again.")
    static func noAnswer(from applications: [Application]) -> String {
        let count = processes(applications)
        return coded(.noAnswer, "\(number(count, "One")) \(plural("application", count)) did not answer (\(list(applications))).")
    }
    /// From macOS 27.3. Without names, because there can be many. `windowsWereFound`: other lines say which.
    static func mayNotControl(_ applications: [Application], _ terminal: String?, windowsWereFound: Bool) -> [String] {
        let count = processes(applications)
        let them = count == 1 ? "it" : "them"
        return [
            (windowsWereFound ? number(count, "One") : "No windows out of reach were found, but \(number(count, "one"))")
                + " \(plural("application", count)) could not be checked.",
            "To include \(them), add \(them) for \(terminal ?? "your terminal application") in System Settings > Privacy & Security > "
                + "System & App Protection Override and set \(them) to Always.",
            MessageCode.mayNotControl.text,
        ]
    }
    static func notReported(_ count: Int, of name: String, mayBeSaved: Bool) -> String {
        coded(.notReported, "Could not move \(number(count, "one")) application \(plural("window", count)) (\(name)). "
            + reopen(mayBeSaved))
    }
    static func stillOutOfReach(_ count: Int, of name: String, mayBeSaved: Bool) -> String {
        coded(.stillOutOfReach, "\(outOfReach(count, of: name, "still")) \(reopen(mayBeSaved))")
    }
    static func dialog(_ count: Int, of name: String) -> String {
        coded(.dialog, "Could not move \(number(count, "one")) application \(plural("dialog", count)) or \(plural("panel", count)) (\(name)).")
    }
    static func nowOutOfReach(_ count: Int, of name: String) -> String {
        coded(.nowOutOfReach, "\(outOfReach(count, of: name, "now")) Run the command again.")
    }

    static func mayHaveMoved(_ count: Int, of name: String) -> String {
        coded(.mayHaveMoved, "\(number(count, "One")) application \(plural("window", count)) (\(name)) may have moved.")
    }
    /// One line for all of them. The menu bar belongs to the application in front, so the Dock comes first.
    static func wrongPosition(of applications: [Application]) -> String {
        let count = applications.count
        let names = list(applications)
        let toClick = Set(applications.map(\.name)).count == 1 ? names : "each application"
        return coded(.wrongPosition, "\(number(count, "One")) application \(plural("window", count)) (\(names)) may still be invisible. "
            + "Click \(toClick) in the Dock, then choose Window > Center in the menu bar.")
    }

    // MARK: Beside the result

    /// `text` is the one of `LogFile`, which `parktest` prints too.
    public static func log(_ text: String) -> String {
        coded(text.hasPrefix("The log of this run is not complete") ? .logIsNotComplete : .noLog, text)
    }
    public static func badArguments(_ tool: String, _ mistake: String) -> String { coded(.badArguments, "\(mistake) Run \"\(tool) --help\".") }
    public static let defaultsWereUsed = coded(.settingsMistakes, "The defaults were used.")

    // MARK: Parts

    private static let unknownTerminal = "The application that runs this command"
    private static let sameTerminal = "the application that runs this command"
    private static let inOpenList = "In the list that just opened, "
    /// After quitting, `parktest restore` can return no window of the application any more.
    private static func reopen(_ mayBeSaved: Bool) -> String {
        mayBeSaved ? "Run \"parktest restore\" first." : "Quit and reopen the application."
    }

    static func number(_ count: Int, _ one: String) -> String { count == 1 ? one : "\(count)" }
    static func plural(_ word: String, _ count: Int) -> String { count == 1 ? word : word + "s" }
    private static func windows(_ count: Int) -> String { "\(number(count, "one")) \(plural("window", count))" }
    /// Two running applications can have the same name, which is listed once.
    private static func processes(_ applications: [Application]) -> Int { Set(applications.map(\.pid)).count }
    private static func list(_ applications: [Application]) -> String {
        Set(applications.map(\.name)).sorted().joined(separator: ", ")
    }
    private static func outOfReach(_ count: Int, of name: String, _ when: String) -> String {
        "\(number(count, "One")) application \(plural("window", count)) (\(name)) \(count == 1 ? "is" : "are") \(when) out of reach."
    }
}

func coded(_ code: MessageCode, _ text: String) -> String { "\(text) \(code.text)" }
