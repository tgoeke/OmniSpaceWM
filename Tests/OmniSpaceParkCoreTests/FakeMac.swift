import CoreGraphics
import Dispatch
import Foundation
import OmniSpaceParkSettings
import Synchronization
import Testing

@testable import OmniSpaceParkCore

/// A Mac with invented displays and windows. It records every request to move a window.
final class FakeMac: Mac {
    enum Behavior: Sendable {
        case normal
        /// The permission is missing, but the request fails as if the application were frozen.
        case silentlyForbidden
        /// The same, but the request takes longer than there is time for reading, until `thaw()`.
        case slowlyForbidden
        /// Answers after the time limit of a request, as macOS does for a frozen application.
        case frozen
        /// The terminal may not control it.
        case forbidden
        /// Does not answer until `thaw()`.
        case neverAnswers
        /// Answers questions, then gets stuck at the first move until `thaw()`.
        case stuckWhenMoved
        /// Refuses each request to move, without an answer.
        case givesNoAnswerWhenMoved
        /// Moves its window, but does not say so in time.
        case movesWithoutAnswer
        /// The permission is taken back before the first move.
        case forbiddenWhenMoved
        case ignoresMoves
        /// The same, and the permission is taken back at the second look at the first window.
        case ignoresMovesThenForbidden
        /// Is back where it was at the next look but one.
        case movesBack
        /// Is back where it was as soon as it is moved. Then macOS agrees with its application.
        case movesBackAtOnce
        /// Is back where it was 20 milliseconds after each move.
        case movesBackLater
        /// Is back where it was at the next look but one, which gets no answer.
        case movesBackAndStopsAnswering
        /// Halves the size of the window at the second look, once.
        case shrinksLater
        /// The owner moves and resizes it before the second look.
        case isTakenElsewhereLater
        /// Halves the size of a window that is moved, as a change of scale can.
        case shrinksWhenMoved
        /// Refuses a position until the window fits on the main display.
        case refusesUntilItFits
        case refusesToShrink
        /// Has its first size again 20 milliseconds after each change of size, as Test Fighter does.
        case growsBackLater
        /// Rounds a new size down to whole characters of 9 by 19 points, as a terminal does.
        case roundsItsSize
        case staysSmall
        case closesWhenMoved
        /// Gives its windows, but no answer when one of them is read again.
        case givesNoAnswerWhenReadAgain
        /// The same, until `thaw()`.
        case neverAnswersWhenReadAgain
        /// The same, because the permission was taken back.
        case forbiddenWhenReadAgain
    }

    /// Why macOS has a window, but not as on the screen.
    enum OffScreen: Equatable, Sendable {
        case outsideEveryDisplay
        /// Also a window that was closed or never shown.
        case tab
        case otherSpace
        /// macOS does not say whether it is open.
        case refused
        /// The same, but it is gone at the next look, because it was just closing.
        case refusedAndGone
        /// Open at the first look. After that, macOS does not say.
        case openThenRefused
        /// Open, but macOS does not say so at this look.
        case openButRefusedAtLook(Int)
        /// Not there at any other look than this one, and macOS does not say whether it is open.
        case refusedAtLook(Int)
    }

    enum MissionControl: Sendable {
        case closed, open
        /// macOS does not say.
        case notKnown
        /// macOS lists the windows as if it were open, but the process that shows it has no window for that.
        case anotherView

        var answer: Bool? {
            switch self {
            case .closed, .anotherView: false
            case .open: true
            case .notKnown: nil
            }
        }
    }

    enum Request: Equatable, Sendable {
        case position(Int, CGPoint)
        case size(Int, CGSize)
    }

