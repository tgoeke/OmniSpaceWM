import CoreGraphics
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

/// Invented windows, with up to two changes at any step of a run.
@Suite struct RandomRunTests {
    private enum Change: CaseIterable, Sendable {
        case closes, isMinimized, isFullscreen, isMoved, isClosedForApplication

        func apply(to window: inout FakeMac.Window) {
            switch self {
            case .closes: window.isClosed = true
            case .isMinimized: window.kind = .minimized
            case .isFullscreen: window.kind = .fullscreen
            case .isMoved: window.frame = elsewhere
            case .isClosedForApplication: window.isClosedForApplication = true
            }
        }
    }

    /// Nothing that is out of reach may be missed in silence, and nothing that is in reach may be moved. Only a window that was
    /// changed itself is not judged for the first.
    @Test(arguments: 1...10) func missesNothingInSilenceAndMovesNoGoodWindow(seed: Int) throws {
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
                let frame = [inView, lost, lost, rect(9000, 0, 800, 600)][place]
                let id = mac.add(owner, frame, kind: kind, reported: isReported, offScreen: place == 3 ? .outsideEveryDisplay : nil, layer: layer)
                // Both places are in reach, but the window can be invisible. Without numbers, another window at its place can hide that.
                let isApart = place == 0 && isReported && mac.givesNumbers && [.ordinary, .other].contains(kind) && Int.random(in: 0..<3, using: &random) == 0
                if isApart { mac.change(id) { $0.listedAside = CGVector(dx: -900, dy: 0) } }
                if place == 0, !isApart { good.insert(id) }
                text += ", \(owner.name) \(kind) at \(frame.minX)\(isApart ? " and elsewhere" : "") layer \(layer) \(isReported ? "" : "not ")reported"
            }
            var changes: [(step: Int, window: Int, change: Change)] = []
            for _ in 0..<Int.random(in: 0...2, using: &random) {
                let change = Change.allCases.randomElement(using: &random) ?? .closes
                let next = (step: Int.random(in: 1...30, using: &random), window: Int.random(in: 0..<count, using: &random), change: change)
                changes.append(next)
                // Its application is wrong then, and the window is still there.
                if change != .isClosedForApplication { changed.insert(next.window) }
                text += ", \(next.window) \(change) at step \(next.step)"
            }
            mac.atEachStep { [changes] mac, step in
                for change in changes where change.step == step { mac.change(change.window, change.change.apply) }
            }
            let arguments = Bool.random(using: &random) ? [] : ["--dry-run"]
            let report = try gather(arguments, on: mac)
            // If its application calls it closed, macOS gives the only place.
            let apart = mac.apartOnes.filter { id in !changes.contains { $0.window == id } }
            if !changed.isSuperset(of: mac.lostOnes + apart) { #expect(report.status != 0, "\(text) \(arguments): \(report.text)") }
            for request in mac.requests {
                if case .position(let id, _) = request { #expect(!good.contains(id), "\(text) \(arguments): \(report.text)") }
            }
        }
    }
}
