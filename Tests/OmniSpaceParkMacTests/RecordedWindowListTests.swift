import CoreGraphics
import Foundation
import OmniSpaceParkCore
import OmniSpaceParkSettings
import Synchronization
import Testing

@testable import OmniSpaceParkMac

/// Entries of the window list of macOS 27.3.1 with four displays, recorded on December 30, 2026. Only the numbers of the windows and
/// processes are invented.
@Suite struct RecordedWindowListTests {
    private static let (windowManager, dock, browser): (Int32, Int32, Int32) = (670, 660, 763)
    private static let displays = [(0, 0, 3360, 1890), (-2160, -1890, 2160, 3840), (0, -1890, 3360, 1890), (3360, -1079, 1692, 3008)]

    private typealias Place = (Int, Int, Int, Int)

    private static func entries(_ pid: Int32, _ layer: Int, _ places: [Place], isOnScreen: Bool = true) -> [NSDictionary] {
        places.map { x, y, width, height in
            let entry: NSMutableDictionary = [
                kCGWindowNumber: abs(x) + abs(y) + width + height, kCGWindowOwnerPID: pid, kCGWindowLayer: layer, kCGWindowAlpha: 1.0,
                kCGWindowBounds: CGRect(x: x, y: y, width: width, height: height).dictionaryRepresentation,
            ]
            // macOS leaves it out for the others.
            if isOnScreen { entry[kCGWindowIsOnscreen] = true }
            return entry
        }
    }

    private static var always: [NSDictionary] { entries(windowManager, -2_147_483_624, displays) }

    private static var missionControl: [NSDictionary] {
        entries(dock, 20, [(3360, -1079, 1692, 3008)]) + entries(windowManager, 19, displays)
        + entries(windowManager, 17, [
            (4117, 241, 95, 82), (-1301, -922, 66, 82), (1938, 1756, 66, 82), (579, 1673, 88, 82), (1501, 322, 66, 82), (2919, 1522, 99, 82),
            (1647, -176, 66, 82), (-598, 287, 88, 82), (-920, 1142, 67, 82), (-1828, 54, 66, 82), (4134, 1051, 66, 82), (4138, -287, 66, 82),
        ])
        + entries(windowManager, 14, [(-2160, -1890, 2160, 96), (0, -1890, 3360, 96), (0, 0, 3360, 96), (3360, -1079, 1692, 96)]) + always
    }

    private static var appExpose: [NSDictionary] {
        entries(dock, 20, [(3360, -1079, 1692, 3008)]) + entries(windowManager, 19, displays)
        + entries(windowManager, 0, [(1552, -950, 173, 30), (4078, 420, 173, 30), (1539, 1841, 200, 32), (-1156, 941, 69, 32)]) + always
    }

    private static var showDesktop: [NSDictionary] { entries(windowManager, 18, displays) + always }

    /// Just after Mission Control was closed, the Dock still had its window.
    private static var closed: [NSDictionary] { entries(dock, 20, [(3360, -1079, 1692, 3008)]) + always }

    /// As `RunningMac` reads them.
    private static func read(_ entries: [NSDictionary], isRunning: Bool = true) -> WindowSnapshot<(window: ListedWindow, isOnScreen: Bool)> {
        RunningMac.snapshot(RunningMac.windows(entries), missionControl: isRunning ? [windowManager] : [])
    }

