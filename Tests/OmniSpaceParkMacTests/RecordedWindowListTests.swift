import CoreGraphics
import Foundation
import OmniSpaceParkCore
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
    private static func read(_ entries: [NSDictionary]) -> WindowSnapshot<(window: ListedWindow, isOnScreen: Bool)> {
        RunningMac.snapshot(RunningMac.windows(entries), missionControl: [windowManager])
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

    /// One display is enough, whatever the others are at that moment.
    @Test func oneCoveredDisplayIsEnough() {
        for display in Self.displays {
            for layer in [18, 19] { #expect(Self.read(Self.entries(Self.windowManager, layer, [display])).isMissionControlOpen == true) }
        }
    }

    @Test func withoutAWindowOfTheProcessMacOSDoesNotSay() {
        #expect(Self.read([]).isMissionControlOpen == nil)
        #expect(Self.read(Self.entries(Self.browser, 0, [(0, 30, 1680, 1860)])).isMissionControlOpen == nil)
        // The list of all windows also has those that the process keeps for later.
        let kept = Self.entries(Self.windowManager, 19, Self.displays, isOnScreen: false)
        #expect(Self.read(kept).isMissionControlOpen == nil && Self.read(kept + Self.always).isMissionControlOpen == false)
    }

    // MARK: Displays

    @Test func displaysAreOnlyUsedTogether() {
        let frames = Self.displays.map { CGRect(x: $0.0, y: $0.1, width: $0.2, height: $0.3) }
        func read(_ frames: [CGRect], inAppKit: [CGRect]? = nil) -> [(display: Display, inAppKit: CGRect)] {
            zip(frames, inAppKit ?? frames).map { (Display(vendor: 1, product: 1, isMain: false, frame: $0, usable: $0), $1) }
        }
        #expect(RunningMac.areTogether(frames, read(frames)))
        // Two that show the same are one display for AppKit.
        #expect(RunningMac.areTogether(frames + [frames[0]], read(frames)))
        // One is missing, one is new, and AppKit still has an old place.
        #expect(!RunningMac.areTogether(frames, read(Array(frames.dropLast()))))
        #expect(!RunningMac.areTogether(Array(frames.dropLast()), read(frames)))
        #expect(!RunningMac.areTogether(frames, read(frames, inAppKit: frames.dropLast() + [frames[3].offsetBy(dx: 0, dy: 200)])))
    }
}