    struct Window: Sendable {
        var id: Int
        var pid: Int32
        var kind = AppWindow.Kind.ordinary
        var frame: CGRect
        var isReported = true
        var isListed = true
        /// Nil for a window that macOS does not have, or has as on the screen.
        var offScreen: OffScreen?
        var layer = 0
        var alpha = 1.0
        var original: CGRect
        var looks = 0
        var wasMoved = false
        var movedAt: ContinuousClock.Instant?
        var resizedAt: ContinuousClock.Instant?
        var isClosed = false
        /// Its application says that it is closed, but macOS still lists it.
        var isClosedForApplication = false
        /// How often it can still be read again before its application gives no answer.
        var answersOnlyLooks = Int.max
        /// The same for how often only its place can be read.
        var answersOnlyPlaces = Int.max
        /// Its application has it in its list, but it is no window. That takes an answer too.
        var isNoWindow = false
        /// Its application can also leave out the number of only some windows.
        var givesNumber = true
        /// Gets no answer when it is read again for this time only.
        var missesLook: Int?
        var looksAgain = 0
        /// The step at which its application was last asked for it.
        var lookedAt = 0
        /// What its application last said that it is.
        var lastKind: AppWindow.Kind?
        /// The same when it was asked only for the place.
        var placedAt = 0
        /// How far from `frame`, which its application reports, macOS lists it.
        var listedAside = CGVector.zero
        /// Otherwise both agree after a move.
        var staysAside = false
        /// How far it moves each time that it is read again.
        var movesOn = CGVector.zero
        /// Nil if macOS has the size that its application reports.
        var listedSize: CGSize?
        var listed: CGRect { CGRect(origin: CGPoint(x: frame.minX + listedAside.dx, y: frame.minY + listedAside.dy), size: listedSize ?? frame.size) }
        /// Where macOS lists it while Mission Control is open. Nil for the usual place: smaller, and further down on the right.
        var inMissionControl: CGRect?
        /// Whether macOS then no longer lists it as on the screen, as App Exposé does with the windows of other applications.
        var leavesTheScreen = false
        var listedInMissionControl: CGRect {
            inMissionControl ?? CGRect(x: frame.minX + 200, y: frame.minY + 300, width: frame.width * 0.64, height: frame.height * 0.64)
        }
    }

    private struct State: Sendable {
        var windows: [Window] = []
        var requests: [Request] = []
        var listReads = 0
        var offScreenReads = 0
        var hiddenReads = 0
        var goesAwayAfterFirstList: Set<Int> = []
        var applications: [Application] = []
        var givesOnlyOneList = false
        var openings = 0
        var checked: [String] = []
        var requestsBeforeCheck: [Int] = []
        var displaysChanged = false
        var displaysChangeBack = false
        var displayLooks = 0
        var hangsAtFirstDisplayLook = false
        var hangsWhenAskedForAnApplication = false
        var windowsRead = 0
        var asked: [String] = []
        /// The first list of the last look, or the newest answer for it if macOS was asked once more, and the last one.
        var lastLists: (first: [KnownWindow], last: [KnownWindow]) = ([], [])
        var firstOfTheLastListsAt = Int.max
        var lastListAt = 0
        var isLastLook = false
        var hasLookedForTheLastTime = false
        var missionControlReadAt = 0
        /// When an application last put a window back by itself.
        var wasPutBackAt = -1
        var needlessMoves: [(window: Int, readAt: Int)] = []
        var beforeMoving: (@Sendable (FakeMac) -> Void)?
        var afterFirstMove: (@Sendable (FakeMac) -> Void)?
        var afterSizeChange: (@Sendable (FakeMac) -> Void)?
        var beforeLastList: (@Sendable (FakeMac) -> Void)?
        var afterSecondLook: (@Sendable (FakeMac) -> Void)?
        var duringOffScreenList: (@Sendable (FakeMac) -> Void)?
        var afterFirstLook: (@Sendable (FakeMac) -> Void)?
        var missionControl = MissionControl.closed
        var missionControlReads = 0
        var requestsWhileOpen: [Request] = []
        var duringMissionControlRead: (@Sendable (FakeMac, Int) -> Void)?
        var steps = 0
        var atEachStep: (@Sendable (FakeMac, Int) -> Void)?
        var losesNextList = false
        var losesLists = false
        var silent: Set<Int32> = []
        var forbidden: Set<Int32> = []
        var haveQuit: Set<Int32> = []
        var opened: [Int32: Application] = [:]

        var onScreen: [ListedWindow] {
            let isShrunken = [.open, .anotherView].contains(missionControl)
            let hidden = Set(applications.filter(\.isHidden).map(\.pid))
            return windows
                .filter { !(isShrunken && $0.leavesTheScreen) }
                .filter { $0.isListed && !$0.isClosed && $0.kind != .minimized && !hidden.contains($0.pid) }
                .filter { listReads <= 1 || !goesAwayAfterFirstList.contains($0.id) }
                .map {
                    ListedWindow(
                        number: $0.id + 1000, pid: $0.pid, layer: $0.layer, alpha: $0.alpha,
                        frame: isShrunken ? $0.listedInMissionControl : $0.listed)
                }
        }

        mutating func note(_ request: Request) {
            requests.append(request)
            if missionControl.answer == true { requestsWhileOpen.append(request) }
        }
    }

