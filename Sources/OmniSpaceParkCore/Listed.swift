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
    /// There was no answer in time, or no complete one, or it does not count because of Mission Control.
    case notKnown
}

/// The answer of macOS to one question for windows.
struct ListAnswer: Sendable {
    /// Nil if macOS gave no list of the windows on the screen, or if it does not say that Mission Control was closed then. The places
    /// would mean nothing.
    var listed: Listed?
    /// Whether it was open in any of the lists. Nil if macOS did not say so for one of them.
    var isMissionControlOpen: Bool?
    /// The processes with a window, whatever its place is. Nil without a list.
    var owners: Set<Int32>?

    func listing(of number: Int) -> Listing { listed?.listing(of: number) ?? .notKnown }
}

extension MacReader {
    /// Those on the screen, front to back, and then the open ones that macOS does not list there, because
    /// they are wholly outside every display.
    func list(until deadline: Instant) -> ListAnswer {
        // The ones that would be out of reach if they are open.
        let pids = Set(applications.filter { !$0.isHidden }.map(\.pid))
        return list(until: deadline, isEnough: { _ in false }) {
            pids.contains($0.pid) && $0.looksReal && displays.lose($0.frame)
        }
    }

    /// Only for finding these windows. If all are on the screen, nothing else is asked, because the places would get old.
    func list(_ numbers: Set<Int>, until deadline: Instant) -> ListAnswer {
        list(until: deadline, isEnough: { numbers.isSubset(of: $0.map(\.number)) }) { numbers.contains($0.number) }
    }

    private func list(
        until deadline: Instant, isEnough: ([ListedWindow]) -> Bool, matters: (ListedWindow) -> Bool
    ) -> ListAnswer {
        // Each has its own answer, so that one without an answer does not take the others with it.
        let onScreen = runTogether([0], until: deadline) { _ in onScreenWindows() }[0] ?? nil
        guard let onScreen else { return ListAnswer() }
        var windows = onScreen.windows
        var answer = ListAnswer(
            isMissionControlOpen: onScreen.isMissionControlOpen, owners: Set(windows.filter(\.looksReal).map(\.pid)))
        guard answer.isMissionControlOpen == false else { return answer }
        answer.listed = Listed(windows: windows, refused: [])
        if isEnough(windows) { return answer }
        /// Nil also if Mission Control was not closed then.
        func offScreen() -> [OffScreenWindow]? {
            guard let snapshot = runTogether([0], until: deadline, { _ in offScreenWindows() })[0] ?? nil else { return nil }
            if snapshot.isMissionControlOpen != false { answer.isMissionControlOpen = snapshot.isMissionControlOpen }
            return snapshot.isMissionControlOpen == false ? snapshot.windows : nil
        }
        func refusedOnes(_ windows: [OffScreenWindow]) -> Set<Int> {
            Set(windows.filter { $0.isOpenHere == nil && matters($0.window) }.map(\.window.number))
        }
        guard let first = offScreen() else {
            answer.listed?.refused = nil
            return answer
        }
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
        answer.listed = Listed(windows: windows, refused: refused)
        answer.owners?.formUnion(windows.filter(\.looksReal).map(\.pid))
        return answer
    }
}
