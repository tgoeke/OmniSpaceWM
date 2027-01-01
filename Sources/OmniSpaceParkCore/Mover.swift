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
    /// Without any extra time.
    private let usualEnd: Instant
    private let extra: ExtraTime
    private let roundTime: Duration
    private let settle: Duration
    /// For macOS to say where a window is, or whether Mission Control is open.
    private let request: Duration
    /// The same for Mission Control after half of the time.
    private let missionControl: Duration

    /// The time for some moves of one application, and for reading those windows after that. A slow application that still moves
    /// windows gets further rounds.
    private struct Round {
        var start: Instant
        var deadline: Instant
        /// Whether the application has moved a window in it. Then the run waits for its last answer.
        var hasMoved = false
    }
    private struct Rounds {
        /// For an application that is not in `later`.
        let first: Round
        var later: [Application: Round] = [:]
        /// Then no application gets another one.
        var areOver = false

        subscript(_ application: Application) -> Round {
            get { later[application] ?? first }
            set { later[application] = newValue }
        }
    }
    private let rounds: Mutex<Rounds>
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

    private let inViewOnes = Mutex<Set<Int>>([])
    /// The windows that macOS had on the screen at any time.
    var inView: Set<Int> { inViewOnes.withLock { $0 } }

    private let inMotionOnes = Mutex<Set<Int>>([])
    /// The windows whose two places were apart only because something was moving them, whether they were moved or not.
    var inMotion: Set<Int> { inMotionOnes.withLock { $0 } }

    init(
        mac: any Mac, changes: DisplayChanges, displays: [Display], target: Display, all: Bool, usualEnd: Instant,
        extra: ExtraTime, roundTime: Duration, settle: Duration, request: Duration, missionControl: Duration
    ) {
        self.mac = mac
        self.changes = changes
        self.displays = displays
        self.target = target
        self.all = all
        self.usualEnd = usualEnd
        self.extra = extra
        self.roundTime = roundTime
        rounds = Mutex(Rounds(first: Round(start: .now, deadline: usualEnd + extra.used)))
        self.settle = settle
        self.request = request
        self.missionControl = missionControl
    }

    /// A window without a landing could not be checked after its move.
    func run(_ moves: [Move]) -> [Int: Landing] {
        let groups = Dictionary(grouping: moves, by: \.application)
        _ = runTogether(Array(groups.keys), until: rounds.withLock { $0.first.deadline }, extend: goOn) { application in
            do { try self.move(groups[application] ?? [], of: application) } catch {
                guard (error as? NoAnswer)?.isForbidden == true else { return }
                self.forbiddenOnes.withLock { _ = $0.insert(application) }
            }
        }
        return landings.withLock { $0 }
    }

    // MARK: Rounds

    /// The end of the latest round of those that are left. Nil if all have ended. No window is asked to move after that, because
    /// an application gets another round under the same lock.
    private func goOn(for left: Set<Application>) -> Instant? {
        rounds.withLock { rounds in
            let now = Instant.now
            let ends = left.map { application in
                let round = rounds[application]
                // It notices only after its last answer that the round has ended.
                return round.hasMoved && round.deadline <= now ? extra.extend(usualEnd, to: round.deadline + request) : round.deadline
            }
            if let end = ends.max(), end > now { return end }
            rounds.areOver = true
            return nil
        }
    }

    /// False if there is no time for it, or if the run has ended already.
    private func startNextRound(of application: Application) -> Bool {
        guard !changes.wereSeen() else { return false }
        return rounds.withLock { rounds in
            guard !rounds.areOver else { return false }
            let now = Instant.now
            let end = extra.extend(usualEnd, to: max(rounds[application].deadline, now + roundTime))
            guard end > now + settle + request else { return false }
            rounds[application] = Round(start: now, deadline: end)
            return true
        }
    }

    private func round(of application: Application) -> Round { rounds.withLock { $0[application] } }

    /// What is left to do for one application.
    private struct Queue {
        var waiting: [Move]
        /// Asked to move, but not read or corrected in time after that.
        var unread: [Move] = []
        /// Those that were in `unread` once. They are not read in a third round.
        var wereUnread: Set<Int> = []
        /// Those whose request to move got no answer. It can still be carried out later.
        var unanswered: Set<Int> = []
        /// Those that the application did not answer for before their move. Each is tried once more.
        var wereTried: Set<Int> = []
        /// Those for which macOS did not say in time whether Mission Control is open. It is asked once more.
        var late: Set<Int> = []
        /// Whether that was too late for one of them again. Then no other one is put off.
        var isMacOSSilent = false
        /// Whether there was another round although no window was moved in the one before.
        var hadSecondChance = false

        /// Behind the others, but an urgent one still before those that are not.
        mutating func putOff(_ move: Move, _ isUrgent: (Move) -> Bool) {
            let end = isUrgent(move) ? waiting.firstIndex { !isUrgent($0) } : nil
            waiting.insert(move, at: end ?? waiting.endIndex)
        }
    }

    // MARK: Moves

    private func move(_ moves: [Move], of application: Application) throws {
        // With `--all`, the lost ones first. The others can wait long for an answer from macOS.
        var queue = Queue(waiting: moves.filter(isUrgent) + moves.filter { !isUrgent($0) })
        while try moveSome(of: &queue, of: application), !(queue.waiting.isEmpty && queue.unread.isEmpty), startNextRound(of: application) {}
    }

    private func isUrgent(_ move: Move) -> Bool { move.isMisplaced || displays.lose(move.window.frame) }

    /// One round. False if there is no point in another one. Moves or corrects no further window after the first request that gets no
    /// answer, because the next one would probably not get one either. But what was done before that is still confirmed.
    private func moveSome(of queue: inout Queue, of application: Application) throws -> Bool {
        let round = round(of: application)
        // Only once, because a slow application needs the time for its windows.
        let isHidden = try ask(application) { () throws(NoAnswer) in try mac.isHidden(application) }
        // Each move takes at least four requests, and then one more to confirm it. That one must not come too late.
        let lastStart = round.start + (end(of: round) - round.start) * 3 / 4
        var moved = queue.unread
        queue.unread = []
        var isAnyAsked = false
        let allMoves = Result {
            while let next = queue.waiting.first, !isAnyAsked || .now < lastStart {
                queue.waiting.removeFirst()
                do {
                    // If all of the time went by like that, no window would be moved, and there would be no other round.
                    let mayWait = !queue.isMacOSSilent && !queue.late.contains(next.window.id) && .now < lastStart
                    switch try startAgain(next, inHiddenApplication: isHidden, mayWait: mayWait, &queue.isMacOSSilent) {
                    case .move(let move):
                        isAnyAsked = true
                        do { try self.move(move) } catch {
                            if changed.contains(move.window.id) {
                                moved.append(move)
                                queue.unanswered.insert(move.window.id)
                            }
                            throw error
                        }
                        moved.append(move)
                        rounds.withLock { $0[application].hasMoved = true }
                    case .later:
                        queue.late.insert(next.window.id)
                        queue.putOff(next, isUrgent)
                    case .no: break
                    }
                } catch {
                    if !changed.contains(next.window.id) {
                        if error is TooLate {
                            queue.waiting.insert(next, at: 0)
                        } else if isPassing(error), queue.wereTried.insert(next.window.id).inserted {
                            queue.putOff(next, isUrgent)
                        }
                    }
                    throw error
                }
            }
        }
        var resized: [Move] = []
        let allCorrections = Result { if !moved.isEmpty { try confirm(moved, &resized, unanswered: queue.unanswered, in: round) } }
        let landings = landings.withLock { $0 }
        queue.unread = moved.filter { move in
            let id = move.window.id
            return (landings[id] == nil || resized.contains { $0.window.id == id }) && queue.wereUnread.insert(id).inserted
        }
        var errors: [any Error] = []
        for result in [allMoves, allCorrections] { if case .failure(let error) = result { errors.append(error) } }
        if let error = errors.first(where: { !isPassing($0) }) { throw error }
        if errors.isEmpty || self.round(of: application).hasMoved { return true }
        defer { queue.hadSecondChance = true }
        return !queue.hadSecondChance
    }

    /// Whether the application can still answer in another round.
    private func isPassing(_ error: any Error) -> Bool { error is TooLate || (error as? NoAnswer)?.isForbidden == false }

    /// Reads the windows after their moves, and corrects their size. `resized` gets those that it had no time to correct.
    private func confirm(_ moved: [Move], _ resized: inout [Move], unanswered: Set<Int>, in round: Round) throws {
        // Some applications put their windows back a moment later. So only what is seen after that counts.
        try pause(in: round)
        // A window that was put back, or that the owner took elsewhere, is left there. Only a changed size
        // is corrected.
        func isResized(_ frame: CGRect, _ move: Move) -> Bool { !frame.hasSize(of: move.target) && frame.hasOrigin(of: move.target) }
        for move in moved {
            guard let frame = try confirm(move) else { continue }
            if isResized(frame, move) { resized.append(move) }
            // Nobody knows whether it will still move.
            if unanswered.contains(move.window.id), !frame.hasOrigin(of: move.target) { landings.withLock { $0[move.window.id] = nil } }
        }
        var corrected: [Move] = []
        while let move = resized.first {
            if try correct(move, if: { isResized($0, move) }) { corrected.append(move) }
            resized.removeFirst()
        }
        guard !corrected.isEmpty else { return }
        // The application can undo this too. It is not corrected again.
        try pause(in: round)
        for move in corrected { _ = try confirm(move) }
    }

    /// Does not wait if it would be too late to ask anything after that.
    private func pause(in round: Round) throws {
        guard .now + settle < round.deadline else { throw TooLate() }
        Thread.sleep(forTimeInterval: settle.inSeconds)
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
        guard var now = try ask(move.application, look) else {
            note(.closed, for: move)
            return .no
        }
        var choice = Choice(now, inHiddenApplication: isHidden, displays: displays, target: target, all: all)
        var isLost = choice == .move(isLost: true)
        var isClosed = false
        /// When macOS was asked whether Mission Control is open. Its answer can be as old as that.
        var askedAt = Instant.now
        if let suspect = move.suspect, choice.mayMove {
            // macOS can have caught up since the second look, or the window can have gone to another Space.
            let answer = mac.list([suspect.number], until: min(end(of: round(of: move.application)), .now + request))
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
            // macOS shows that it is back, and its application may not know that yet.
            case .apart(_, let places) where isBack(places, move):
                note(.notCompared, for: move)
                return .no
            case .agrees(_, let place) where !all && displays.reach(place): choice = .leave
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
        /// Nil if nothing speaks against the move.
        func askOnceMore() throws -> Start? {
            // The end of the round says nothing about macOS.
            guard .now < round(of: move.application).deadline else { throw TooLate() }
            let start = Instant.now
            let answer = askForMissionControl(besides: move, until: answerEnd(for: move.application, isMacOSSilent))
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
            // A question without an answer is not repeated for that.
            askedAt = isClosed ? start : .now
            place = isClosed ? answer?.place : nil
            return nil
        }
        if !isClosed, let stop = try askOnceMore() { return stop }
        // That can take long, and somebody can have moved the window meanwhile.
        do {
            guard let newer = try ask(move.application, look) else {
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
        // A slow application leaves enough time to open it.
        if isOld(askedAt), let stop = try askOnceMore() { return stop }
        if let place {
            let places = TwoPlaces(reported: now.frame, listed: place)
            // macOS can know before the application that somebody has just brought it back.
            if places.areApart, move.suspect == nil ? displays.reach(place) : isBack(places, move) {
                note(.notCompared, for: move)
                return .no
            }
            // If they agree, one of them in reach is enough. Otherwise a point more or less at the limit would decide.
            if isLost, !all, !places.areApart, displays.reach(place) {
                note(.skipped(.leave), for: move)
                return .no
            }
            // This answer is newer than the one that the window was compared with.
            let isInReach = Choice(now, inHiddenApplication: isHidden, displays: displays, target: target, all: all) == .leave
            if move.isMisplaced, isInReach, let suspect = move.suspect, !places.areApart || !places.areSame(as: suspect.places) {
                if places.areApart { inMotionOnes.withLock { _ = $0.insert(move.window.id) } }
                note(places.areApart ? .inMotion : .skipped(.leave), for: move)
                return .no
            }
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

    /// Whether macOS has it in reach although its application does not. One that was so at the first look, and is as wrong as then, does
    /// not count, because nobody brought it back.
    private func isBack(_ places: TwoPlaces, _ move: Move) -> Bool {
        let isStillWrong = move.suspect.map { displays.reach($0.places.listed) && places.isAsFarApart(as: $0.places) } == true
        return displays.reach(places.listed) && displays.lose(places.reported) && !isStillWrong
    }

    /// Whether Mission Control can have been opened since macOS was asked. Checked before every request to a window.
    private func isOld(_ since: Instant) -> Bool { .now - since > missionControl }

    /// The rest of the time is for reading the windows after their moves.
    private func end(of round: Round) -> Instant { round.deadline - settle }

    /// For macOS to say whether Mission Control is open. After half of the time, or if it was too late before, no window waits long for it.
    private func answerEnd(for application: Application, _ isMacOSSilent: Bool = false) -> Instant {
        let round = round(of: application)
        let half = isMacOSSilent ? round.start : round.start + (round.deadline - round.start) / 2
        return min(round.deadline, max(min(half, .now + request), .now + missionControl))
    }

    private func move(_ move: Move) throws {
        try setPosition(move)
        func isWrong(_ frame: CGRect) -> Bool {
            if frame.isClose(to: move.target) { return false }
            // Usable at a third place: the owner took it there. That can be close to where it was out of reach.
            let isBack = frame.isClose(to: move.window.frame) && (all || displays.reach(move.window.frame))
            return frame.hasOrigin(of: move.target) || isBack || !displays.reach(frame)
        }
        guard let first = try readBack(move), isWrong(first) else { return }
        // The window can change size on its way to a display with another scale, and its
        // position can be refused until it is small enough.
        // Only what is seen after the pause counts.
        if try !correct(move, if: isWrong) { landings.withLock { $0[move.window.id] = nil } }
    }

    /// False if it did nothing.
    private func correct(_ move: Move, if isWrong: (CGRect) -> Bool) throws -> Bool {
        var (isOpen, place, answeredAt) = askAboutMissionControl(for: move)
        // The answer can take long, and the owner can have moved the window meanwhile.
        guard let now = try confirm(move), isWrong(now) else { return false }
        if isOld(answeredAt) { (isOpen, place, answeredAt) = askAboutMissionControl(for: move) }
        // Without an answer, only a window that is still out of reach is corrected.
        guard isOpen.map({ !$0 }) ?? displays.lose(now) else {
            uncorrectedOnes.withLock { _ = $0.insert(move.window.id) }
            return false
        }
        // It was moved only because its two places were apart. Back where it was, it stays if they agree now, or if it left the screen.
        if move.isMisplaced, !all, !now.hasOrigin(of: move.target), displays.reach(now) {
            switch place.map(Listing.at) ?? listing(for: move) {
            case .at(let place): if !TwoPlaces(reported: now, listed: place).areApart { return false }
            case .notInView: return false
            case .notKnown:
                uncorrectedOnes.withLock { _ = $0.insert(move.window.id) }
                return false
            }
        }
        // Where it was seen before this says nothing any more.
        landings.withLock { $0[move.window.id] = nil }
        uncorrectedOnes.withLock { _ = $0.remove(move.window.id) }
        if !now.hasSize(of: move.target) {
            try request(move) { () throws(NoAnswer) in try mac.setSize(move.target.size, of: move.window.id) }
            // Without an answer, the place follows, because a window with only the new size can be worse off than before.
            if isOld(answeredAt), askAboutMissionControl(for: move).isOpen == true {
                uncorrectedOnes.withLock { _ = $0.insert(move.window.id) }
                _ = try confirm(move)
                return true
            }
        }
        try setPosition(move)
        return true
    }

    /// Also for a window beyond every display, which is not on the screen either.
    private func listing(for move: Move) -> Listing {
        guard let number = move.suspect?.number else { return .notKnown }
        return mac.list([number], until: min(end(of: round(of: move.application)), .now + request)).listing(of: number)
    }

    /// `isOpen` is nil if macOS did not say so in time. The age counts from the answer here: if macOS is slow, another one would not be newer,
    /// and the questions would take the time for the other corrections.
    private func askAboutMissionControl(for move: Move) -> (isOpen: Bool?, place: CGRect?, answeredAt: Instant) {
        let answer = askForMissionControl(besides: move, until: answerEnd(for: move.application))
        return (answer?.isOpen, answer?.isOpen == false ? answer?.place : nil, .now)
    }

    /// With the place of the window in the same list, if its number is known. Nil if there was no answer in time.
    private func askForMissionControl(besides move: Move, until deadline: Instant) -> (isOpen: Bool?, place: CGRect?)? {
        let number = move.window.number ?? move.suspect?.number
        let answer = runTogether([0], until: deadline) { [mac] _ -> (isOpen: Bool?, place: CGRect?) in
            number.map(mac.isMissionControlOpen(besides:)) ?? (mac.isMissionControlOpen(), nil)
        }[0]
        if answer?.place != nil { inViewOnes.withLock { _ = $0.insert(move.window.id) } }
        return answer
    }

    private func setPosition(_ move: Move) throws {
        try request(move) { () throws(NoAnswer) in try mac.setPosition(move.target.origin, of: move.window.id) }
    }

    /// Without the check, a window could be sent to where a display was before, or get a size for it.
    private func request(_ move: Move, _ change: () throws(NoAnswer) -> Void) throws {
        if changes.wereSeen() { throw DisplaysChanged() }
        // Before the answer, which may never come.
        let isFirst = changedOnes.withLock { $0.insert(move.window.id).inserted }
        do { try ask(move.application, change) } catch {
            // It was forbidden, or too late to ask.
            if isFirst, (error as? NoAnswer)?.isForbidden != false { changedOnes.withLock { _ = $0.remove(move.window.id) } }
            throw error
        }
    }

    private func readBack(_ move: Move) throws -> CGRect? {
        try ask(move.application) { () throws(NoAnswer) in try mac.frame(of: move.window.id) }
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

    /// Nothing is asked after the end of the round, however late the last answer came.
    private func ask<Value>(_ application: Application, _ request: () throws(NoAnswer) -> Value) throws -> Value {
        guard ContinuousClock.now < round(of: application).deadline else { throw TooLate() }
        return try request()
    }
}