    let isTrusted: Bool
    let canNameApplications: Bool
    /// The applications for which the permission was checked.
    var checked: [String] { state.withLock { $0.checked } }
    /// How many requests to move a window came before each of these checks.
    var requestsBeforeCheck: [Int] { state.withLock { $0.requestsBeforeCheck } }
    func mayControl(_ application: Application) -> Bool? {
        defer { step() }
        state.withLock {
            $0.checked.append(application.name)
            $0.requestsBeforeCheck.append($0.requests.count)
        }
        if mayControlTakes > 0 { waitExactly(mayControlTakes) }
        guard canNameApplications, application.bundleID != nil else { return nil }
        switch behaviors[application.pid] {
        case .silentlyForbidden, .slowlyForbidden: return false
        default: return true
        }
    }
    private let givenTerminalName: String?
    let terminalNameTakes: Double
    let mayControlTakes: Double
    var terminalName: String? {
        step()
        defer { step() }
        if terminalNameTakes > 0 { waitExactly(terminalNameTakes) }
        return givenTerminalName
    }
    let namesInSettings: [Int32: String]
    func nameInSettings(of application: Application) -> String? { namesInSettings[application.pid] ?? application.name }
    let displays: [Display]
    let applications: [Application]
    let givesNumbers: Bool
    let numberTakes: Double
    let givesList: Bool
    let givesOffScreenList: Bool
    let ended: Set<Int32>
    let listTakes: Double
    let offScreenListTakes: Double
    /// To read one window again.
    let lookTakes: Double
    let opensList: Bool
    let openingTakes: Double
    private let behaviors: [Int32: Behavior]
    private let state = Mutex(State())
    private let ice = DispatchSemaphore(value: 0)

    init(
        displays: [Display] = desk, applications: [Application] = [notes, safari],
        behaviors: [Int32: Behavior] = [:], isTrusted: Bool = true, terminalName: String? = "Warp",
        givesNumbers: Bool = true, numberTakes: Double = 0, givesList: Bool = true,
        givesOffScreenList: Bool = true, ended: Set<Int32> = [], listTakes: Double = 0,
        offScreenListTakes: Double = 0, canNameApplications: Bool = true, opensList: Bool = true, openingTakes: Double = 0,
        namesInSettings: [Int32: String] = [:], terminalNameTakes: Double = 0, mayControlTakes: Double = 0, lookTakes: Double = 0
    ) {
        self.displays = displays
        self.applications = applications
        self.behaviors = behaviors
        self.isTrusted = isTrusted
        self.canNameApplications = canNameApplications
        givenTerminalName = terminalName
        self.terminalNameTakes = terminalNameTakes
        self.mayControlTakes = mayControlTakes
        self.givesNumbers = givesNumbers
        self.numberTakes = numberTakes
        self.givesList = givesList
        self.givesOffScreenList = givesOffScreenList
        self.ended = ended
        self.listTakes = listTakes
        self.offScreenListTakes = offScreenListTakes
        self.lookTakes = lookTakes
        self.opensList = opensList
        self.namesInSettings = namesInSettings
        self.openingTakes = openingTakes
        state.withLock { $0.applications = applications }
    }

    /// Windows that are added first are in front.
    @discardableResult
    func add(
        _ application: Application, _ frame: CGRect, kind: AppWindow.Kind = .ordinary, reported: Bool = true,
        listed: Bool = true, offScreen: OffScreen? = nil, layer: Int = 0, alpha: Double = 1, goesAway: Bool = false
    ) -> Int {
        state.withLock {
            let id = $0.windows.count
            $0.windows.append(
                Window(
                    id: id, pid: application.pid, kind: kind, frame: frame, isReported: reported,
                    isListed: listed && offScreen == nil, offScreen: offScreen,
                    layer: layer, alpha: alpha, original: frame))
            if goesAway { $0.goesAwayAfterFirstList.insert(id) }
            return id
        }
    }

    func thaw() { for _ in 0..<100 { ice.signal() } }

