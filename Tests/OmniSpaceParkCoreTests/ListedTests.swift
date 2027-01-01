import CoreGraphics
import Testing

@testable import OmniSpaceParkCore

/// One answer of macOS is made of the list of the screen and one or two lists of all windows.
@Suite struct ListedTests {
    /// `changes`: for the first window, by the number of the list of all windows.
    private func list(_ changes: [Int: @Sendable (inout FakeMac.Window) -> Void]) throws -> Listed {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.add(safari, elsewhere)
        mac.duringOffScreenList { mac in if let change = changes[mac.offScreenReads + 1] { mac.change(0, change) } }
        return try #require(mac.list(until: .now + .seconds(5)).listed)
    }

    @Test func theNewestAnswerDecides() throws {
        let moved = try list([1: { $0.frame = lost }])
        #expect(moved.windows.map(\.frame) == [lost, elsewhere] && moved.isComplete)
        for change in [{ $0.isClosed = true }, { ($0.isListed, $0.offScreen) = (false, .otherSpace) }] as [@Sendable (inout FakeMac.Window) -> Void] {
            let left = try list([1: change])
            #expect(left.windows.map(\.number) == [1001] && left.isComplete && left.listing(of: 1000) == .notInView)
        }
    }

    /// It counts as open only at the place where it was open before.
    @Test func aRefusalCountsOnlyForTheSamePlace() throws {
        let same = try list([1: { ($0.isListed, $0.offScreen) = (false, .refused) }])
        #expect(same.listing(of: 1000) == .at(inView) && same.isComplete && same.doubtful.isEmpty)
        let gone = try list([1: { ($0.isListed, $0.offScreen, $0.frame) = (false, .refused, lost) }])
        #expect(gone.windows.map(\.number) == [1001] && gone.refused == [1000] && gone.listing(of: 1000) == .notKnown)
        // One in reach does not matter as much, but nobody knows whether it is open.
        let inReach = try list([1: { ($0.isListed, $0.offScreen, $0.frame) = (false, .refused, elsewhere) }])
        #expect(inReach.isComplete && inReach.doubtful.map(\.number) == [1000])
    }

    /// It was refused at the first one.
    @Test func theSecondQuestionCountsMore() throws {
        let refused: @Sendable (inout FakeMac.Window) -> Void = { ($0.isListed, $0.offScreen, $0.frame) = (false, .refused, lost) }
        let back = try list([1: refused, 2: { ($0.isListed, $0.offScreen, $0.frame) = (true, nil, elsewhere) }])
        #expect(back.listing(of: 1000) == .at(elsewhere) && back.isComplete)
        let closed = try list([1: refused, 2: { $0.offScreen = nil }])
        #expect(closed.listing(of: 1000) == .notInView && closed.isComplete)
    }
}
