import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Synchronization

struct Move: Sendable {
    var application: Application
    var window: AppWindow
    var target: CGRect
    /// If its two places were apart at the first look. It is not moved if it went to another Space since.
    var suspect: MisplacedWindow?
    /// Whether they were still so at the second look. Then it is moved even if one of them is in reach.
    var isMisplaced = false
}

enum Landing: Equatable, Sendable {
    /// Where the window is at the last look, and what was asked for.
    case at(CGRect, asked: CGRect)
    case closed
    /// Not moved, because it no longer needed that just before the move.
    case skipped(Choice)
    /// Not moved either: its two places were apart, but somebody or something is moving it now.
    case inMotion
    /// The same, but macOS did not say where the window is. Or for any window: Mission Control was open, macOS did not say that it was
    /// closed and the window needs that, or macOS listed the window in reach already.
    case notCompared
}

/// Moves windows and records where they really are.
final class Mover: Sendable {
    private struct TooLate: Error {}
    private struct DisplaysChanged: Error {}

    private let mac: any Mac
    private let changes: DisplayChanges
    private let displays: [Display]
    private let target: Display
    private let all: Bool
    private let deadline: Instant
    private let settle: Duration
    /// For macOS to say where a window is, or whether Mission Control is open.
    private let request: Duration
    /// The same for Mission Control after half of the time.
    private let missionControl: Duration
    private let start = Instant.now
    private let landings = Mutex<[Int: Landing]>([:])
    private let forbiddenOnes = Mutex<Set<Application>>([])
    /// Those that the terminal may not control any more.
    var forbidden: Set<Application> { forbiddenOnes.withLock { $0 } }
    private let changedOnes = Mutex<Set<Int>>([])
    /// The windows that were asked to move, whatever became of them. Not if the first request was forbidden.
    var changed: Set<Int> { changedOnes.withLock { $0 } }

    private let uncorrectedOnes = Mutex<Set<Int>>([])
    /// The windows that were moved, but not corrected after that because of Mission Control.
    var uncorrected: Set<Int> { uncorrectedOnes.withLock { $0 } }

    private let inMotionOnes = Mutex<Set<Int>>([])
    /// The windows whose two places were apart only because something was moving them, whether they were moved or not.
    var inMotion: Set<Int> { inMotionOnes.withLock { $0 } }

    init(
        mac: any Mac, changes: DisplayChanges, displays: [Display], target: Display, all: Bool, deadline: Instant,
        settle: Duration, request: Duration, missionControl: Duration
    ) {
        self.mac = mac
        self.changes = changes
        self.displays = displays
        self.target = target
        self.all = all
        self.deadline = deadline
        self.settle = settle
        self.request = request
        self.missionControl = missionControl
    }

    /// A window without a landing could not be checked after its move.
    func run(_ moves: [Move]) -> [Int: Landing] {
        let groups = Dictionary(grouping: moves, by: \.application)
        _ = runTogether(Array(groups.keys), until: deadline) { application in
            do { try self.move(groups[application] ?? [], of: application) } catch {
                guard (error as? NoAnswer)?.isForbidden == true else { return }
                self.forbiddenOnes.withLock { _ = $0.insert(application) }
            }
        }
        return landings.withLock { $0 }
    }

    /// Moves or corrects no further window after the first request that gets no answer, because the next one would not get one
    /// either. But what was done before that is still confirmed.
    private func move(_ moves: [Move], of application: Application) throws {
        // Only once, because a slow application needs the time for its windows.
        let isHidden = try ask { () throws(NoAnswer) in try mac.isHidden(application) }
        // With `--all`, the lost ones first. The others can wait long for an answer from macOS.
        let isUrgent = { (move: Move) in move.isMisplaced || self.displays.lose(move.window.frame) }
        // Each move takes at least three requests, and then one more to confirm it. That one must not come too late.
        let lastStart = start + (end - start) * 3 / 4
        var moved: [Move] = []
        var waiting = moves.filter(isUrgent) + moves.filter { !isUrgent($0) }
        /// Those for which macOS did not say in time whether Mission Control is open. It is asked once more.
        var late: Set<Int> = []
        /// Whether that was too late for one of them again. Then no other one is put off.
        var isMacOSSilent = false
        let allMoves = Result {
            while let next = waiting.first, moved.isEmpty || .now < lastStart {
                waiting.removeFirst()
                let mayWait = !isMacOSSilent && !late.contains(next.window.id)
                switch try startAgain(next, inHiddenApplication: isHidden, mayWait: mayWait, &isMacOSSilent) {
                case .move(let move):
                    try self.move(move)
                    moved.append(move)
                case .later:
                    late.insert(next.window.id)
                    // Behind the others, but a lost one still before those in view.
                    let end = isUrgent(next) ? waiting.firstIndex { !isUrgent($0) } : nil
                    waiting.insert(next, at: end ?? waiting.endIndex)
                case .no: break
                }
            }
        }
        guard !moved.isEmpty else { return try allMoves.get() }
        // Some applications put their windows back a moment later. So only what is seen after that counts.
        Thread.sleep(forTimeInterval: settle.inSeconds)
        // A window that was put back, or that the owner took elsewhere, is left there. Only a changed size
        // is corrected.
        func isResized(_ frame: CGRect, _ move: Move) -> Bool { !frame.hasSize(of: move.target) && frame.hasOrigin(of: move.target) }
        var resized: [Move] = []
        for move in moved {
            if let frame = try confirm(move), isResized(frame, move) { resized.append(move) }
        }
        var corrected: [Move] = []
        let allCorrections = Result {
            for move in resized where try correct(move, if: { isResized($0, move) }) { corrected.append(move) }
        }
        if !corrected.isEmpty {
            // The application can undo this too. It is not corrected again.
            Thread.sleep(forTimeInterval: settle.inSeconds)
            for move in corrected { _ = try confirm(move) }
        }
        try allMoves.get()
        try allCorrections.get()
    }

