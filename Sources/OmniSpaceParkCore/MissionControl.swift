import CoreGraphics

/// One answer of macOS about its windows. Whether Mission Control was open and the places of the windows are from the same moment.
/// While it is open, every window in view has another place in the list than on its display. App Exposé and Show Desktop count too:
/// they do the same.
public struct WindowSnapshot<Window: Sendable>: Sendable {
    public var windows: [Window]
    /// Nil if macOS does not say.
    public var isMissionControlOpen: Bool?

    public init(windows: [Window], isMissionControlOpen: Bool?) {
        self.windows = windows
        self.isMissionControlOpen = isMissionControlOpen
    }
}

extension [ListedWindow] {
    /// In points. On macOS 27.3.1, the small windows of Mission Control were up to 96 high, and those over a display at least 1692
    /// wide and 1890 high.
    private static var smallestCoverSize: CGFloat { 400 }

    /// For the windows on the screen of the process that shows Mission Control. While it is open, one of them covers each whole
    /// display, above the ordinary windows: on layer 19, or 18 for Show Desktop. Otherwise it has only windows at the level of
    /// the desktop. Each of those belongs to one Space, so there may be none if every display shows a fullscreen window. They are
    /// not compared with the displays, which can change at that moment.
    public var showMissionControl: Bool {
        contains { $0.layer > 0 && Swift.min($0.frame.width, $0.frame.height) >= Self.smallestCoverSize }
    }
}

extension MacReader {
    /// Never waits longer. Nil also if there was no answer in time.
    func isMissionControlOpen(until deadline: Instant) -> Bool? {
        runTogether([0], until: deadline) { _ in isMissionControlOpen() }[0] ?? nil
    }
}

/// Whether this many windows are apart because macOS shows all of them in another way, for example in a view that nobody
/// recognizes. One application, or two windows, can really have a wrong place. More can too, so they are named, but not moved
/// for that reason.
func isViewOfMacOS(apart: [MisplacedWindow], ofCompared compared: Int) -> Bool {
    apart.count > 2 && apart.count * 2 > compared && Set(apart.map(\.application.pid)).count > 1
}