    /// Runs once, after the applications were read and before the first move.
    func beforeMoving(_ change: @escaping @Sendable (FakeMac) -> Void) { state.withLock { $0.beforeMoving = change } }
    /// Runs once, as soon as a window was asked to move.
    func afterFirstMove(_ change: @escaping @Sendable (FakeMac) -> Void) { state.withLock { $0.afterFirstMove = change } }
    /// Runs each time that a window got another size.
    func afterSizeChange(_ change: @escaping @Sendable (FakeMac) -> Void) { state.withLock { $0.afterSizeChange = change } }
    /// Runs before each list of macOS except the first one.
    func beforeLastList(_ change: @escaping @Sendable (FakeMac) -> Void) { state.withLock { $0.beforeLastList = change } }
    /// Runs once, after the second look at windows whose places were apart, and before the look that each move starts with.
    func afterSecondLook(_ change: @escaping @Sendable (FakeMac) -> Void) { state.withLock { $0.afterSecondLook = change } }
    /// Runs each time that macOS is asked for the windows that are not on the screen.
    func duringOffScreenList(_ change: @escaping @Sendable (FakeMac) -> Void) { state.withLock { $0.duringOffScreenList = change } }
    /// Runs once, after macOS first gave all windows.
    func afterFirstLook(_ change: @escaping @Sendable (FakeMac) -> Void) { state.withLock { $0.afterFirstLook = change } }
    /// Runs each time after macOS was asked only whether Mission Control is open, with the number of the time.
    func afterMissionControlRead(_ change: @escaping @Sendable (FakeMac, Int) -> Void) {
        state.withLock { $0.duringMissionControlRead = change }
    }
    /// Runs before and after each answer of macOS or an application, with the number of the step. What macOS says in one answer is
    /// from one moment.
    func atEachStep(_ change: @escaping @Sendable (FakeMac, Int) -> Void) { state.withLock { $0.atEachStep = change } }
    /// One after the other, also if several threads ask at once.
    private let stepping = NSRecursiveLock()
    private func step() {
        stepping.lock()
        defer { stepping.unlock() }
        let (change, number) = state.withLock { state in
            state.steps += 1
            return (state.atEachStep, state.steps)
        }
        change?(self, number)
    }
    /// The windows that are out of reach and neither closed nor minimized.
    var lostOnes: [Int] {
        state.withLock { state in
            state.windows.filter {
                !$0.isClosed && $0.kind != .minimized && displays.lose($0.frame, isOrdinary: $0.kind != .other)
            }.map(\.id)
        }
    }
    var windows: [Window] { state.withLock { $0.windows } }
    /// The lists of macOS and the answers from now on decide.
    func startLastLook() { state.withLock { $0.isLastLook = true } }
    /// The step at which macOS gave the first of these lists. No window was read before that.
    var firstOfTheLastListsAt: Int { state.withLock { $0.firstOfTheLastListsAt } }
    /// The same for the last one.
    var lastListAt: Int { state.withLock { $0.lastListAt } }
    /// Whether macOS said something else about the window in the last list than in the first of these.
    func hasChangedInTheLastList(_ window: Int) -> Bool {
        let (first, last) = state.withLock { $0.lastLists }
        // If macOS refuses to say whether it is open, that changes nothing where it is listed.
        func entry(_ list: [KnownWindow]) -> KnownWindow? {
            list.first { $0.window.number == window + 1000 }.map { KnownWindow(window: $0.window, isOpenHere: $0.isOpenHere ?? true) }
        }
        return entry(first) != entry(last)
    }
    /// The windows that were sent elsewhere although both places agreed and were in reach, and the step until which the run could see that.
    var needlessMoves: [(window: Int, readAt: Int)] { state.withLock { $0.needlessMoves } }
    var steps: Int { state.withLock { $0.steps } }
    func set(_ missionControl: MissionControl) { state.withLock { $0.missionControl = missionControl } }
    func change(_ window: Int, _ change: (inout Window) -> Void) { state.withLock { change(&$0.windows[window]) } }
    func hide(_ application: Application) { set(application, hidden: true) }
    func show(_ application: Application) { set(application, hidden: false) }
    private func set(_ application: Application, hidden: Bool) {
        state.withLock { state in
            for index in state.applications.indices where state.applications[index].pid == application.pid {
                state.applications[index].isHidden = hidden
            }
        }
    }
    /// macOS gives no list at the next request.
    func loseNextList() { state.withLock { $0.losesNextList = true } }
    /// macOS gives no list any more.
    func loseLists() { state.withLock { $0.losesLists = true } }
    /// Gives no answer when a window is read again, until `thaw()`.
    func freeze(_ application: Application) { state.withLock { _ = $0.silent.insert(application.pid) } }
    /// The permission is taken back, so none of its windows can be read again.
    func forbid(_ application: Application) { state.withLock { _ = $0.forbidden.insert(application.pid) } }
    func giveOnlyOneList() { state.withLock { $0.givesOnlyOneList = true } }
    func changeDisplays() { state.withLock { $0.displaysChanged = true } }
    /// They are back as they were after the first check.
    func changeDisplaysForAMoment() {
        state.withLock {
            $0.displaysChanged = true
            $0.displaysChangeBack = true
        }
    }

    /// They are again as they were.
    func restoreDisplays() { state.withLock { $0.displaysChanged = false } }
    /// The first question for them gets no answer until `thaw()`.
    func hangAtFirstDisplayLook() { state.withLock { $0.hangsAtFirstDisplayLook = true } }
    /// How often anyone asked whether they changed.
    var displayLooks: Int { state.withLock { $0.displayLooks } }

