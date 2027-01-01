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

        func apply(to window: inout FakeMac.Window) {
            switch self {
            case .closes: window.isClosed = true
            case .isMinimized: window.kind = .minimized
            case .isFullscreen: window.kind = .fullscreen
            case .isMoved: window.frame.origin = elsewhere.origin
            case .isClosedForApplication: window.isClosedForApplication = true
            case .comesApart: window.listedAside = CGVector(dx: -900, dy: 0)
            case .isLost: window.frame.origin = lost.origin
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
    /// is judged for the first only if it came apart or went out of reach by that, and before the last list.
    @Test(arguments: seeds) func missesNothingInSilenceAndMovesNoGoodWindow(seed: Int) throws {
        var random = SameNumbers(state: UInt64(seed))
        for run in 1...2000 {
            let mac = FakeMac(applications: [notes, safari], givesNumbers: .random(using: &random))
            var (text, good, changed) = ("seed \(seed), run \(run)", Set<Int>(), Set<Int>())
            text += mac.givesNumbers ? "" : ", without numbers"
            let count = Int.random(in: 1...4, using: &random)
            for _ in 0..<count {
                let kind = [AppWindow.Kind.ordinary, .ordinary, .other, .fullscreen, .minimized].randomElement(using: &random) ?? .ordinary
                let place = Int.random(in: 0..<4, using: &random)
                let isReported = Int.random(in: 0..<4, using: &random) > 0
                let layer = isReported && kind != .fullscreen ? [0, 0, 3, 8].randomElement(using: &random) ?? 0 : 0
                let owner = Bool.random(using: &random) ? notes : safari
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
                if [.comesApart, .isLost, .isRestoredApart].contains(change) { good.remove(next.window) }
                text += ", \(next.window) \(change) at step \(next.step)"
            }
            mac.atEachStep { [changes] mac, step in
                for change in changes where change.step == step { mac.change(change.window, change.change.apply) }
            }
            let arguments = Bool.random(using: &random) ? [] : ["--dry-run"]
            let report = try gather(arguments, on: mac)
            for window in Set(changes.map(\.window)) {
                let own = changes.filter { $0.window == window }
                // Its application is wrong if it calls it closed, and the window is still there.
                let isJudged = own.allSatisfy { $0.change == .isClosedForApplication }
                    || own.count == 1 && own[0].step < mac.secondListAt && [.comesApart, .isLost, .isRestored, .isRestoredApart].contains(own[0].change)
                if !isJudged { changed.insert(window) }
            }
            let missed = mac.windows.filter { window in
                guard !window.isClosed, window.kind != .minimized else { return false }
                let isOrdinary = window.kind != .other
                // Only macOS says where it is.
                guard window.isReported, !window.isClosedForApplication else { return mac.displays.lose(window.listed, isOrdinary: isOrdinary) }
                if mac.displays.lose(window.frame, isOrdinary: isOrdinary) { return true }
                // Without numbers, another window of the same size can be at its place: one that is not reported, or a fullscreen one.
                let isHidden = !mac.givesNumbers && mac.windows.contains {
                    $0.id != window.id && (!$0.isReported || $0.kind == .fullscreen) && $0.pid == window.pid && $0.frame.size == window.frame.size
                }
                return window.listedAside != .zero && window.kind != .fullscreen && !isHidden
            }.map(\.id)
            if !changed.isSuperset(of: missed) { #expect(report.status != 0, "\(text) \(arguments): \(report.text)") }
            // All were right from the start, and somebody only used them meanwhile. Without numbers, two can be mixed up then.
            let isUsed = changes.allSatisfy { [.closes, .isMinimized, .isMoved, .isRestored].contains($0.change) }
            if good.count == count, isUsed, mac.givesNumbers || changes.isEmpty {
                #expect(report.status == 0, "\(text) \(arguments): \(report.text)")
            }
            for request in mac.requests {
                if case .position(let id, _) = request { #expect(!good.contains(id), "\(text) \(arguments): \(report.text)") }
            }
        }
    }
}
