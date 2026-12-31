import CoreGraphics

/// The windows that macOS lists.
struct Listed: Sendable {
    var windows: [ListedWindow]
    /// Those that are missing in `windows` because macOS refused to say whether they are open. Nil if it gave no list of
    /// the windows that are not on the screen.
    var refused: Set<Int>?

    /// Whether macOS said of every window that matters whether it is open.
    var isComplete: Bool { refused?.isEmpty == true }

    func listing(of number: Int) -> Listing {
        if let window = windows.first(where: { $0.number == number }) { return .at(window.frame) }
        return refused.map { !$0.contains(number) } == true ? .notInView : .notKnown
    }
}

/// What macOS says about one window.
enum Listing: Equatable, Sendable {
    case at(CGRect)
    /// It is closed, on another Space or behind another tab.
    case notInView
    /// There was no answer in time, or no complete one, or Mission Control may have been open.
    case notKnown
}

extension MacReader {
    /// Those on the screen, front to back, and then the open ones that macOS does not list there, because
    /// they are wholly outside every display. Nil if macOS gives no list of those on the screen, or Mission Control may be open.
    func listed(until deadline: Instant) -> Listed? {
        // The ones that would be out of reach if they are open.
        let pids = Set(applications.filter { !$0.isHidden }.map(\.pid))
        return listed(until: deadline, isEnough: { _ in false }) {
            pids.contains($0.pid) && $0.looksReal && displays.lose($0.frame)
        }
    }

    /// Only for finding these windows. If all are on the screen, nothing else is asked, because the places would get old.
    func listed(_ numbers: Set<Int>, until deadline: Instant) -> Listed? {
        listed(until: deadline, isEnough: { numbers.isSubset(of: $0.map(\.number)) }) { numbers.contains($0.number) }
    }

    private func listed(
        until deadline: Instant, isEnough: ([ListedWindow]) -> Bool, matters: (ListedWindow) -> Bool
    ) -> Listed? {
        // Each has its own answer, so that one without an answer does not take the others with it.
        let onScreen = runTogether([0], until: deadline) { _ in windowsInTheirPlaces() }[0] ?? nil
        guard var windows = onScreen else { return nil }
        if isEnough(windows) { return Listed(windows: windows, refused: []) }
        let offScreen = { runTogether([0], until: deadline) { _ in offScreenWindows() }[0] ?? nil }
        func refusedOnes(_ windows: [OffScreenWindow]) -> Set<Int> {
            Set(windows.filter { $0.isOpenHere == nil && matters($0.window) }.map(\.window.number))
        }
        guard let first = offScreen() else { return Listed(windows: windows, refused: nil) }
        var refused = refusedOnes(first)
        // A window that has just closed is gone now. For any other one, it is not known if it is lost, also if it was
        // not there before.
        let again = refused.isEmpty ? [] : offScreen()
        if let again { refused = refusedOnes(again).subtracting(first.filter { $0.isOpenHere != nil }.map(\.window.number)) }
        var numbers = Set(windows.map(\.number))
        for other in first + (again ?? [])
        where other.isOpenHere == true && numbers.insert(other.window.number).inserted {
            windows.append(other.window)
        }
        return Listed(windows: windows, refused: refused)
    }
}