    var requests: [Request] { state.withLock { $0.requests } }
    /// Those that came while Mission Control was open.
    var requestsWhileOpen: [Request] { state.withLock { $0.requestsWhileOpen } }
    var hiddenReads: Int { state.withLock { $0.hiddenReads } }
    /// How many windows the applications were asked for at the start.
    var windowsRead: Int { state.withLock { $0.windowsRead } }
    /// The applications that were asked for all of their windows, also in vain.
    var asked: [String] { state.withLock { $0.asked } }
    var listReads: Int { state.withLock { $0.listReads } }
    /// How often macOS was asked for all windows.
    var offScreenReads: Int { state.withLock { $0.offScreenReads } }
    /// How often the applications were asked for a window again.
    var looksAgain: Int { windows.reduce(0) { $0 + $1.looksAgain } }
    var missionControlReads: Int { state.withLock { $0.missionControlReads } }
    var frames: [CGRect] { state.withLock { $0.windows.map(\.frame) } }

    func isRunning(_ application: Application) -> Bool {
        !ended.contains(application.pid) && !state.withLock { $0.haveQuit.contains(application.pid) }
    }
    /// An application that was opened after the start of the run, so it is not in `applications`.
    func open(_ application: Application) { state.withLock { $0.opened[application.pid] = application } }
    func application(_ pid: Int32) -> Application? {
        if state.withLock({ $0.hangsWhenAskedForAnApplication }) { ice.wait() }
        return applications.first { $0.pid == pid } ?? state.withLock { $0.opened[pid] }
    }
    /// macOS does not say until `thaw()` whether a process is an application.
    func hangWhenAskedForAnApplication() { state.withLock { $0.hangsWhenAskedForAnApplication = true } }
    /// Its windows are gone, and it answers no more.
    func quit(_ application: Application) {
        state.withLock { state in
            state.haveQuit.insert(application.pid)
            for index in state.windows.indices where state.windows[index].pid == application.pid { state.windows[index].isClosed = true }
        }
    }

    /// How long each answer of an application takes, besides the other times. `isSlow` gets the process number.
    private let slowness = Mutex(Slowness())
    /// Not a tuple: each use of the lock would wrap the closure once more, and to free a long chain of them overflows the stack.
    private struct Slowness {
        var time = 0.0
        var isSlow: @Sendable (Int32) -> Bool = { _ in true }
    }
    func slowDown(by time: Double, _ isSlow: @escaping @Sendable (Int32) -> Bool = { _ in true }) {
        slowness.withLock { $0 = Slowness(time: time, isSlow: isSlow) }
    }
    private func wait(for window: Int) { waitForAnswer(of: state.withLock { $0.windows[window].pid }) }
    private func waitForAnswer(of pid: Int32) {
        let slowness = slowness.withLock { $0 }
        if slowness.time > 0, slowness.isSlow(pid) { waitExactly(slowness.time) }
    }

    func readWindows(of application: Application, while goesOn: () -> Bool, found: (AppWindow) -> Void) throws(NoAnswer) {
        for window in try readWindows(of: application) {
            guard goesOn() else { throw NoAnswer() }
            state.withLock { $0.windowsRead += 1 }
            wait(for: window.id)
            if !windows[window.id].isNoWindow { found(window) }
        }
    }

    private func readWindows(of application: Application) throws(NoAnswer) -> [AppWindow] {
        step()
        defer { step() }
        state.withLock { $0.asked.append(application.name) }
        waitForAnswer(of: application.pid)
        if ended.contains(application.pid) { throw NoAnswer() }
        switch behaviors[application.pid] {
        case .frozen, .silentlyForbidden: throw NoAnswer()
        case .forbidden: throw NoAnswer(isForbidden: true)
        case .neverAnswers: ice.wait()
        case .slowlyForbidden:
            ice.wait()
            throw NoAnswer()
        default: break
        }
        return state.withLock { state in
            let ids = state.windows.filter { $0.pid == application.pid && $0.isReported && !$0.isClosed && !$0.isClosedForApplication }.map(\.id)
            for id in ids { state.windows[id].lastKind = state.windows[id].kind }
            return ids.map { state.windows[$0] }.map { AppWindow(id: $0.id, kind: $0.kind, frame: $0.frame) }
        }
    }

    func number(of window: Int) -> Int? {
        wait(for: window)
        if numberTakes > 0 { waitExactly(numberTakes) }
        return givesNumbers && windows[window].givesNumber ? window + 1000 : nil
    }

