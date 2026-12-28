import CoreGraphics

/// A window that `parktest` did not choose and that macOS moved during a test. It has no field for a title.
struct MovedWindow: Equatable, Sendable {
    var application: String
    var pid: Int32
    var number: Int
    var start: CGRect
    /// Its first place on the parking display, if it was there.
    var parkedAt: CGRect?
    var end: End

    enum End: Equatable, Sendable {
        case at(CGRect), closed
        /// macOS gave no list of the windows.
        case unknown
    }

    var text: String {
        "\(application), window \(number): at the start \(start.text)\(parkedAt.map { ", then on the parking display \($0.text)" } ?? ""), "
            + "at the end \(end.text)"
    }
}

extension MovedWindow.End {
    fileprivate var text: String {
        switch self {
        case .at(let frame): frame.text
        case .closed: "closed"
        case .unknown: "not known"
        }
    }
}

/// The windows of other applications at a few moments of a test. When the parking display comes or goes, macOS can move any
/// of them, also one on a Space out of view.
struct OtherWindows {
    /// In this order.
    enum Moment: CaseIterable { case start, added, beforeRemoval, end }

    struct Look {
        var windows: [Int: (window: ListedWindow, isOnScreen: Bool)]
        var displays: [ConnectedDisplay]
        /// Otherwise a window can be on its way together with its display.
        var isSteady: Bool
        var time: Duration
        /// Since the look before. Somebody may then have moved a window.
        var wasUsed: Bool
    }

    private var looks: [Moment: Look] = [:]

    mutating func note(_ look: Look, at moment: Moment) { looks[moment] = look }

    /// Of the last look before this one.
    func time(before moment: Moment) -> Duration? {
        Moment.allCases.prefix { $0 != moment }.compactMap { looks[$0]?.time }.last
    }

    /// `areDisplaysSame` is false if somebody changed one, also if it is back. macOS had to move windows then, and only
    /// those on the parking display count.
    func moved(among applications: [Application], areDisplaysSame: Bool, except isChosen: (ListedWindow) -> Bool) -> [MovedWindow] {
        guard let start = looks[.start] else { return [] }
        let names = Dictionary(applications.filter { !$0.isBackground }.map { ($0.pid, $0.name) }, uniquingKeysWith: { first, _ in first })
        let all = Moment.allCases.compactMap { looks[$0] }
        let areDisplaysSame = areDisplaysSame && looks[.end]?.displays.physical.arrangement == start.displays.physical.arrangement
        return start.windows.sorted { $0.key < $1.key }.compactMap { number, original in
            guard let name = names[original.window.pid], original.window.looksReal, !isChosen(original.window) else { return nil }
            let parked = all.dropFirst().compactMap { $0.placeOnParkingDisplay(of: original.window) }.first
            let end = looks[.end]?.entry(original.window)
            var isElsewhere: Bool {
                guard areDisplaysSame, let last = looks[.end], last.isSteady, let end, original.isOnScreen || end.isOnScreen,
                    start.isMoved(original.window, in: last), !start.isHiddenBar(original.window, in: last), !last.isHiddenBar(end.window, in: start)
                else { return false }
                // Between two looks without a click or a key press.
                return zip(all, all.dropFirst()).contains { !$1.wasUsed && $0.isMoved(original.window, in: $1) }
            }
            guard parked != nil || isElsewhere else { return nil }
            return MovedWindow(
                application: name, pid: original.window.pid, number: number, start: original.window.frame, parkedAt: parked,
                end: looks[.end] == nil ? .unknown : end.map { .at($0.window.frame) } ?? .closed)
        }
    }
}

extension OtherWindows.Look {
    /// macOS can give the number of a closed window to one of another application.
    fileprivate func entry(_ window: ListedWindow) -> (window: ListedWindow, isOnScreen: Bool)? {
        windows[window.number].flatMap { $0.window.pid == window.pid ? $0 : nil }
    }

    fileprivate func placeOnParkingDisplay(of window: ListedWindow) -> CGRect? {
        // One that was out of reach can have been there before the display came.
        guard isSteady, let now = entry(window), now.isOnScreen, !now.window.frame.isWithinOnePoint(of: window.frame), displays.showingMost(of: now.window.frame)?.hasParkingNumbers == true
        else { return nil }
        return now.window.frame
    }

    /// Whether it is a toolbar that a fullscreen window hides here and shows in the other look, as in `gather-windows`. Without a
    /// permission, a window counts as fullscreen if it reaches both sides and the bottom of its display. An ordinary window can be
    /// as wide as a toolbar, but it is higher, or not at the top edge.
    fileprivate func isHiddenBar(_ bar: ListedWindow, in other: Self) -> Bool {
        guard let shown = other.entry(bar)?.window.frame, abs(shown.minX - bar.frame.minX) <= 2, abs(shown.width - bar.frame.width) <= 2
        else { return false }
        return displays.physical.map(\.whole).contains { display in
            let top = display.frame.minY
            guard abs(bar.frame.maxY - top) <= 2, shown.minY >= top - 2, shown.maxY <= top + display.frame.height / 4 else { return false }
            return windows.values.contains { window, isOnScreen in
                isOnScreen && window.pid == bar.pid && window.number != bar.number && abs(window.frame.minX - display.frame.minX) <= 2
                    && abs(window.frame.maxX - display.frame.maxX) <= 2 && abs(window.frame.maxY - display.frame.maxY) <= 2
                    && [display].hide(bar.frame, of: window.frame)
            }
        }
    }

    /// Not if it only followed its display.
    fileprivate func isMoved(_ window: ListedWindow, in later: Self) -> Bool {
        guard let before = entry(window)?.window.frame, let after = later.entry(window)?.window.frame else { return false }
        guard let home = displays.showingMost(of: before), let now = later.displays.first(where: { $0.key == home.key })
        else { return !after.isWithinOnePoint(of: before) }
        return !after.isWithinOnePoint(of: before.following(home.frame, to: now.frame))
    }
}
