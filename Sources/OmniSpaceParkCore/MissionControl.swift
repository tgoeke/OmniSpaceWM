import CoreGraphics

extension [ListedWindow] {
    /// For the windows of the process that shows Mission Control. While it is open, one of them covers each whole display, above
    /// the ordinary windows. App Exposé and Show Desktop count too: they do the same on macOS 27.3.1, the second one on another layer,
    /// and also change the places in the list. With all three closed, it has only windows at the level of the desktop.
    func showMissionControl(on displays: [CGRect]) -> Bool {
        contains { window in window.layer > 0 && displays.contains { $0.isInside(window.frame) } }
    }
}

extension MacReader {
    /// Nil if macOS does not say. The displays can have changed since the start, and its windows cover those that are there now.
    var isMissionControlOpen: Bool? {
        guard let windows = windowsOfMissionControl(), let frames = displayFrames() else { return nil }
        return windows.showMissionControl(on: frames)
    }

    /// The same, but it never waits longer.
    func isMissionControlOpen(until deadline: Instant) -> Bool? {
        runTogether([0], until: deadline) { _ in isMissionControlOpen }[0] ?? nil
    }

    /// Nil also if Mission Control was open just before or after the list, or if macOS does not say so. Every window in view then
    /// has another place in the list than on its display.
    func windowsInTheirPlaces() -> [ListedWindow]? {
        guard isMissionControlOpen == false, let windows = listedWindows(), isMissionControlOpen == false else { return nil }
        return windows
    }
}

/// Whether this many windows are apart because macOS shows all of them in another way, for example in a view that nobody
/// recognizes. One application, or two windows, can really have a wrong place. More can too, so they are named, but not moved
/// for that reason.
func isViewOfMacOS(apart: [MisplacedWindow], ofCompared compared: Int) -> Bool {
    apart.count > 2 && apart.count * 2 > compared && Set(apart.map(\.application.pid)).count > 1
}
