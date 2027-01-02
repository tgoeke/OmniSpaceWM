import CoreGraphics

/// Compares the windows that applications report with the CoreGraphics list.
struct WindowList {
    /// Not even a small title bar with its buttons fits into less, so it is not a real window.
    static let smallest = CGSize(width: 40, height: 20)

    /// Front to back.
    private(set) var reported: [(listed: ListedWindow, window: AppWindow)] = []
    /// Listed windows that no application reported.
    private(set) var unreported: [ListedWindow] = []

    /// Each reported window accounts for one listed window at most, because several
    /// windows can be parked at the same place. `known` are the numbers of which the window is known, also of one that is closed for its
    /// application. No other window has those.
    init(_ listed: [ListedWindow], reported: [Application: [AppWindow]], known: Set<Int> = []) {
        var waiting = Dictionary(reported.map { ($0.key.pid, $0.value) }, uniquingKeysWith: { first, _ in first })
        var found: [Int: AppWindow] = [:]
        func match(_ isSame: (AppWindow, ListedWindow) -> Bool) {
            for (depth, window) in listed.enumerated() where found[depth] == nil {
                guard let index = waiting[window.pid]?.firstIndex(where: { isSame($0, window) }) else { continue }
                found[depth] = waiting[window.pid]?.remove(at: index)
            }
        }
        /// But for a few points, also in width and height.
        func canBe(_ window: AppWindow, _ entry: ListedWindow) -> Bool {
            window.number == nil && !known.contains(entry.number) && window.kind != .minimized && entry.looksReal(as: window)
                && TwoPlaces(reported: window.frame, listed: entry.frame).agree
        }
        match { $0.number == $1.number }
        // The place is only a guess, so a window with a number never gets another one's.
        match { $0.number == nil && !known.contains($1.number) && $0.kind != .minimized && $0.frame.isClose(to: $1.frame) }
        // No other one covers a display in the same way.
        match { $0.number == nil && !known.contains($1.number) && $0.kind == .fullscreen && TwoPlaces(reported: $0.frame, listed: $1.frame).agree }
        // A few points aside, only if nothing else can be meant.
        let left = Dictionary(grouping: listed.indices.filter { found[$0] == nil && waiting[listed[$0].pid]?.isEmpty == false }, by: { listed[$0].pid })
        for (pid, depths) in left {
            let pairs = (waiting[pid] ?? []).map { window in (window, depths.filter { canBe(window, listed[$0]) }) }
            let claims = Dictionary(pairs.flatMap(\.1).map { ($0, 1) }, uniquingKeysWith: +)
            for (window, depths) in pairs { if depths.count == 1, claims[depths[0]] == 1 { found[depths[0]] = window } }
        }
        for (depth, window) in listed.enumerated() {
            if let match = found[depth] { self.reported.append((window, match)) } else { unreported.append(window) }
        }
    }

    var all: [ListedWindow] { reported.map(\.listed) + unreported }

    /// The fullscreen windows by process, for their toolbars. Only those in the list, because one on another Space has no toolbar here.
    var fullscreen: [Int32: [TwoPlaces]] {
        reported.reduce(into: [:]) { all, next in
            guard next.window.kind == .fullscreen else { return }
            let isGuess = next.window.number == nil && !next.window.frame.isClose(to: next.listed.frame)
            all[next.listed.pid, default: []].append(TwoPlaces(reported: next.window.frame, listed: next.listed.frame, isGuess: isGuess))
        }
    }

    var depths: [Int: Int] {
        Dictionary(reported.enumerated().map { ($1.window.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

/// What a run says about a window. Each one has one outcome at most, so no window is counted twice.
enum Outcome: Sendable {
    /// Only for a dry run.
    case toMove
    case moved
    /// Moved, but not wholly in view, or with the wrong size.
    case misfit
    case stuck
    /// Not known where it is, because there was no answer in time.
    case unconfirmed
    /// The permission was taken back after the request to move, so nobody can say where it is.
    case mayHaveMoved
    /// Not reported by its application, or the terminal may not control the application and nobody can add it.
    case notReported
    /// Not reported either, but over a reported window that is out of reach too, as a sheet is.
    case maybeSheet
    case dialog
    /// It was in reach, minimized, hidden or not open when the applications were asked.
    case nowLost
    /// Out of reach again or still, from the start on, and not moved. The report only says that something was not checked.
    case lostAllAlong
    /// Its application and macOS still report different places at the end.
    case wrongPosition
}

extension ListedWindow {
    /// 0 is for ordinary windows, 3 for floating ones and panels, and 8 for modal dialogs.
    private static let dialogLayers: Set<Int> = [0, 3, 8]

    var isOpaque: Bool { alpha >= 0.1 }

    var canBeSeen: Bool {
        isOpaque && frame.width >= WindowList.smallest.width && frame.height >= WindowList.smallest.height
    }

    /// For one that no application reports: menu bars, helpers and the like are on other layers.
    var looksReal: Bool { layer == 0 && canBeSeen }

    /// Whether it can be a dialog or a panel, as far as macOS shows it.
    var canBeDialog: Bool { Self.dialogLayers.contains(layer) && canBeSeen }

    /// `window` is what its application says about it. One that it calls ordinary can be on any layer, because some stay above
    /// all others, and of any size.
    func looksReal(as window: AppWindow?) -> Bool {
        window.map { $0.kind == .other ? canBeDialog : layer >= 0 && isOpaque } ?? looksReal
    }
}
