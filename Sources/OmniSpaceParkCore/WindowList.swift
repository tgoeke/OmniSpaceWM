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
    /// windows can be parked at the same place.
    init(_ listed: [ListedWindow], reported: [Application: [AppWindow]]) {
        var waiting = Dictionary(reported.map { ($0.key.pid, $0.value) }, uniquingKeysWith: { first, _ in first })
        var found: [Int: AppWindow] = [:]
        func match(_ isSame: (AppWindow, ListedWindow) -> Bool) {
            for (depth, window) in listed.enumerated() where found[depth] == nil {
                guard let index = waiting[window.pid]?.firstIndex(where: { isSame($0, window) }) else { continue }
                found[depth] = waiting[window.pid]?.remove(at: index)
            }
        }
        match { $0.number == $1.number }
        // The place is only a guess, so a window with a number never gets another one's.
        match { $0.number == nil && $0.kind != .minimized && $0.frame.isClose(to: $1.frame) }
        for (depth, window) in listed.enumerated() {
            if let match = found[depth] { self.reported.append((window, match)) } else { unreported.append(window) }
        }
    }

    var all: [ListedWindow] { reported.map(\.listed) + unreported }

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
    var looksReal: Bool {
        layer == 0 && alpha >= 0.1
            && frame.width >= WindowList.smallest.width && frame.height >= WindowList.smallest.height
    }
}
