import CoreGraphics
import Foundation
import Testing

@testable import OmniSpaceParkCore

/// Always gives the same numbers for the same `state`.
private struct SameNumbers: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var number = state
        number = (number ^ (number >> 30)) &* 0xBF58_476D_1CE4_E5B9
        number = (number ^ (number >> 27)) &* 0x94D0_49BB_1331_11EB
        return number ^ (number >> 31)
    }
}

extension FakeMac.Window {
    fileprivate var isAway: Bool { kind == .minimized || kind == .fullscreen }
}

private let farAway = rect(9000, 0, 800, 600)

/// Invented windows, with up to two changes at any step of a run.
@Suite struct RandomRunTests {
    private enum Change: CaseIterable, Sendable {
        case closes, isMinimized, isFullscreen, isMoved, isClosedForApplication, comesApart, isLost, isRestored, isRestoredApart
        case isLostForItsApplication, goesToAnotherSpace, comesBack, isRefused, isOffByOne, isOffByOneForMacOS

        /// Whether its application has the window in reach at another place after it.
        var isMove: Bool { [.isMoved, .isOffByOne, .isOffByOneForMacOS].contains(self) }

        /// Whether it can put a window out of reach, by at least one of its places.
        var isBad: Bool { [.comesApart, .isLost, .isRestoredApart, .isLostForItsApplication].contains(self) }

        func apply(to window: inout FakeMac.Window) {
            switch self {
            case .closes: window.isClosed = true
            case .isMinimized: window.kind = .minimized
            case .isFullscreen: window.kind = .fullscreen
            case .isMoved: window.frame.origin = elsewhere.origin
            case .isClosedForApplication: window.isClosedForApplication = true
            case .comesApart: window.listedAside = CGVector(dx: -900, dy: 0)
            case .isLost: window.frame.origin = lost.origin
            // macOS still lists it where it was.
            case .isLostForItsApplication:
                let listed = window.listed
                window.frame.origin = lost.origin
                window.listedAside = CGVector(dx: listed.minX - lost.minX, dy: listed.minY - lost.minY)
            case .goesToAnotherSpace: (window.isListed, window.offScreen) = (false, .otherSpace)
            case .comesBack: if window.offScreen == .otherSpace { (window.isListed, window.offScreen) = (true, nil) }
            case .isRefused: if window.offScreen != .otherSpace { (window.isListed, window.offScreen) = (false, .refused) }
            // At the limit of reach.
            case .isOffByOne: if window.listedAside == .zero { (window.frame.origin, window.listedAside) = (CGPoint(x: 4953, y: 200), CGVector(dx: -1, dy: 0)) }
            case .isOffByOneForMacOS: if window.listedAside == .zero { (window.frame.origin, window.listedAside) = (CGPoint(x: 4952, y: 200), CGVector(dx: 1, dy: 0)) }
            case .isRestored: if window.isAway { window.kind = .ordinary }
            case .isRestoredApart: if window.isAway { (window.kind, window.listedAside) = (.ordinary, CGVector(dx: -900, dy: 0)) }
            }
        }
    }

    /// Other ones for a longer run by hand: RANDOM_SEEDS=11-500.
    private static let seeds: ClosedRange<Int> = {
        let ends = ProcessInfo.processInfo.environment["RANDOM_SEEDS"]?.split(separator: "-").compactMap { Int($0) } ?? []
        return ends.count == 2 && ends[0] <= ends[1] ? ends[0]...ends[1] : 1...10
    }()

    private typealias Step = (step: Int, window: Int, change: Change)

    /// Whether the run could know all of its changes: they came before the list that decided, and that showed something new, or its
    /// application was asked after them.
    private func isJudged(_ window: FakeMac.Window, _ own: [Step], on mac: FakeMac) -> Bool {
        // Its application is wrong if it calls it closed, and the window is still there.
        if own.allSatisfy({ $0.change == .isClosedForApplication }) { return true }
        let isSeen = mac.hasChangedInTheLastList(window.id)
        guard own.allSatisfy({ $0.step <= mac.lastListAt && (isSeen || $0.step < window.lookedAt) }) else { return false }
        // Somebody moves it between the last two looks, so it can be seen.
        return window.listedAside == .zero || !own.contains { $0.change.isMove && $0.step > mac.firstOfTheLastListsAt }
    }