    func onScreenWindows() -> WindowSnapshot<ListedWindow>? {
        step()
        defer { step() }
        guard givesList, state.withLock({ !$0.losesLists && (!$0.givesOnlyOneList || $0.listReads == 0) }) else { return nil }
        let isLost = state.withLock { state in
            defer { state.losesNextList = false }
            return state.losesNextList
        }
        if isLost { return nil }
        if listTakes > 0 { waitExactly(listTakes) }
        state.withLock { $0.listReads > 0 ? $0.beforeLastList : nil }?(self)
        defer {
            let change = state.withLock { state in
                defer { state.beforeMoving = nil }
                return state.beforeMoving
            }
            change?(self)
        }
        return state.withLock { state in
            state.listReads += 1
            return WindowSnapshot(windows: state.onScreen, isMissionControlOpen: state.missionControl.answer)
        }
    }

    func allWindows() -> WindowSnapshot<KnownWindow>? {
        guard givesOffScreenList else { return nil }
        step()
        defer { step() }
        defer {
            let change = state.withLock { state in
                defer { state.afterFirstLook = nil }
                return state.afterFirstLook
            }
            change?(self)
        }
        state.withLock { $0.duringOffScreenList }?(self)
        if offScreenListTakes > 0 { waitExactly(offScreenListTakes) }
        return state.withLock { state in
            state.offScreenReads += 1
            state.lastListAt = state.steps
            let look = state.offScreenReads
            let isFirst = look == 1
            let hidden = Set(state.applications.filter(\.isHidden).map(\.pid))
            let isShrunken = [.open, .anotherView].contains(state.missionControl)
            let windows = state.windows.filter {
                if $0.leavesTheScreen, isShrunken { return !$0.isClosed }
                if case .refusedAtLook(let only) = $0.offScreen { return look == only }
                let isOnScreen = $0.isListed && !$0.isClosed && $0.kind != .minimized && !hidden.contains($0.pid)
                    && !state.goesAwayAfterFirstList.contains($0.id)
                return isOnScreen || $0.offScreen != nil && (isFirst || $0.offScreen != .refusedAndGone)
            }.map {
                let isOpen: Bool? = switch $0.offScreen {
                case .refused, .refusedAndGone, .refusedAtLook: nil
                case .openThenRefused: isFirst ? true : nil
                case .openButRefusedAtLook(let only): look == only ? nil : true
                default: $0.isListed || $0.offScreen == .outsideEveryDisplay || $0.leavesTheScreen
                }
                let window = ListedWindow(
                    number: $0.id + 1000, pid: $0.pid, layer: $0.layer, alpha: $0.alpha,
                    frame: isShrunken ? $0.listedInMissionControl : $0.listed)
                return KnownWindow(window: window, isOpenHere: isOpen)
            }
            state.lastLists.last = windows
            if state.isLastLook, !state.hasLookedForTheLastTime { (state.lastLists.first, state.firstOfTheLastListsAt) = (windows, state.steps) }
            return WindowSnapshot(windows: windows, isMissionControlOpen: state.missionControl.answer)
        }
    }

    func isMissionControlOpen() -> Bool? { isMissionControlOpen(besides: 0).isOpen }

    func isMissionControlOpen(besides window: Int) -> (isOpen: Bool?, place: CGRect?) {
        let snapshot = readMissionControl()
        return (snapshot.isMissionControlOpen, snapshot.windows.first { $0.number == window }?.frame)
    }

    func windowsAtTheStart() -> WindowSnapshot<ListedWindow>? { readMissionControl() }

    private func readMissionControl() -> WindowSnapshot<ListedWindow> {
        step()
        defer { step() }
        let (snapshot, reads, change) = state.withLock { state in
            state.missionControlReads += 1
            state.missionControlReadAt = state.steps
            let snapshot = WindowSnapshot(windows: state.onScreen, isMissionControlOpen: state.missionControl.answer)
            return (snapshot, state.missionControlReads, state.duringMissionControlRead)
        }
        defer { change?(self, reads) }
        return snapshot
    }

    var openings: Int { state.withLock { $0.openings } }
    func openPermissionList() -> Bool {
        step()
        defer { step() }
        state.withLock { $0.openings += 1 }
        waitExactly(openingTakes)
        return opensList
    }
    func displaysHaveChanged() -> Bool {
        let hangs = state.withLock {
            $0.displayLooks += 1
            return $0.hangsAtFirstDisplayLook && $0.displayLooks == 1
        }
        if hangs { ice.wait() }
        return state.withLock {
            defer { if $0.displaysChangeBack { $0.displaysChanged = false } }
            return $0.displaysChanged
        }
    }