    private enum Start {
        case move(Move)
        /// It is not to be moved any more.
        case no
        /// macOS did not say in time whether Mission Control is open.
        case later
    }

    /// Seconds can have passed since the window was read, if another application was slow. `mayWait`: whether it can still be put off.
    private func startAgain(
        _ move: Move, inHiddenApplication isHidden: Bool, mayWait: Bool, _ isMacOSSilent: inout Bool
    ) throws -> Start {
        let look = { () throws(NoAnswer) in try self.mac.look(at: move.window.id, inHiddenApplication: isHidden) }
        guard var now = try ask(look) else {
            note(.closed, for: move)
            return .no
        }
        var choice = Choice(now, inHiddenApplication: isHidden, displays: displays, target: target, all: all)
        var isLost = choice == .move(isLost: true)
        var isClosed = false
        if let suspect = move.suspect, choice.mayMove {
            // macOS can have caught up since the second look, or the window can have gone to another Space.
            let answer = mac.list([suspect.number], until: min(end, .now + request))
            if answer.isMissionControlOpen == true {
                note(.notCompared, for: move)
                return .no
            }
            isClosed = answer.isMissionControlOpen == false
            let look = Look(now, answer.listing(of: suspect.number))
            let isInMotion = if move.isMisplaced, case .apart(_, let places) = look { !places.areSame(as: suspect.places) } else { false }
            if isInMotion { inMotionOnes.withLock { _ = $0.insert(move.window.id) } }
            switch look {
            case .notInView: choice = .leave
            // It stays where it is without an answer from macOS, because it can be on another Space. Not if it was out of
            // reach from the start.
            case .notCompared where !isLost || !displays.lose(suspect.places.reported):
                note(.notCompared, for: move)
                return .no
            // Any other choice needs only the place that the application reports.
            case _ where choice != .leave: break
            case .apart where move.isMisplaced:
                if isInMotion {
                    note(.inMotion, for: move)
                    return .no
                }
                choice = .move(isLost: true)
            default: break
            }
        }
        guard case .move = choice else {
            note(.skipped(choice), for: move)
            return .no
        }
        /// Where macOS lists it.
        var place: CGRect?
        if !isClosed {
            let number = move.window.number
            let answer = runTogether([0], until: answerEnd) { [mac] _ -> (isOpen: Bool?, place: CGRect?) in
                number.map(mac.isMissionControlOpen(besides:)) ?? (mac.isMissionControlOpen(), nil)
            }[0]
            if answer == nil {
                if mayWait { return .later }
                isMacOSSilent = true
            }
            // A lost window is moved without an answer, because it is worse for it to stay where it is.
            guard answer?.isOpen.map({ !$0 }) ?? isLost else {
                note(.notCompared, for: move)
                return .no
            }
            isClosed = answer?.isOpen == false
            if isClosed { place = answer?.place }
        }
        // That can take long, and somebody can have moved the window meanwhile.
        do {
            guard let newer = try ask(look) else {
                note(.closed, for: move)
                return .no
            }
            let newChoice = Choice(newer, inHiddenApplication: isHidden, displays: displays, target: target, all: all)
            let hasMoved = newer.frame.origin != now.frame.origin
            if move.isMisplaced, hasMoved { inMotionOnes.withLock { _ = $0.insert(move.window.id) } }
            // The two places of a misplaced one are still apart if it is where it was.
            if !move.isMisplaced || hasMoved || newChoice != .leave {
                guard case .move(let isLostNow) = newChoice else {
                    note(move.isMisplaced && newChoice == .leave ? .inMotion : .skipped(newChoice), for: move)
                    return .no
                }
                isLost = isLostNow
                guard isLost || isClosed else {
                    note(.notCompared, for: move)
                    return .no
                }
            }
            now = newer
        } catch let error as NoAnswer where !error.isForbidden && (isLost || move.isMisplaced && isClosed) {
            // The first answer has to do.
        }
        // macOS can know before the application that somebody has just brought it back. A suspect was compared already.
        if move.suspect == nil, let place, displays.reach(place), TwoPlaces(reported: now.frame, listed: place).areApart {
            note(.notCompared, for: move)
            return .no
        }
        var move = move
        if !now.frame.hasSize(of: move.window.frame) {
            let area = target.usable
            move.target.size = CGSize(
                width: min(now.frame.width, area.width), height: min(now.frame.height, area.height))
            move.target.origin.x = min(move.target.minX, area.maxX - move.target.width)
            move.target.origin.y = min(move.target.minY, area.maxY - move.target.height)
        }
        move.window = now
        return .move(move)
    }

