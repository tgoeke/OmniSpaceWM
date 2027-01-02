import CoreGraphics

/// The windows that macOS lists.
struct Listed: Sendable {
    let windows: [ListedWindow]
    /// Those of `doubtful` that matter, whatever an application says. Nil if macOS gave no list of the windows that are not on the
    /// screen, or if it did not say at each question that Mission Control was closed.
    var refused: Set<Int>?
    /// Those that are missing in `windows` because macOS refused to say whether they are open, with their newest places.
    let doubtful: [ListedWindow]
    /// Every step asks for some number, and there can be thousands of windows.
    private let byNumber: [Int: Entry]

    init(windows: [ListedWindow], refused: Set<Int>?, doubtful: [ListedWindow] = []) {
        (self.windows, self.refused, self.doubtful) = (windows, refused, doubtful)
        byNumber = Self.byNumber(windows, doubtful)
    }

    private static func byNumber(_ windows: [ListedWindow], _ doubtful: [ListedWindow]) -> [Int: Entry] {
        Dictionary(windows.map { ($0.number, .listed($0)) } + doubtful.map { ($0.number, .doubtful($0)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Whether macOS said of every window that matters whether it is open.
    var isComplete: Bool { refused?.isEmpty == true }

    func listing(of number: Int) -> Listing {
        switch entry(of: number) {
        case .listed(let window): .at(window.frame)
        case .notInView: .notInView
        case .doubtful, .notKnown: .notKnown
        }
    }

    /// The newest answer about a number, for every step that needs one. What macOS refuses for another window changes nothing.
    /// `number` is nil for a window that belongs to no entry, as far as is known.
    func entry(of number: Int?) -> Entry {
        guard let number else { return isComplete ? .notInView : .notKnown }
        return byNumber[number] ?? (refused == nil ? .notKnown : .notInView)
    }

    /// Those of one application, by their numbers.
    func entries(of application: Application) -> [Int: Entry] {
        Self.byNumber(windows.filter { $0.pid == application.pid }, doubtful.filter { $0.pid == application.pid })
    }
}

/// What macOS says about a window, with its place.
enum Entry: Equatable, Sendable {
    case listed(ListedWindow)
    /// macOS refused to say whether it is open.
    case doubtful(ListedWindow)
    case notInView
    /// There was no list, or no complete one.
    case notKnown

    var window: ListedWindow? {
        switch self {
        case .listed(let window), .doubtful(let window): window
        case .notInView, .notKnown: nil
        }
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

    /// `known`: the processes of the applications that ran at the start. Each application has a bar of its own under the menu bar.
    func isLostWindowOfNewOwner(_ window: ListedWindow, _ known: Set<Int32>) -> Bool {
        !known.contains(window.pid) && canBeLost(window)
    }

    /// If it is an ordinary window. Partly behind the Dock, for example, it can also be a bar.
    func canBeLost(_ window: ListedWindow) -> Bool {
        window.looksReal && displays.lose(window.frame) && !displays.areMenuBar(window.frame)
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
        func areDoubtful(_ windows: [KnownWindow]) -> Bool {
            windows.contains { $0.isOpenHere == nil && (matters($0.window) || mayMatter($0.window)) }
        }
        guard let first = known() else {
            answer.listed?.refused = nil
            return answer
        }
        // A window that has just closed is gone at the second question. The newest answer decides where each one is, and whether it is open.
        let newest = areDoubtful(first) ? known() ?? first : first
        /// Where macOS last said that each one is open. That it was not open says nothing about a refusal after that.
        var places = Dictionary(windows.map { ($0.number, $0.frame) }, uniquingKeysWith: { first, _ in first })
        for other in first { if let isOpen = other.isOpenHere { places[other.window.number] = isOpen ? other.window.frame : nil } }
        var open: [Int: ListedWindow] = [:]
        var (refused, doubtful): (Set<Int>, [ListedWindow]) = ([], [])
        for (window, isOpen) in newest.map({ ($0.window, $0.isOpenHere) }) {
            if isOpen == true || isOpen == nil && places[window.number] == window.frame {
                open[window.number] = window
            } else if isOpen == nil {
                if matters(window) { refused.insert(window.number) } else if !mayMatter(window) { continue }
                doubtful.append(window)
            }
        }
        // Each keeps its depth. Those that came onto the screen only after the first list are last.
        windows = windows.compactMap { open.removeValue(forKey: $0.number) } + newest.compactMap { open.removeValue(forKey: $0.window.number) }
        // Once it was not closed, another question would have to confirm all of this.
        answer.listed = Listed(windows: windows, refused: answer.isMissionControlOpen == false ? refused : nil, doubtful: doubtful)
        answer.owners?.formUnion(windows.filter(owns).map(\.pid))
        return answer
    }
}