    /// Whether the report has to say something because of it.
    private func isMissed(_ window: FakeMac.Window, on mac: FakeMac) -> Bool {
        guard !window.isClosed, window.kind != .minimized, window.offScreen != .otherSpace else { return false }
        // At the limit, one of its places in reach is enough.
        if abs(window.listedAside.dx) == 1, mac.displays.reach(window.frame) || mac.displays.reach(window.listed) { return false }
        let isOrdinary = window.kind != .other
        // Only macOS says where it is.
        guard window.isReported, !window.isClosedForApplication else { return mac.displays.lose(window.listed, isOrdinary: isOrdinary) }
        if mac.displays.lose(window.frame, isOrdinary: isOrdinary) { return true }
        // Without numbers, another window of the same size can be at its place: one that is not reported, or a fullscreen one.
        let isHidden = !mac.givesNumbers && mac.windows.contains {
            $0.id != window.id && (!$0.isReported || $0.kind == .fullscreen) && $0.pid == window.pid && $0.frame.size == window.frame.size
        }
        return window.listedAside != .zero && window.kind != .fullscreen && !isHidden
    }

    /// Whether nothing is wrong with a window in view. Somebody who moves it twice can take it back to where it was before its move.
    private func isRight(_ window: FakeMac.Window, _ own: [Step], on mac: FakeMac) -> Bool {
        window.kind != .minimized && window.offScreen != .otherSpace && window.listedAside == .zero && mac.displays.reach(window.frame) && own.count { $0.change == .isMoved } < 2
    }

    /// How many windows of the application the report calls out of reach or invisible at the end.
    private func mentions(of application: Application, in report: Report) -> Int {
        var (errors, misplaced, block) = (0, 0, 0)
        for line in report.lines {
            let number = line.split(separator: " ").compactMap { Int($0) }.first ?? 1
            if line.hasPrefix("  \(application.name): ") { block = Int(line.split(separator: " ").last ?? "") ?? 0 }
            if line.contains("MSG: 1105") {
                if line.contains("(\(application.name)) may be") { misplaced += number }
            } else if line.hasSuffix("MSG: 1103") || line.contains("ERR: ") {
                errors += block + (line.contains("(\(application.name)") || line.contains(", \(application.name)") ? number : 0)
            }
            if line.contains("MSG: ") || line.contains("ERR: ") { block = 0 }
        }
        return max(errors, misplaced)
    }