    func isHidden(_ application: Application) throws(NoAnswer) -> Bool {
        let change = state.withLock { state in
            defer { state.afterSecondLook = nil }
            return state.afterSecondLook
        }
        change?(self)
        return state.withLock { state in
            state.hiddenReads += 1
            return state.applications.contains { $0.pid == application.pid && $0.isHidden }
        }
    }

    func look(at window: Int, inHiddenApplication: Bool) throws(NoAnswer) -> AppWindow? {
        wait(for: window)
        step()
        defer { step() }
        if lookTakes > 0 { waitExactly(lookTakes) }
        if state.withLock({ $0.haveQuit.contains($0.windows[window].pid) }) { throw NoAnswer() }
        let isAnswered = state.withLock { state in
            state.windows[window].answersOnlyLooks -= 1
            state.windows[window].looksAgain += 1
            state.windows[window].lookedAt = state.steps
            if state.isLastLook { state.hasLookedForTheLastTime = true }
            return state.windows[window].answersOnlyLooks >= 0 && state.windows[window].looksAgain != state.windows[window].missesLook
        }
        guard isAnswered else { throw NoAnswer() }
        if state.withLock({ $0.forbidden.contains($0.windows[window].pid) }) { throw NoAnswer(isForbidden: true) }
        if state.withLock({ $0.silent.contains($0.windows[window].pid) }) { ice.wait() }
        switch state.withLock({ behavior(of: $0.windows[window]) }) {
        case .givesNoAnswerWhenReadAgain: throw NoAnswer()
        case .forbiddenWhenReadAgain: throw NoAnswer(isForbidden: true)
        case .neverAnswersWhenReadAgain: ice.wait()
        default: break
        }
        return state.withLock { state in
            state.windows[window].frame.origin.x += state.windows[window].movesOn.dx
            state.windows[window].frame.origin.y += state.windows[window].movesOn.dy
            if !state.windows[window].isClosed, !state.windows[window].isClosedForApplication { state.windows[window].lastKind = state.windows[window].kind }
            let found = state.windows[window]
            return found.isClosed || found.isClosedForApplication ? nil : AppWindow(id: window, kind: found.kind, frame: found.frame)
        }
    }

    func frame(of window: Int) throws(NoAnswer) -> CGRect? {
        wait(for: window)
        step()
        defer { step() }
        let frame = state.withLock { state -> Result<CGRect?, NoAnswer> in
            state.windows[window].looks += 1
            state.windows[window].placedAt = state.steps
            let looks = state.windows[window].looks
            if looks > state.windows[window].answersOnlyPlaces { return .failure(NoAnswer()) }
            switch behavior(of: state.windows[window]) {
            case .movesBack where looks > 1:
                if state.windows[window].frame != state.windows[window].original { state.wasPutBackAt = state.steps }
                state.windows[window].frame = state.windows[window].original
            case .movesBackAndStopsAnswering where looks > 1:
                state.windows[window].frame = state.windows[window].original
                return .failure(NoAnswer())
            case .ignoresMovesThenForbidden where window == 0 && looks > 1:
                return .failure(NoAnswer(isForbidden: true))
            case .movesBackLater:
                if let movedAt = state.windows[window].movedAt, .now - movedAt >= .milliseconds(20) {
                    if state.windows[window].frame != state.windows[window].original { state.wasPutBackAt = state.steps }
                    state.windows[window].frame = state.windows[window].original
                }
            case .growsBackLater:
                if let resizedAt = state.windows[window].resizedAt, .now - resizedAt >= .milliseconds(20) {
                    state.windows[window].frame.size = state.windows[window].original.size
                }
            case .isTakenElsewhereLater where looks == 2:
                state.windows[window].frame = elsewhere
            case .shrinksLater where looks == 2:
                state.windows[window].frame.size.width /= 2
                state.windows[window].frame.size.height /= 2
            default: break
            }
            let found = state.windows[window]
            return .success(found.isClosed || found.isClosedForApplication ? nil : found.frame)
        }
        return try frame.get()
    }