    @Test func eachViewIsSeenWithThePlacesOfTheSameMoment() {
        // The same window of a browser in each list. App Exposé showed those of another application.
        for (view, place, isOpen) in [
            (Self.missionControl, (-1133, -994, 1167, 1293), true), (Self.appExpose, (-1932, -913, 1653, 1829), true),
            (Self.showDesktop, (-12, -1848, 1680, 1860), true), (Self.closed, (-1361, -1761, 1680, 1860), false),
        ] as [([NSDictionary], Place, Bool)] {
            let snapshot = Self.read(view + Self.entries(Self.browser, 0, [place]))
            #expect(snapshot.isMissionControlOpen == isOpen)
            #expect(snapshot.windows.filter { $0.window.pid == Self.browser }.map(\.window.frame) == [
                CGRect(x: place.0, y: place.1, width: place.2, height: place.3),
            ])
            // Nor are the windows of the view, or of the desktop, taken for windows of an application.
            #expect(snapshot.windows.allSatisfy { $0.window.pid != Self.windowManager && $0.window.layer >= 0 })
        }
    }

    /// The question before each move.
    @Test @MainActor func theQuestionForMissionControlUsesTheList() {
        let request = Settings().time(.rescueRequest)
        let open = RunningMac(request: request) { _ in Self.missionControl } findMissionControl: { [Self.windowManager] }
        let closed = RunningMac(request: request) { _ in Self.closed } findMissionControl: { [Self.windowManager] }
        #expect(open.isMissionControlOpen() == true && closed.isMissionControlOpen() == false)
        // The place of the window is from the same list.
        let mac = RunningMac(request: request) { _ in Self.closed + Self.entries(Self.browser, 0, [(100, 200, 900, 700)]) }
            findMissionControl: { [Self.windowManager] }
        let (known, unknown) = (mac.isMissionControlOpen(besides: 1900), mac.isMissionControlOpen(besides: 1))
        #expect(known.isOpen == false && known.place == CGRect(x: 100, y: 200, width: 900, height: 700))
        #expect(unknown.isOpen == false && unknown.place == nil)
        let start = mac.windowsAtTheStart()
        #expect(start?.isMissionControlOpen == false && start?.windows.contains { $0.number == 1900 } == true)
    }

    /// The first answer is from the start of the run. Each of the others comes after a list.
    @Test(arguments: [
        // It stays, changes for good, changes once, is missing once, and is missing only at the start.
        ([[670], [670], [670]], [false, false]), ([[670], [670], [671], [671]], [false, nil, nil]),
        ([[670], [671], [670], [670]], [nil, nil, nil]), ([[670], [670], [], [670]], [false, nil, nil]),
        ([[670], [670, 671], [670]], [nil, nil]), ([[], [670], [670], [670]], [nil, false, false]),
        ([[], [], [670], [670], [671], [671]], [nil, nil, false, nil, nil]),
    ] as [([Set<Int32>], [Bool?])]) @MainActor func onceTheProcessIsAnotherOneNobodyKnows(answers: [Set<Int32>], isOpen: [Bool?]) {
        let rest = Mutex(answers)
        let mac = RunningMac(request: Settings().time(.rescueRequest)) { _ in Self.closed } findMissionControl: {
            rest.withLock { $0.removeFirst() }
        }
        #expect(isOpen.map { _ in mac.isMissionControlOpen() } == isOpen)
    }

    /// The old process still has its windows in the list, and the new one has some already.
    @Test @MainActor func theWindowsOfBothProcessesAreLeftOut() {
        let rest = Mutex<[Set<Int32>]>([[Self.windowManager], [671]])
        let frame = (100, 100, 900, 700)
        let mac = RunningMac(request: Settings().time(.rescueRequest)) { _ in
            [Self.windowManager, 671, Self.browser].flatMap { Self.entries($0, 0, [frame]) }
        } findMissionControl: { rest.withLock { $0.removeFirst() } }
        let snapshot = mac.onScreenWindows()
        #expect(snapshot?.windows.map(\.pid) == [Self.browser] && snapshot?.isMissionControlOpen == nil)
    }

    /// A program without a window that is started and ended here. macOS still knows it until its result was read.
    @Test func aProcessThatHasEndedIsNotAlive() throws {
        var pid: pid_t = 0
        let arguments: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sleep"), strdup("60"), nil]
        defer { for argument in arguments { free(argument) } }
        try #require(posix_spawn(&pid, "/bin/sleep", nil, nil, arguments, nil) == 0)
        #expect(Starts.isAlive(pid) && Starts.isAlive(getpid()))
        kill(pid, SIGKILL)
        var information = siginfo_t()
        // Waits for the end, but leaves the result.
        #expect(waitid(P_PID, id_t(pid), &information, WEXITED | WNOWAIT) == 0)
        #expect(kill(pid, 0) == 0 && Starts.alive([pid, getpid()]) == [getpid()])
        var status: Int32 = 0
        #expect(waitpid(pid, &status, 0) == pid && !Starts.isAlive(pid))
    }

    /// A dialog is on layer 3 or 8, also beyond every display.
    @Test @MainActor func everyLayerFromZeroUpIsRead() {
        let mac = RunningMac(request: Settings().time(.rescueRequest)) { _ in
            [-1, 0, 3, 8, 25].flatMap { Self.entries(Self.browser, $0, [(20_000 + $0, 0, 500, 400)], isOnScreen: false) }
        } findMissionControl: { [Self.windowManager] }
        // Nil without a window server.
        guard let windows = mac.allWindows()?.windows else { return }
        #expect(windows.map(\.window.layer) == [0, 3, 8, 25])
    }

    /// One can have come onto the screen after the list of those. macOS is not asked whether it is open.
    @Test @MainActor func theListOfAllWindowsHasThoseOnTheScreen() {
        let mac = RunningMac(request: Settings().time(.rescueRequest)) { _ in Self.entries(Self.browser, 0, [(100, 200, 900, 700)]) }
            findMissionControl: { [Self.windowManager] }
        guard let windows = mac.allWindows()?.windows else { return }
        #expect(windows.map(\.isOpenHere) == [true])
    }

    /// One display is enough, whatever the others are at that moment.
    @Test func oneCoveredDisplayIsEnough() {
        for display in Self.displays {
            for layer in [18, 19] { #expect(Self.read(Self.entries(Self.windowManager, layer, [display])).isMissionControlOpen == true) }
        }
    }

    /// Not recorded: the windows of the desktop belong to one Space each, so there may be none beside fullscreen windows.
    @Test func withoutAWindowOfTheProcessItIsClosed() {
        let fullscreen = Self.entries(Self.browser, 0, Self.displays)
        #expect(Self.read(fullscreen).isMissionControlOpen == false)
        #expect(Self.read(fullscreen).windows.count == Self.displays.count)
        // The list of all windows also has those that the process keeps for later.
        let kept = Self.entries(Self.windowManager, 19, Self.displays, isOnScreen: false)
        #expect(Self.read(kept).isMissionControlOpen == false && Self.read(kept + Self.always).isMissionControlOpen == false)
    }

    @Test func withoutTheProcessMacOSDoesNotSay() {
        for entries in [[], Self.closed, Self.missionControl] { #expect(Self.read(entries, isRunning: false).isMissionControlOpen == nil) }
    }

    // MARK: Displays

    @Test func displaysAreOnlyUsedTogether() {
        let frames = Self.displays.map { CGRect(x: $0.0, y: $0.1, width: $0.2, height: $0.3) }
        func read(_ frames: [CGRect], inAppKit: [CGRect]? = nil) -> [(display: Display, inAppKit: CGRect)] {
            zip(frames, inAppKit ?? frames).map { (Display(vendor: 1, product: 1, isMain: false, frame: $0, usable: $0), $1) }
        }
        func isUsed(_ before: [CGRect], after: [CGRect]? = nil, _ read: [(display: Display, inAppKit: CGRect)]) -> Bool {
            func arrangement(_ frames: [CGRect]) -> [CGDirectDisplayID: CGRect] {
                Dictionary(uniqueKeysWithValues: frames.enumerated().map { (CGDirectDisplayID($0 + 1), $1) })
            }
            return RunningMac.arrangement(arrangement(before), arrangement(after ?? before), read) == arrangement(before)
        }
        #expect(isUsed(frames, read(frames)))
        // Two that show the same are one display for AppKit.
        #expect(isUsed(frames + [frames[0]], read(frames)))
        // One is missing, one is new, and AppKit still has an old place.
        #expect(!isUsed(frames, read(Array(frames.dropLast()))))
        #expect(!isUsed(Array(frames.dropLast()), read(frames)))
        #expect(!isUsed(frames, read(frames, inAppKit: frames.dropLast() + [frames[3].offsetBy(dx: 0, dy: 200)])))
        // One went away meanwhile, or macOS did not say.
        #expect(!isUsed(frames, after: Array(frames.dropLast()), read(frames)))
        #expect(RunningMac.arrangement(nil, nil, read(frames)) == nil && RunningMac.arrangement(nil, nil, []) == nil)
    }

    /// Two empty lists end in 1003. Otherwise the displays count as changed, which ends in 1005.
    @Test func onlyTwoEmptyListsMeanThatThereIsNoDisplay() {
        let frame = CGRect(x: 0, y: 0, width: 3360, height: 1890)
        let read = [(display: Display(vendor: 1, product: 1, isMain: true, frame: frame, usable: frame), inAppKit: frame)]
        #expect(RunningMac.displays([:], [:], read) == [])
        for (before, after) in [(nil, nil), ([:], nil), (nil, [:]), ([:], [1: frame]), ([1: frame], [:])] as [([CGDirectDisplayID: CGRect]?, [CGDirectDisplayID: CGRect]?)] {
            #expect(RunningMac.displays(before, after, read) == [read[0].display])
            #expect(RunningMac.arrangement(before, after, read) == nil)
        }
        #expect(RunningMac.displays([1: frame], [1: frame], read) == [read[0].display])
    }

    /// While they sleep, AppKit can still have old ones.
    @Test @MainActor func withoutDisplaysInCoreGraphicsThereAreNone() {
        let mac = RunningMac(request: Settings().time(.rescueRequest), readList: { _ in [] }, findMissionControl: { [] }, readArrangement: { [:] })
        #expect(mac.displays == [])
    }

    /// A run watches the displays only from then on.
    @Test @MainActor func theDisplaysAreReadAfterTheApplications() {
        let order = Mutex<[String]>([])
        _ = RunningMac(
            request: Settings().time(.rescueRequest), readList: { _ in [] }, findMissionControl: { [] },
            readApplications: {
                order.withLock { $0.append("applications") }
                return []
            },
            readArrangement: {
                order.withLock { $0.append("displays") }
                return [:]
            })
        #expect(order.withLock { $0 } == ["applications", "displays", "displays"])
    }

    /// Between two looks, a display can go and come back.
    @Test @MainActor func anAnnouncedChangeCounts() {
        let mac = RunningMac(request: Settings().time(.rescueRequest))
        // Without displays, they count as changed from the start.
        guard !mac.displaysHaveChanged() else { return }
        RunningMac.displaysWereAnnounced()
        #expect(mac.displaysHaveChanged())
        #expect(!RunningMac(request: Settings().time(.rescueRequest)).displaysHaveChanged())
    }
}