    /// Nothing that is out of reach may be missed in silence, and nothing that is in reach may be moved. A window that was changed itself
    /// is judged for the first only if the run could know that.
    @Test(arguments: seeds) func missesNothingInSilenceAndMovesNoGoodWindow(seed: Int) throws {
        var random = SameNumbers(state: UInt64(seed))
        for run in 1...2000 {
            // If each window has its own application, the report must name that, or say that something was not checked. Otherwise the
            // message about one window could hide that another one was missed.
            let owners = (1...4).map { app($0, "App\($0)") }
            let areAlone = Bool.random(using: &random)
            let mac = FakeMac(applications: areAlone ? owners : [notes, safari], givesNumbers: .random(using: &random))
            var (text, good) = ("seed \(seed), run \(run)", Set<Int>())
            text += mac.givesNumbers ? "" : ", without numbers"
            let count = Int.random(in: 1...4, using: &random)
            for index in 0..<count {
                let kind = [AppWindow.Kind.ordinary, .ordinary, .other, .fullscreen, .minimized].randomElement(using: &random) ?? .ordinary
                let place = Int.random(in: 0..<4, using: &random)
                let isReported = Int.random(in: 0..<4, using: &random) > 0
                let layer = isReported && kind != .fullscreen ? [0, 0, 3, 8].randomElement(using: &random) ?? 0 : 0
                let owner = areAlone ? owners[index] : Bool.random(using: &random) ? notes : safari
                var frame = [inView, lost, lost, farAway][place]
                // Only the size of an ordinary one does not matter.
                let isSmall = isReported && kind == .ordinary && Int.random(in: 0..<4, using: &random) == 0
                if isSmall { frame.size = CGSize(width: 38, height: 300) }
                let isApart = isReported && [.ordinary, .other].contains(kind) && Int.random(in: 0..<3, using: &random) == 0
                // macOS can list it beyond every display, although its application has it in reach.
                let isFarApart = isApart && place == 0 && Bool.random(using: &random)
                let isOffScreen = place == 3 || isFarApart
                let id = mac.add(owner, frame, kind: kind, reported: isReported, offScreen: isOffScreen ? .outsideEveryDisplay : nil, layer: layer)
                if isApart { mac.change(id) { $0.listedAside = CGVector(dx: isFarApart ? 6000 : -900, dy: 0) } }
                if place == 0, !isApart { good.insert(id) }
                text += ", \(owner.name) \(kind) at \(frame.minX)\(isApart ? " and \(isFarApart ? "far away" : "elsewhere")" : "")"
                    + "\(isSmall ? " small" : "") layer \(layer) \(isReported ? "" : "not ")reported"
            }
            var changes: [Step] = []
            for _ in 0..<Int.random(in: 0...2, using: &random) {
                let change = Change.allCases.randomElement(using: &random) ?? .closes
                let next = (step: Int.random(in: 1...30, using: &random), window: Int.random(in: 0..<count, using: &random), change: change)
                changes.append(next)
                if change.isBad { good.remove(next.window) }
                text += ", \(next.window) \(change) at step \(next.step)"
            }
            // At the limit, only macOS has it in reach. If it does not say where the window is, the place of the application has to do.
            for next in changes where next.change == .isOffByOne {
                let others = changes.filter { $0.window == next.window }.map(\.change)
                if others.contains(.isRefused) || others.contains(.goesToAnotherSpace) { good.remove(next.window) }
            }
            mac.atEachStep { [changes] mac, step in
                for change in changes where change.step == step { mac.change(change.window, change.change.apply) }
            }
            let arguments = Bool.random(using: &random) ? [] : ["--dry-run"]
            let report = try gather(arguments, on: mac)
            let windows = mac.windows
            let judged = windows.filter { window in isJudged(window, changes.filter { $0.window == window.id }, on: mac) }
            let missed = judged.filter { isMissed($0, on: mac) }
            if !missed.isEmpty { #expect(report.status != 0, "\(text) \(arguments): \(report.text)") }
            // Each one counts, because the message about one window could hide that another one was missed. Without numbers, two can be mixed up.
            for (pid, missed) in Dictionary(grouping: missed, by: \.pid) where !report.text.contains("ERR: 1015") && !report.text.contains("ERR: 1009") {
                guard let owner = mac.applications.first(where: { $0.pid == pid }) else { continue }
                #expect(mentions(of: owner, in: report) >= (mac.givesNumbers ? missed.count : 1), "\(missed.map(\.id)) missing, \(text) \(arguments): \(report.text)")
            }
            // And nothing is said about a window that is right, or right again, unless something was not settled.
            for window in judged where areAlone && !report.text.contains("ERR: 1015") && isRight(window, changes.filter({ $0.window == window.id }), on: mac) {
                #expect(mentions(of: owners[window.id], in: report) == 0, "\(window.id) is right, \(text) \(arguments): \(report.text)")
            }
            // All were right from the start, and somebody only used them meanwhile. Without numbers, two can be mixed up then.
            let isUsed = changes.allSatisfy { [.closes, .isMinimized, .isMoved, .isRestored, .goesToAnotherSpace, .comesBack].contains($0.change) }
            if good.count == count, isUsed, mac.givesNumbers || changes.isEmpty {
                #expect(report.status == 0, "\(text) \(arguments): \(report.text)")
            }
            for request in mac.requests {
                if case .position(let id, _) = request { #expect(!good.contains(id), "\(text) \(arguments): \(report.text)") }
            }
        }
    }

    /// One window, and another one that somebody drags at the first of the last two looks. That is no reason for a message, so each one
    /// is about the first window, which can change at any step, also between the two looks.
    @Test(arguments: seeds) func judgesAWindowAlone(seed: Int) throws {
        var random = SameNumbers(state: UInt64(seed) &+ 2_000_000)
        for run in 1...2000 {
            let mac = FakeMac(givesNumbers: Int.random(in: 0..<4, using: &random) > 0)
            let kind = [AppWindow.Kind.ordinary, .ordinary, .other, .fullscreen, .minimized].randomElement(using: &random) ?? .ordinary
            let place = [inView, inView, lost, farAway].randomElement(using: &random) ?? inView
            let layer = kind == .fullscreen ? 0 : [0, 3, 8].randomElement(using: &random) ?? 0
            let isApart = place == inView && Int.random(in: 0..<4, using: &random) == 0
            let isOnAnotherSpace = Int.random(in: 0..<4, using: &random) == 0
            mac.add(notes, place, kind: kind, offScreen: isOnAnotherSpace ? .otherSpace : place == farAway ? .outsideEveryDisplay : nil, layer: layer)
            if isApart { mac.change(0) { $0.listedAside = CGVector(dx: -900, dy: 0) } }
            let dragged = mac.add(safari, elsewhere)
            // Until it was looked at once.
            mac.beforeLastList {
                $0.change(dragged) { ($0.listedAside, $0.movesOn) = $0.looksAgain == 0 ? (CGVector(dx: 40, dy: 0), CGVector(dx: 1, dy: 0)) : (.zero, .zero) }
            }
            var text = "seed \(seed), run \(run)\(mac.givesNumbers ? "" : ", without numbers"), \(kind) at \(place.minX)\(isApart ? " and elsewhere" : "")"
                + "\(isOnAnotherSpace ? " on another Space" : "") layer \(layer)"
            var changes: [Step] = []
            for _ in 0..<Int.random(in: 1...2, using: &random) {
                let next = (step: Int.random(in: 1...40, using: &random), window: 0, change: Change.allCases.randomElement(using: &random) ?? .closes)
                changes.append(next)
                text += ", \(next.change) at step \(next.step)"
            }
            mac.atEachStep { [changes] mac, step in for change in changes where change.step == step { mac.change(0, change.change.apply) } }
            let arguments = Bool.random(using: &random) ? [] : ["--dry-run"]
            let report = try gather(arguments, on: mac)
            guard let window = mac.windows.first, isJudged(window, changes, on: mac) else { continue }
            text += " \(arguments), lists at \(mac.firstOfTheLastListsAt) and \(mac.lastListAt), read at \(window.lookedAt): \(report.text)"
            if isMissed(window, on: mac) { #expect(report.status != 0, "\(text)") }
            if isRight(window, changes, on: mac), !report.text.contains("ERR: 1015") { #expect(mentions(of: notes, in: report) == 0, "\(text)") }
        }
    }

    /// Only windows in reach, and what people do with them during a run. None may be moved. Only one that comes back between the last two
    /// looks, and that somebody moves just when it is read for the first time, can seem to have two places.
    @Test(arguments: seeds) func movesNoGoodWindowThatIsUsed(seed: Int) throws {
        var random = SameNumbers(state: UInt64(seed) &+ 1_000_000)
        for run in 1...2000 {
            let mac = FakeMac()
            var text = "seed \(seed), run \(run)"
            let count = Int.random(in: 1...4, using: &random)
            for index in 0..<count {
                let kind = [AppWindow.Kind.ordinary, .ordinary, .other, .minimized, .fullscreen].randomElement(using: &random) ?? .ordinary
                let frame = kind == .fullscreen ? right.frame : rect(CGFloat(100 + 300 * index), 200, 700, 500)
                let layer = kind == .other ? [0, 3, 8].randomElement(using: &random) ?? 0 : 0
                mac.add(Bool.random(using: &random) ? notes : safari, frame, kind: kind, layer: layer)
                text += ", \(kind)"
            }
            var changes: [(step: Int, window: Int, name: String, change: @Sendable (FakeMac) -> Void)] = []
            for _ in 0..<Int.random(in: 1...3, using: &random) {
                let (step, window) = (Int.random(in: 1...30, using: &random), Int.random(in: 0..<count, using: &random))
                let owner = mac.windows[window].pid == notes.pid ? notes : safari
                let uses: [(name: String, change: @Sendable (FakeMac) -> Void)] = [
                    ("closes", { $0.change(window) { $0.isClosed = true } }), ("is minimized", { $0.change(window) { $0.kind = .minimized } }),
                    ("is restored", { $0.change(window) { if $0.kind == .minimized { $0.kind = .ordinary } } }),
                    ("is moved", { $0.change(window) { $0.frame.origin = CGPoint(x: 900, y: 700) } }),
                    ("goes to another Space", { $0.change(window) { ($0.isListed, $0.offScreen) = (false, .otherSpace) } }),
                    ("comes back", { $0.change(window) { if $0.offScreen == .otherSpace { ($0.isListed, $0.offScreen) = (true, nil) } } }),
                    ("is fullscreen", { $0.change(window) { ($0.kind, $0.frame) = (.fullscreen, right.frame) } }),
                    ("is hidden", { $0.hide(owner) }), ("is shown", { $0.show(owner) }), ("quits", { $0.quit(owner) }),
                ]
                guard let use = uses.randomElement(using: &random) else { continue }
                changes.append((step, window, use.name, use.change))
                text += ", \(window) \(use.name) at step \(step)"
            }
            mac.atEachStep { [changes] mac, step in for change in changes where change.step == step { change.change(mac) } }
            let arguments = Bool.random(using: &random) ? [] : ["--dry-run"]
            let report = try gather(arguments, on: mac)
            let isReadWhileItMoves = changes.contains { back in
                ["is restored", "comes back", "is shown"].contains(back.name) && back.step > mac.firstOfTheLastListsAt
                    && changes.contains { ["is moved", "is fullscreen"].contains($0.name) && $0.window == back.window && $0.step >= mac.lastListAt }
            }
            let isSilent = report.status == 0 || isReadWhileItMoves && report.text.hasPrefix("Some windows could not be checked.")
            #expect(mac.requests.isEmpty && isSilent, "\(text) \(arguments): \(report.text)")
        }
    }
}