    func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer) {
        wait(for: window)
        let behavior = state.withLock { state in
            state.note(.position(window, position))
            let found = state.windows[window]
            let isRight = displays.reach(found.frame) && displays.reach(found.listed) && !TwoPlaces(reported: found.frame, listed: found.listed).areApart
            if isRight, found.isListed, found.kind == .ordinary, found.frame.origin != position {
                let readAt = min(state.missionControlReadAt, max(found.lookedAt, found.placedAt))
                // Before that, the run could see only where it was.
                if state.wasPutBackAt < state.missionControlReadAt { state.needlessMoves.append((window, readAt)) }
            }
            return self.behavior(of: state.windows[window])
        }
        if behavior == .stuckWhenMoved { ice.wait() }
        if behavior == .givesNoAnswerWhenMoved { throw NoAnswer() }
        if behavior == .forbiddenWhenMoved { throw NoAnswer(isForbidden: true) }
        defer {
            let change = state.withLock { state in
                defer { state.afterFirstMove = nil }
                return state.afterFirstMove
            }
            change?(self)
        }
        state.withLock { state in
            switch behavior {
            case .ignoresMoves, .ignoresMovesThenForbidden: return
            case .closesWhenMoved: state.windows[window].isClosed = true
            case .refusesUntilItFits:
                let size = state.windows[window].frame.size
                guard let area = displays.target?.usable, size.width <= area.width, size.height <= area.height
                else { return }
            case .shrinksWhenMoved where !state.windows[window].wasMoved:
                state.windows[window].frame.size.width /= 2
                state.windows[window].frame.size.height /= 2
            default: break
            }
            state.windows[window].wasMoved = true
            state.windows[window].movedAt = .now
            if !state.windows[window].staysAside { state.windows[window].listedAside = .zero }
            if behavior != .movesBackAtOnce { state.windows[window].frame.origin = position }
        }
        if behavior == .movesWithoutAnswer { throw NoAnswer() }
    }

    func setSize(_ size: CGSize, of window: Int) throws(NoAnswer) {
        wait(for: window)
        defer { state.withLock { $0.afterSizeChange }?(self) }
        state.withLock { state in
            state.note(.size(window, size))
            let behavior = behavior(of: state.windows[window])
            if behavior == .ignoresMoves || behavior == .refusesToShrink { return }
            state.windows[window].resizedAt = .now
            state.windows[window].frame.size = switch behavior {
            case .roundsItsSize:
                CGSize(width: (size.width / 9).rounded(.down) * 9, height: (size.height / 19).rounded(.down) * 19)
            case .staysSmall: CGSize(width: 400, height: 300)
            default: size
            }
        }
    }

    private func behavior(of window: Window) -> Behavior { behaviors[window.pid] ?? .normal }
}

func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: width, height: height)
}

func app(_ pid: Int32, _ name: String, id: String? = nil, hidden: Bool = false, background: Bool = false) -> Application {
    Application(pid: pid, name: name, bundleID: id ?? "com.example.\(name)", isHidden: hidden, isBackground: background)
}

let notes = app(1, "Notes")
let safari = app(2, "Safari")

let mainArea = rect(0, 30, 3360, 1860)
let center = Display(vendor: 1, product: 1, isMain: true, frame: rect(0, 0, 3360, 1890), usable: mainArea)
let right = Display(
    vendor: 2, product: 2, isMain: false, frame: rect(3360, -1079, 1692, 3008), usable: rect(3360, -1049, 1692, 2978))
let parking = Display(
    vendor: ParkingDisplay.vendor, product: ParkingDisplay.product, isMain: false,
    frame: rect(5052, 1929, 1920, 3900), usable: rect(5052, 1959, 1920, 3870))
let desk = [center, right]
let centerWithDock = Display(vendor: 1, product: 1, isMain: true, frame: center.frame, usable: rect(0, 30, 3360, 1780))
/// Only 20 points of it are above the Dock of that display.
let behindTheDock = rect(500, 1790, 440, 100)

/// Almost entirely past the right edge of the desk.
let lost = rect(5051, 200, 800, 600)
let inView = rect(3500, 100, 900, 700)
/// Usable, on the main display.
let elsewhere = rect(500, 300, 900, 700)

/// Waits only as long as it says. macOS can end `Thread.sleep` 0.1 seconds late to save energy, probably also in the virtual Mac. Then
/// an application with many short answers would be far slower than its test says.
func waitExactly(_ seconds: Double) {
    guard seconds > 0 else { return }
    let isOver = DispatchSemaphore(value: 0)
    let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .global(qos: .userInteractive))
    timer.setEventHandler { isOver.signal() }
    timer.schedule(deadline: .now() + seconds, leeway: .nanoseconds(0))
    timer.resume()
    withExtendedLifetime(timer) { isOver.wait() }
}

func gather(_ arguments: [String] = [], on mac: FakeMac, limits: Limits? = nil, mayBeSaved: Bool = false, isAtTerminal: Bool = false) throws -> Report {
    var quick = Limits(Settings())
    quick.settle = .zero
    quick.secondLook = .zero
    var run = Gather(try GatherOptions(arguments), limits: limits ?? quick, start: .now, isAtTerminal: isAtTerminal)
    run.beforeLastLook = { mac.startLastLook() }
    return run.run(mayBeSaved: mayBeSaved, on: mac)
}
