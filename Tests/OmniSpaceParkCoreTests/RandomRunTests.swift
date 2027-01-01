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

    /// Nothing that is out of reach may be missed in silence, and nothing that is in reach may be moved. A window that was changed itself
    /// is judged for the first only if that was before the last list.
    @Test(arguments: seeds) func missesNothingInSilenceAndMovesNoGoodWindow(seed: Int) throws {
        var random = SameNumbers(state: UInt64(seed))
        for run in 1...2000 {
            // If each window has its own application, the report must name that, or say that something was not checked. Otherwise the
            // message about one window could hide that another one was missed.
            let owners = (1...4).map { app($0, "App\($0)") }
            let areAlone = Bool.random(using: &random)
            let mac = FakeMac(applications: areAlone ? owners : [notes, safari], givesNumbers: .random(using: &random))
            var (text, good, changed) = ("seed \(seed), run \(run)", Set<Int>(), Set<Int>())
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
            var changes: [(step: Int, window: Int, change: Change)] = []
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
            for window in Set(changes.map(\.window)) {
                let own = changes.filter { $0.window == window }
                // Its application is wrong if it calls it closed, and the window is still there.
                let isJudged = own.allSatisfy { $0.change == .isClosedForApplication } || own.allSatisfy { $0.step < mac.secondListAt }
                if !isJudged { changed.insert(window) }
            }
            let missed = mac.windows.filter { window in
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
            }.map(\.id).filter { !changed.contains($0) }
            if !missed.isEmpty { #expect(report.status != 0, "\(text) \(arguments): \(report.text)") }
            if areAlone, !report.text.contains("ERR: 1015"), !report.text.contains("ERR: 1009") {
                for window in missed { #expect(report.text.contains(owners[window].name), "\(window) is missing, \(text) \(arguments): \(report.text)") }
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

    /// Only windows in reach, and what people do with them during a run. None may be moved.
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
            var changes: [(step: Int, change: @Sendable (FakeMac) -> Void)] = []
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
                changes.append((step, use.change))
                text += ", \(window) \(use.name) at step \(step)"
            }
            mac.atEachStep { [changes] mac, step in for change in changes where change.step == step { change.change(mac) } }
            let arguments = Bool.random(using: &random) ? [] : ["--dry-run"]
            let report = try gather(arguments, on: mac)
            #expect(mac.requests.isEmpty && report.status == 0, "\(text) \(arguments): \(report.text)")
        }
    }
}
