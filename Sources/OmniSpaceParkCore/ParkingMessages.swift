import OmniSpaceParkSettings

/// What `parktest` prints, and what only its log says.
struct Notice: Equatable, Sendable {
    let text: String
    var details: [String] = []
}

/// Every numbered text of `parktest` that `gather-windows` does not have. The same pages and tests go with them.
extension Messages {
    private static func windows(_ names: [String]) -> String {
        "\(number(names.count, "One")) application \(plural("window", names.count))"
    }
    /// Each name once.
    private static func list(_ names: [String]) -> String { Set(names).sorted().joined(separator: ", ") }
    private static func isOrAre(_ names: [String]) -> String { names.count == 1 ? "it is" : "they are" }
    private static func them(_ names: [String]) -> String { names.count == 1 ? "it" : "them" }
    private static func restore(_ isAgain: Bool) -> String { "run \"parktest restore\"\(isAgain ? " again" : "")" }

    // MARK: Progress, without a number

    static let addingDisplay = "Adding the parking display. The screens may blink."
    static func hiding(_ count: Int, for time: String) -> String {
        "Hiding \(number(count, "one")) \(plural("window", count)) for \(time). Press Ctrl-C to stop."
    }
    static func fighting(for time: String) -> String {
        "Moving a test window to the parking display for up to \(time). Press Ctrl-C to stop."
    }
    static func reopening(_ application: String) -> String {
        "Hiding, quitting and reopening \(application). Press Ctrl-C to stop."
    }
    static func returningAgain(_ names: [String]) -> String { "macOS moved windows. Returning them (\(list(names)))." }
    static let watching = "Checking that the windows stay. Do not touch anything yet."
    static let waitingAfterSleep = "The Mac slept. Waiting for the displays to stabilize."
    static let waitingForDisplays = "Waiting for the displays to stabilize."
    public static let stopping = "Stopping. Waiting until every window is back."
    static let savedWasKept = "The saved window positions were kept."

    // MARK: Nothing was started

    static let lastTestNotFinished = coded(.lastTestNotFinished, "Window positions of an earlier test are still saved. Run \"parktest restore\" first.")
    static let anotherParktest = coded(.anotherParktest, "Another parktest is running. Wait until it ends.")
    static let noLock = coded(.noLock, "It is not known whether another parktest is running, because the lock file could not be opened.")
    static func quitFirst(_ manager: WindowManager) -> String {
        coded(.managerIsRunning, "\(manager.rawValue) is running. Quit it first.")
    }
    static let correctSettings = coded(
        .correctSettings, "Correct the settings file first. \"parktest settings\" lists every setting.")
    static let noGatherWindows = coded(.noGatherWindows, "gather-windows is missing. Put it in the folder of parktest.")
    static let noParkingDisplay = coded(.noParkingDisplay, "This version of macOS cannot create the parking display.")
    static let noWindowNumbers = coded(.noWindowNumbers, "parktest cannot identify windows on this version of macOS.")
    static func noTestApp(_ name: String) -> String {
        coded(.noTestApp, "\(name) is missing. Run \"make apps\", then run parktest from the folder \".build/release\".")
    }
    static func testAppIsRunning(_ name: String) -> String {
        coded(.testAppIsRunning, "\(name) is already running. Quit it first.")
    }
    static func positionNotDeleted(_ name: String, _ command: String) -> String {
        coded(.positionNotDeleted, "The saved position of \(name) could not be deleted. Run this command: \(command)")
    }
    static func appNotOpen(_ name: String) -> String {
        coded(.appNotOpen, "\(name) is not open. Use the name in its menu bar.")
    }
    static func appNotClear(_ name: String, _ ids: [String]) -> String {
        coded(.appNotClear, "\(name) fits several applications. Use one of these: \(ids.joined(separator: ", ")).")
    }
    static func appHasCopies(_ name: String, _ count: Int) -> String {
        coded(.appHasCopies, "\(name) is open \(count) times. Quit all but one.")
    }
    static func noWindowInView(_ name: String) -> String {
        coded(.noWindowInView, "\(name) has no ordinary window in view.")
    }
    static let noTerminal = coded(.noTerminal, "The terminal application was not found, so no window was hidden.")
    static let nothingToHide = coded(.nothingToHide, "There is no window to hide.")
    static func parkingDisplayExists(_ name: String) -> String {
        coded(.parkingDisplayExists, "A parking display is already present (\(name)). Wait until it is gone, then try again.")
    }
    static func noResolution(_ name: String) -> String {
        coded(.noResolution, "macOS did not give the resolution of \(name). Try again.")
    }
    static let noMacStart = coded(.noMacStart, "macOS did not say when the Mac started. Run the command again.")

