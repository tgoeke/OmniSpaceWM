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
    /// Whether its application reports it as out of reach just before the move. Only then it can be moved without an answer from macOS.
    var isLost = false
}

enum Landing: Equatable, Sendable {
    /// Where the window is at the last look, and what was asked for.
    case at(CGRect, asked: CGRect)
    case closed
    /// Not moved, because it no longer needed that just before the move.
    case skipped(Choice)
    /// Not moved either: its two places were apart, but somebody or something is moving it now.
    case inMotion
    /// The same, but macOS did not say where the window is. Or for any window: Mission Control was open, or macOS did not say that
    /// it was closed and the window needs that.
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
    /// The windows for which macOS has not said that yet, and whether the answer is late.
    private let questions = Mutex<[Int: Bool]>([:])
    private let landings = Mutex<[Int: Landing]>([:])
    private let forbiddenOnes = Mutex<Set<Application>>([])
    /// Those that the terminal may not control any more.
    var forbidden: Set<Application> { forbiddenOnes.withLock { $0 } }
    private let changedOnes = Mutex<Set<Int>>([])
    /// The windows that took a request, whatever became of them.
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

    /// Stops at the first request that gets no answer, because the next one would not get one either.
    private func move(_ moves: [Move], of application: Application) throws {
        // Only once, because a slow application needs the time for its windows.
        let isHidden = try ask { () throws(NoAnswer) in try mac.isHidden(application) }
        // With `--all`, the lost ones first. The others can wait long for an answer from macOS.
        let isUrgent = { (move: Move) in move.isMisplaced || self.displays.lose(move.window.frame) }
        try self.move(moves.filter(isUrgent), inHiddenApplication: isHidden)
        try self.move(moves.filter { !isUrgent($0) }, inHiddenApplication: isHidden)
    }

    private func move(_ moves: [Move], inHiddenApplication isHidden: Bool) throws {
        var moved: [Move] = []
        for move in moves {
            if let move = try startAgain(move, inHiddenApplication: isHidden) {
                try self.move(move)
                moved.append(move)
            }
        }
        guard !moved.isEmpty else { return }
        // Some applications put their windows back a moment later. So only what is seen after that counts.
        Thread.sleep(forTimeInterval: settle.inSeconds)
        var corrected: [Move] = []
        for move in moved {
            guard let frame = try readBack(move) else {
                note(.closed, for: move)
                continue
            }
            // A window that was put back, or that the owner took elsewhere, is left there. Only a changed size
            // is corrected.
            if !frame.hasSize(of: move.target), frame.hasOrigin(of: move.target) {
                if try correct(move, sizeToo: true) {
                    corrected.append(move)
                } else {
                    note(.at(frame, asked: move.target), for: move)
                }
            } else {
                note(.at(frame, asked: move.target), for: move)
            }
        }
        guard !corrected.isEmpty else { return }
        // The application can undo this too. It is not corrected again.
        Thread.sleep(forTimeInterval: settle.inSeconds)
        for move in corrected {
            note(try readBack(move).map { .at($0, asked: move.target) } ?? .closed, for: move)
        }
    }

    /// Seconds can have passed since the window was read, if another application was slow. Nil if it is
    /// not to be moved any more.
    private func startAgain(_ move: Move, inHiddenApplication isHidden: Bool) throws -> Move? {
        let look = { () throws(NoAnswer) in try self.mac.look(at: move.window.id, inHiddenApplication: isHidden) }
        guard let now = try ask(look) else {
            note(.closed, for: move)
            return nil
        }
        var choice = Choice(now, inHiddenApplication: isHidden, displays: displays, target: target, all: all)
        let isLost = choice == .move(isLost: true)
        var isClosed = false
        if let suspect = move.suspect, choice.mayMove {
            // macOS can have caught up since the second look, or the window can have gone to another Space.
            let answer = mac.list([suspect.number], until: min(end, .now + request))
            if answer.isMissionControlOpen == true {
                note(.notCompared, for: move)
                return nil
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
                return nil
            // Any other choice needs only the place that the application reports.
            case _ where choice != .leave: break
            case .apart where move.isMisplaced:
                if isInMotion {
                    note(.inMotion, for: move)
                    return nil
                }
                choice = .move(isLost: true)
            default: break
            }
        }
        guard case .move = choice else {
            note(.skipped(choice), for: move)
            return nil
        }
        var move = move
        move.isLost = isLost
        guard isClosed || mayRequest(move) else {
            note(.notCompared, for: move)
            return nil
        }
        if !now.frame.hasSize(of: move.window.frame) {
            let area = target.usable
            move.target.size = CGSize(
                width: min(now.frame.width, area.width), height: min(now.frame.height, area.height))
            move.target.origin.x = min(move.target.minX, area.maxX - move.target.width)
            move.target.origin.y = min(move.target.minY, area.maxY - move.target.height)
        }
        move.window = now
        return move
    }

    /// The rest of the time is for reading the windows after their moves.
    private var end: Instant { deadline - settle }

    /// Not while Mission Control is open. A lost window is moved without an answer, because it is worse for it to stay where it is.
    /// It does not wait while the answer for another one is late. After half of the time, no window waits long.
    private func mayRequest(_ move: Move) -> Bool {
        if move.isLost, questions.withLock({ $0.values.contains(true) }) { return true }
        let half = start + (deadline - start) / 2
        let end = min(deadline, max(min(half, .now + request), .now + missionControl))
        let id = move.window.id
        questions.withLock { $0[id] = false }
        let answer = runTogether([id], until: end) { _ in
            let isOpen = self.mac.isMissionControlOpen()
            self.questions.withLock { $0[id] = nil }
            return isOpen
        }[id]
        if answer == nil { questions.withLock { if $0[id] != nil { $0[id] = true } } }
        return (answer ?? nil).map { !$0 } ?? move.isLost
    }

    private func move(_ move: Move) throws {
        try setPosition(move)
        guard let first = try readBack(move), !first.isClose(to: move.target) else { return }
        // Usable at a third place: the owner took it there.
        guard first.hasOrigin(of: move.target) || first.isClose(to: move.window.frame) || !displays.reach(first)
        else { return }
        // The window can change size on its way to a display with another scale, and its
        // position can be refused until it is small enough.
        _ = try correct(move, sizeToo: !first.hasSize(of: move.target))
    }

    /// False if it did nothing. Nothing is asked between the two requests, because a window with only the new size would be worse
    /// off than before.
    private func correct(_ move: Move, sizeToo: Bool) throws -> Bool {
        guard mayRequest(move) else {
            uncorrectedOnes.withLock { _ = $0.insert(move.window.id) }
            return false
        }
        if sizeToo {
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
        try ask(change)
        changedOnes.withLock { _ = $0.insert(move.window.id) }
    }

    private func readBack(_ move: Move) throws -> CGRect? {
        try ask { () throws(NoAnswer) in try mac.frame(of: move.window.id) }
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
