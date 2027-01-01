import CoreGraphics

/// The windows that macOS lists.
struct Listed: Sendable {
    var windows: [ListedWindow]
    /// Those that are missing in `windows` because macOS refused to say whether they are open. Nil if it gave no list of
    /// the windows that are not on the screen.
    var refused: Set<Int>?
    /// The other ones for which macOS refused. They count only if an application reports them, or if they can belong to one that was
    /// opened or shown again during the run.
    var doubtful: [ListedWindow] = []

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
    /// The processes with a window, whatever its place is, or with something like a dialog out of reach. Nil without a list.
    var owners: Set<Int32>?

    func listing(of number: Int) -> Listing { listed?.listing(of: number) ?? .notKnown }
}

extension MacReader {
    /// Those on the screen, front to back, and then the open ones that macOS does not list there, because
    /// they are wholly outside every display.
    func list(until deadline: Instant) -> ListAnswer {
        // The ones that would be out of reach if they are open.
        let pids = Set(applications.filter { !$0.isHidden }.map(\.pid))
        let known = Set(applications.map(\.pid))
        // A hidden application can be shown again during the run.
        func mayMatter(_ window: ListedWindow) -> Bool {
            known.contains(window.pid) ? window.isOpaque : isLostWindowOfNewOwner(window, known)
        }
        return list(until: deadline, isEnough: { _ in false }, mayMatter: mayMatter) {
            pids.contains($0.pid) && $0.looksReal && displays.lose($0.frame)
        }
    }

    /// `known`: the processes of the applications that ran at the start.
    func isLostWindowOfNewOwner(_ window: ListedWindow, _ known: Set<Int32>) -> Bool {
        !known.contains(window.pid) && window.looksReal && displays.lose(window.frame, isOrdinary: false)
    }

    /// Only for finding these windows. If all are on the screen, nothing else is asked, because the places would get old.
    func list(_ numbers: Set<Int>, until deadline: Instant) -> ListAnswer {
        list(until: deadline, isEnough: { numbers.isSubset(of: $0.map(\.number)) }, mayMatter: { _ in false }) {
            numbers.contains($0.number)
        }
    }

    /// `mayMatter`: only if more is known about it than macOS says.
    private func list(
        until deadline: Instant, isEnough: ([ListedWindow]) -> Bool, mayMatter: (ListedWindow) -> Bool,
        matters: (ListedWindow) -> Bool
    ) -> ListAnswer {
        // Many background helpers have something on another layer, so only what is out of reach counts there.
        func owns(_ window: ListedWindow) -> Bool {
            window.looksReal || window.canBeDialog && displays.lose(window.frame, isOrdinary: false)
        }
        // Each has its own answer, so that one without an answer does not take the others with it.
        let onScreen = runTogether([0], until: deadline) { _ in onScreenWindows() }[0] ?? nil
        guard let onScreen else { return ListAnswer() }
        var windows = onScreen.windows
        var answer = ListAnswer(
            isMissionControlOpen: onScreen.isMissionControlOpen, owners: Set(windows.filter(owns).map(\.pid)))
        guard answer.isMissionControlOpen == false else { return answer }
        answer.listed = Listed(windows: windows, refused: [])
        if isEnough(windows) { return answer }
        /// Nil also if Mission Control was not closed then.
        func known() -> [KnownWindow]? {
            guard let snapshot = runTogether([0], until: deadline, { _ in allWindows() })[0] ?? nil else { return nil }
            if snapshot.isMissionControlOpen != false { answer.isMissionControlOpen = snapshot.isMissionControlOpen }
            return snapshot.isMissionControlOpen == false ? snapshot.windows : nil
        }
        func refusedOnes(_ windows: [KnownWindow]) -> Set<Int> {
            Set(windows.filter { $0.isOpenHere == nil && matters($0.window) }.map(\.window.number))
        }
        func doubtfulOnes(_ windows: [KnownWindow]) -> [ListedWindow] {
            windows.filter { $0.isOpenHere == nil && !matters($0.window) && mayMatter($0.window) }.map(\.window)
        }
        guard let first = known() else {
            answer.listed?.refused = nil
            return answer
        }
        var (refused, doubtful) = (refusedOnes(first), doubtfulOnes(first))
        // A window that has just closed is gone now. For any other one, it is not known if it is lost, also if it was
        // not there before.
        let again = refused.isEmpty && doubtful.isEmpty ? [] : known()
        if let again {
            let answered = Set(first.filter { $0.isOpenHere != nil }.map(\.window.number))
            refused = refusedOnes(again).subtracting(answered)
            doubtful = doubtfulOnes(again).filter { !answered.contains($0.number) }
        }
        // Each keeps its depth, and has its newest place. Also those that came onto the screen only after the first list.
        var depths = Dictionary(windows.enumerated().map { ($1.number, $0) }, uniquingKeysWith: { first, _ in first })
        for other in first + (again ?? []) where other.isOpenHere == true {
            if let depth = depths[other.window.number] {
                windows[depth] = other.window
            } else {
                depths[other.window.number] = windows.count
                windows.append(other.window)
            }
        }
        answer.listed = Listed(windows: windows, refused: refused, doubtful: doubtful)
        answer.owners?.formUnion(windows.filter(owns).map(\.pid))
        return answer
    }
}