    // MARK: A test stopped

    static func stopped(_ stop: Stop) -> Notice {
        func so(_ code: MessageCode, _ cause: String, _ details: String...) -> Notice {
            Notice(text: coded(code, "\(cause), so the test stopped."), details: details)
        }
        return switch stop {
        case .notSaved: Notice(text: coded(.notSaved, "The window positions could not be saved, so no window was moved."))
        case .slept: so(.slept, "The Mac slept")
        case .unsteadyAfterSleep(let waited):
            so(
                .unsteadyAfterSleep, "The displays did not stabilize after the Mac slept",
                "The displays did not become steady within \(waited.plainText) after the Mac woke.")
        case .requested: Notice(text: coded(.stoppedEarly, "The test was stopped early."))
        case .displaysMoved:
            Notice(
                text: coded(.displaysRearranged, "macOS rearranged the displays. Run the test again with --put-back."),
                details: ["The test stopped, because macOS moved a physical display."])
        case .displaysMovedDuringInput:
            Notice(
                text: coded(.displayMovedDuringInput, "A display was moved during the test so the test stopped."),
                details: ["It moved while the mouse or the keyboard was used, so parktest did not put it back."])
        case .putBackFailed: so(.putBackFailed, "A display could not be put back")
        case .displaysChanged: so(.displaysChangedInTest, "A display was connected, disconnected or changed")
        case .displaysUnsteady: so(.displaysUnsteady, "The displays kept changing")
        case .displaysNotListed: so(.displaysNotListed, "macOS did not list the displays")
        case .notCreated: so(.notCreated, "macOS did not create the parking display")
        case .neverAppeared: so(.notShown, "The parking display did not appear")
        case .wrongNumbers: so(.wrongNumbers, "macOS gave the parking display wrong numbers")
        case .notPlaced: so(.notPlaced, "macOS did not put the parking display in its place")
        case .misplaced(let frame):
            so(.notPlaced, "macOS did not put the parking display in its place", "macOS put the parking display \(frame.text).")
        case .mirrored: so(.mirrored, "macOS mirrored the parking display")
        case .parkingDisplayChanged: so(.parkingDisplayLost, "The parking display moved or disappeared")
        case .windowNotOpened(let display): so(.testWindowNotOpened, "No test window opened on \(display)")
        case .noAnswer(let application): so(.applicationSilent, "\(application) did not answer")
        case .appNotOpened(let application): so(.appWindowNotOpened, "\(application) did not open its window")
        case .windowClosed(let application): so(.windowClosedInTest, "The window of \(application) was closed")
        case .notHidden(let application): so(.notHidden, "The window of \(application) could not be hidden")
        case .didNotQuit(let application): so(.didNotQuit, "\(application) did not quit normally")
        case .didNotReopen(let application): so(.didNotReopen, "\(application) did not open again")
        }
    }

    // MARK: Displays

    static func displayNotAsBefore(_ name: String) -> String {
        coded(.displayNotAsBefore, "\(name) is not as before. Correct it in System Settings > Displays.")
    }
    static func displayGone(_ name: String) -> String {
        coded(.displayGone, "\(name) is no longer connected. Reconnect it, then run \"parktest plan\" to check the displays.")
    }
    static func displayAdded(_ name: String) -> String { coded(.displayAdded, "\(name) was connected during the test.") }
    static func displaysNotCompared(_ names: [String]) -> String {
        coded(.displaysNotCompared, "The displays could not be compared (\(list(names))). Run \"parktest plan\" to check them.")
    }
    static let parkingDisplayLeft = coded(
        .parkingDisplayLeft, "The parking display is still present. Run \"parktest plan\" to check the displays.")
    static let parkingDisplayLate = coded(.parkingDisplayLate, "The parking display took longer than expected to disappear.")
    static func wrongName(_ name: String) -> String {
        coded(.wrongName, "macOS gave the parking display the wrong name (\(name)).")
    }
    /// The put-back only lasts until `parktest` ends, so this takes the place of "The displays are as before."
    static func displayIsBack(_ name: String, hasMoved: Bool, wasPutBack: Bool, after outcome: Outcome? = nil) -> String {
        coded(.displayIsBack, (outcome.map { $0.text + " " } ?? "") + "\(name) \(hasMoved ? "moved" : "changed") and "
            + (wasPutBack ? "was put back. Run \"parktest plan\" to check the displays." : "is back."))
    }