    /// The rest of the time is for reading the windows after their moves.
    private var end: Instant { deadline - settle }

    /// For macOS to say whether Mission Control is open. After half of the time, no window waits long for it.
    private var answerEnd: Instant {
        let half = start + (deadline - start) / 2
        return min(deadline, max(min(half, .now + request), .now + missionControl))
    }

    private func move(_ move: Move) throws {
        try setPosition(move)
        func isWrong(_ frame: CGRect) -> Bool {
            // Usable at a third place: the owner took it there.
            !frame.isClose(to: move.target)
                && (frame.hasOrigin(of: move.target) || frame.isClose(to: move.window.frame) || !displays.reach(frame))
        }
        guard let first = try readBack(move), isWrong(first) else { return }
        // The window can change size on its way to a display with another scale, and its
        // position can be refused until it is small enough.
        // Only what is seen after the pause counts.
        if try !correct(move, if: isWrong) { landings.withLock { $0[move.window.id] = nil } }
    }

    /// False if it did nothing. Nothing is asked between the two requests, because a window with only the new size would be worse
    /// off than before.
    private func correct(_ move: Move, if isWrong: (CGRect) -> Bool) throws -> Bool {
        let isOpen = mac.isMissionControlOpen(until: answerEnd)
        // The answer can take long, and the owner can have moved the window meanwhile.
        guard let now = try confirm(move), isWrong(now) else { return false }
        // Without an answer, only a window that is still out of reach is corrected.
        guard isOpen.map({ !$0 }) ?? displays.lose(now) else {
            uncorrectedOnes.withLock { _ = $0.insert(move.window.id) }
            return false
        }
        // Where it was seen before this says nothing any more.
        landings.withLock { $0[move.window.id] = nil }
        uncorrectedOnes.withLock { _ = $0.remove(move.window.id) }
        if !now.hasSize(of: move.target) {
            try request(move) { () throws(NoAnswer) in try mac.setSize(move.target.size, of: move.window.id) }
        }
        try setPosition(move)
        return true
    }

    private func setPosition(_ move: Move) throws {
        try request(move) { () throws(NoAnswer) in try mac.setPosition(move.target.origin, of: move.window.id) }
    }

    /// Without the check, a window could be sent to where a display was before, or get a size for it.
    private func request(_ move: Move, _ change: () throws(NoAnswer) -> Void) throws {
        if changes.wereSeen() { throw DisplaysChanged() }
        // Before the answer, which may never come.
        let isFirst = changedOnes.withLock { $0.insert(move.window.id).inserted }
        do { try ask(change) } catch {
            // It was forbidden, or too late to ask.
            if isFirst, (error as? NoAnswer)?.isForbidden != false { changedOnes.withLock { _ = $0.remove(move.window.id) } }
            throw error
        }
    }

    private func readBack(_ move: Move) throws -> CGRect? {
        try ask { () throws(NoAnswer) in try mac.frame(of: move.window.id) }
    }

    /// Nil if it is closed.
    private func confirm(_ move: Move) throws -> CGRect? {
        let frame = try readBack(move)
        note(frame.map { .at($0, asked: move.target) } ?? .closed, for: move)
        return frame
    }

    private func note(_ landing: Landing, for move: Move) {
        landings.withLock { $0[move.window.id] = landing }
    }

    /// Nothing is asked after the deadline, however late the last answer came.
    private func ask<Value>(_ request: () throws(NoAnswer) -> Value) throws -> Value {
        guard ContinuousClock.now < deadline else { throw TooLate() }
        return try request()
    }
}
