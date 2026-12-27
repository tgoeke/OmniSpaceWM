import OmniSpaceParkSettings
import TestAppCore

/// Why a check could not start or go on.
struct CannotCheck: Error {
    var reason: String

    static func wouldMove(_ applications: Set<String>) -> CannotCheck {
        CannotCheck(
            reason: "Not a test window, but out of reach: \(applications.sorted().joined(separator: ", ")). "
                + "The rescue would move it. Bring it back first.")
    }
}

extension CannotCheck {
    static func noAnswer(from applications: Set<String>) -> CannotCheck {
        CannotCheck(
            reason: "gather-windows did not get an answer from, or cannot move a window of: "
                + "\(applications.sorted().joined(separator: ", ")). Wait until it answers, then run this again.")
    }

    static func missingPermission(in answer: GatherAnswer) -> CannotCheck? {
        !answer.hasMissingPermission ? nil : CannotCheck(
            reason: answer.isPermissionMissing
                ? "The terminal needs permission to control other applications. gather-windows says how to give it."
                : "The terminal may control only some applications, and this check needs all of them.")
    }
}

/// What every check that runs `gather-windows` must know first.
extension Desk {
    func allWindows() throws(CannotCheck) -> [Window] {
        guard let windows = windows() else { throw CannotCheck(reason: "macOS gave no window list.") }
        return windows
    }

    func confirmReady() throws(CannotCheck) -> Screen {
        try confirmNoWindowManager()
        guard isTrusted else {
            throw CannotCheck(
                reason: "The terminal needs permission to control other applications. Allow it in System Settings > "
                    + "Privacy & Security > "
                    + "\(canNameApplications ? "System & App Protection Override" : "Device Control and Data Access"), then run this again.")
        }
        guard !testApplicationIsRunning else {
            throw CannotCheck(reason: "A test application is already running. Close it first.")
        }
        guard let main = screens.first(where: \.isMain), !main.isParking else {
            throw CannotCheck(reason: "The main display was not found, or it is the parking display.")
        }
        try confirmNoneIsLost(try allWindows())
        return main
    }

    func confirmNoWindowManager() throws(CannotCheck) {
        let names = windowManagers.map(\.rawValue).joined(separator: " and ")
        if !names.isEmpty {
            throw CannotCheck(reason: "\(names) \(windowManagers.count > 1 ? "are running. Quit them" : "is running. Quit it") first.")
        }
    }

    func confirmNoneIsLost(_ windows: [Window]) throws(CannotCheck) {
        // gather-windows only prints names, so a window of such an application would pass for a test window.
        if let other = otherTestApplications.min() {
            throw CannotCheck(reason: "A test application that this check did not start is running (process \(other)). Quit it first.")
        }
        let screens = screens
        let lost = windows.filter {
            !$0.isTest && $0.isOnScreen && $0.looksReal && screens.areOutOfReach($0.frame)
        }
        if !lost.isEmpty { throw CannotCheck.wouldMove(Set(lost.map(\.application))) }

        // macOS does not always count a window as on screen if it is wholly outside every display, and the
        // application may not report it. Then nothing else would notice it. Closed windows stay in the list too.
        let outside = windows.filter {
            !$0.isTest && !$0.isOnScreen && $0.looksReal && screens.areWhollyBeside($0.frame)
                && isOpen($0)
        }
        guard outside.isEmpty else {
            throw CannotCheck(
                reason: "Not a test window, but outside every display: "
                    + "\(Set(outside.map(\.application)).sorted().joined(separator: ", ")). "
                    + "Bring it back first.")
        }
    }

    /// Only names that macOS gives are printed, because a faulty command could print a title.
    func printable(_ names: Set<String>) throws(CannotCheck) -> Set<String> {
        let known = names.intersection(try allWindows().map(\.application))
        return known.isEmpty ? ["an unknown application"] : known
    }

    /// Those that have a window, and the test applications.
    func applicationNames() throws(CannotCheck) -> Set<String> {
        Set(try allWindows().map(\.application) + TestAppKind.allCases.map(\.name))
    }

    /// An application that did not answer can have a lost window, which the next run would move.
    func confirmAllWereChecked(by run: Run) throws(CannotCheck) {
        let answer = run.answer
        guard answer.didMacOSAnswer else {
            throw CannotCheck(reason: "macOS did not answer gather-windows.")
        }
        if answer.mayDisplaysHaveChanged {
            throw CannotCheck(reason: "gather-windows found that the displays may have changed.")
        }
        if let missing = CannotCheck.missingPermission(in: answer) { throw missing }
        let known = try applicationNames()
        let others = Set(answer.problems.flatMap { $0.names(among: known) }).subtracting(TestAppKind.allCases.map(\.name))
        if !others.isEmpty { throw CannotCheck.noAnswer(from: try printable(others)) }
        if !answer.wereAllWindowsChecked {
            throw CannotCheck(reason: "gather-windows could not check some windows.")
        }
    }
}