    // MARK: Windows. Each takes the application of every window

    static func notReturned(_ names: [String]) -> String {
        coded(.notReturned, "\(windows(names)) did not return (\(list(names))). Run \"parktest restore\", then "
            + "\"gather-windows\" if \(isOrAre(names)) still missing.")
    }
    static func notReturnedByRestore(_ names: [String]) -> String {
        coded(.notReturnedByRestore, "\(windows(names)) did not return (\(list(names))). Wait until the "
            + "\(Set(names).count == 1 ? "application responds" : "applications respond"), then run \"parktest restore\" again.")
    }
    static func notReturnedHidden(_ names: [String], isAgain: Bool) -> String {
        coded(.notReturnedHidden, "\(windows(names)) did not return, because \(isOrAre(names)) minimized or hidden "
            + "(\(list(names))). Show \(them(names)), then \(restore(isAgain)).")
    }
    static func notReturnedElsewhere(_ names: [String], isAgain: Bool) -> String {
        coded(.notReturnedElsewhere, "\(windows(names)) did not return, because \(isOrAre(names)) closed or on another Space "
            + "(\(list(names))). Switch to that Space, then \(restore(isAgain)).")
    }
    static func movedByOwner(_ names: [String]) -> String {
        coded(.movedByOwner, "You may have moved \(windows(names).lowercasedFirst) (\(list(names))). "
            + "Run \"parktest restore\" to return \(them(names)).")
    }
    static func windowClosed(_ names: [String]) -> String {
        coded(.windowClosed, "\(windows(names)) \(names.count == 1 ? "was" : "were") closed (\(list(names))).")
    }
    static func windowChanged(_ names: [String], isOwn: Bool) -> String {
        let what = isOwn ? "\(number(names.count, "One")) test \(plural("window", names.count))" : windows(names)
        return coded(.windowChanged, "\(what) moved, changed or could not be measured during the test\(isOwn ? "" : " (\(list(names)))"). "
            + "Run \"parktest log\" to see how.")
    }
    /// The application of every window.
    static func othersMoved(_ names: [String]) -> String {
        let count = Set(names).count
        return coded(.othersMoved, "macOS moved \(names.count == 1 ? "a window" : "windows") of "
            + "\(count == 1 ? "another application" : "\(count) other applications") during the test (\(list(names))). "
            + "Check where \(isOrAre(names)) now.")
    }
    static func testWindowNotReturned(_ count: Int) -> String {
        coded(.testWindowNotReturned, "\(number(count, "One")) test \(plural("window", count)) did not return.")
    }
    static func leftInView(_ names: [String]) -> String {
        coded(.leftInView, "\(windows(names)) kept moving \(names.count == 1 ? "itself and was" : "themselves and were") "
            + "left in view (\(list(names))).")
    }
    static func notHiddenKinds(_ names: [String]) -> String {
        coded(.notHiddenKinds, "\(windows(names)) \(names.count == 1 ? "stays" : "stay") in view, because "
            + "\(isOrAre(names)) not ordinary or could not be identified (\(list(names))).")
    }
    static func alreadyOutOfReach(_ names: [String]) -> String {
        coded(.alreadyOutOfReach, "\(windows(names)) \(names.count == 1 ? "is" : "are") already out of reach "
            + "(\(list(names))). Run \"gather-windows\" after the test.")
    }
    static let gatherHint = coded(.gatherHint, "If a window is out of reach, run \"gather-windows\".")

    // MARK: Results

    /// Of a test in which nothing went wrong.
    struct Outcome {
        var code: MessageCode
        var text: String
        /// Only if no display has moved.
        var line: String { coded(code, "\(text) The displays are as before.") }
    }

    static func hiddenAndReturned(_ count: Int) -> Outcome {
        Outcome(
            code: .hiddenAndReturned,
            text: "\(number(count, "One")) \(plural("window", count)) \(count == 1 ? "was" : "were") hidden and returned.")
    }
    static func fought(_ count: Int, on place: String) -> Outcome {
        Outcome(code: .fought, text: "The test window moved itself back \(count.times("time")) and ended on \(place).")
    }
    static func reopened(on place: String) -> Outcome {
        Outcome(code: .reopened, text: "The test application opened again and its window ended on \(place).")
    }
    /// The saved file does not have everything about the displays, so this says nothing about them.
    static func returned(_ count: Int) -> String {
        coded(.returned, "\(number(count, "One")) \(plural("window", count)) returned.")
    }
    static let nothingToRestore = coded(.nothingToRestore, "There is nothing to restore.")
    static let notMeasured = coded(.notMeasured, "The result could not be measured. Run the test again.")
    static func testAppStillRuns(_ name: String) -> String {
        coded(.testAppStillRuns, "\(name) is still running. Force-quit it.")
    }
    static func changedAtTheEnd(isAgain: Bool) -> String {
        coded(.changedAtTheEnd, "The displays changed or the Mac slept at the end. \(restore(isAgain).capitalizedFirst) to return "
            + "every window.")
    }
    static let restoreUnsteady = coded(.restoreUnsteady, "The displays did not stabilize. Run \"parktest restore\" again.")
    static func managerOpened(_ manager: WindowManager) -> String {
        coded(.managerOpened, "\(manager.rawValue) was opened, so restore stopped. Quit it, then run \"parktest restore\" again.")
    }

    // MARK: Saved positions

    static func savedByAnother(_ path: String) -> Notice {
        Notice(
            text: coded(.savedByAnother, "The saved window positions file was changed or could not be checked. Run \"parktest restore\"."),
            details: ["The file was changed, replaced or moved, or could not be checked, so it was left as it is: \(path)"])
    }
    static func savedNotDeleted(_ path: String) -> Notice {
        Notice(text: coded(.savedNotDeleted, "The saved window positions could not be deleted. Delete this file: \(path)"))
    }
    static let savedNotUpdated = coded(
        .savedNotUpdated, "The saved window positions could not be updated. The next \"parktest restore\" will return every window again.")
    static func testWindowOpen(_ application: String) -> String {
        coded(.testWindowOpen, "A test window may still be open. Quit its application (\(application)), then run \"parktest restore\".")
    }
    static func savedUnusable(_ reason: String, _ path: String) -> String {
        coded(.savedUnusable, "The saved window positions cannot be used, because \(reason). Correct that, then run "
            + "\"parktest restore\": \(path)")
    }
    static func savedByOtherVersion(_ version: Int, _ path: String) -> Notice {
        Notice(
            text: coded(.savedByOtherVersion, "Another version of parktest saved the window positions. Run \"parktest restore\" with that version."),
            details: ["The file has version \(version), and this parktest uses version \(SavedWindows.currentVersion): \(path)"])
    }
    static let savedDamaged = coded(.savedDamaged, "The saved window positions are damaged. Put the windows back by hand.")
    /// `restore` sets the file aside. Without that, no test starts.
    static let savedDamagedBeforeTest = coded(.savedDamaged, "The saved window positions are damaged. Run \"parktest restore\" first.")
    static let savedBeforeRestart = coded(
        .savedBeforeRestart, "The Mac has restarted, so the saved window positions cannot be used. Put the windows back by hand.")
    static func notSetAside(_ path: String) -> String {
        coded(.notSetAside, "The saved window positions could not be set aside. Move this file to another folder: \(path)")
    }
    static func earlierUsable(_ path: String, name: String) -> String {
        coded(.earlierUsable, "Earlier window positions can still be used. When there is no \"\(name)\" in the folder, give this "
            + "file that name and run \"parktest restore\": \(path)")
    }
    static func earlierUnusable(_ path: String) -> String {
        coded(.earlierUnusable, "Earlier window positions could not be checked. Run \"parktest restore\" again. If that does not help, "
            + "put those windows back by hand and move this file to another folder: \(path)")
    }
    static let earlierGone = coded(.earlierGone, "Earlier window positions were just moved or deleted. Run \"parktest restore\" again.")
    static func earlierUnknown(_ reason: String, _ folder: String) -> String {
        coded(.earlierUnknown, "It is not known whether earlier window positions are left, because \(reason): \(folder)")
    }
}

extension String {
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
    fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
