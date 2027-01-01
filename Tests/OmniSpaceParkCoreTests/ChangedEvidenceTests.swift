import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

private let bothRuns = [[], ["--dry-run"]]
private let nothingLost = "No windows out of reach on the visible Spaces. MSG: 1101"
private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
private let movedOne = ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]
private let new = app(77, "New")

/// What was known about a window from an older answer no longer counts once a newer one says something else.
@Suite struct ChangedEvidenceTests {
    /// Changes the windows between the last two looks, and maybe before. Somebody drags another window, which is the reason for the second look.
    private func changeBetweenTheLooks(
        of mac: FakeMac, before: @escaping @Sendable (FakeMac) -> Void = { _ in }, _ change: @escaping @Sendable (FakeMac) -> Void
    ) {
        let other = mac.add(safari, elsewhere)
        mac.beforeLastList { mac in
            let isFirst = mac.listReads == 1
            mac.change(other) { ($0.listedAside, $0.movesOn) = isFirst ? (CGVector(dx: 40, dy: 0), CGVector(dx: 1, dy: 0)) : (.zero, .zero) }
            if isFirst { before(mac) } else { change(mac) }
        }
    }

    // MARK: Before a request

    /// Its application has it far out of reach. macOS has it in reach again after a small step, by 103 instead of 95 points.
    @Test func aSmallStepIntoReachCounts() throws {
        for aside in [0.1, 0] {
            let mac = FakeMac(applications: [notes], lookTakes: aside)
            mac.change(mac.add(notes, rect(6000, 200, 800, 600))) { $0.listedAside = CGVector(dx: 4957 - 6000, dy: 0) }
            // In the list for the move, or in the answer about Mission Control after it.
            mac.atEachStep { mac, _ in mac.change(0) { if $0.looksAgain == (aside > 0 ? 3 : 2) { $0.listedAside.dx = 4949 - 6000 } } }
            var limits = Limits(Settings())
            (limits.settle, limits.secondLook, limits.missionControl) = (.zero, .zero, .milliseconds(20))
            let report = try gather(on: mac, limits: limits)
            #expect(mac.requests.isEmpty && report.status == 1, "\(report.text)")
        }
    }

    /// Its application puts it back two points beside its old place, which is enough to reach it.
    @Test func aWindowThatIsPutBackIntoReachIsNotCorrected() throws {
        let mac = FakeMac()
        mac.add(notes, rect(4953, 200, 800, 600))
        mac.afterFirstMove { $0.change(0) { $0.frame.origin = CGPoint(x: 4951, y: 200) } }
        let report = try gather(on: mac)
        #expect(mac.requests.count == 1, "\(report.text)")
    }

    /// The application is slow after the answer that Mission Control was closed, and somebody opens it then. Its window got smaller at the
    /// move, so its size and place are to be corrected.
    @Test(arguments: [false, true]) func noCorrectionWhileMissionControlIsOpen(isAfterTheSize: Bool) throws {
        let mac = FakeMac(behaviors: [1: .shrinksWhenMoved])
        mac.add(notes, lost)
        mac.afterMissionControlRead { mac, _ in
            guard mac.requests.count == 1 else { return }
            mac.slowDown(by: 0.35)
            if !isAfterTheSize { mac.set(.open) }
        }
        mac.atEachStep { mac, _ in if isAfterTheSize, mac.requests.count == 1, mac.windows[0].looks == 2 { mac.set(.closed) } }
        mac.afterSizeChange { if isAfterTheSize { $0.set(.open) } }
        let report = try gather(on: mac)
        #expect(mac.requestsWhileOpen.isEmpty && mac.requests.count == (isAfterTheSize ? 2 : 1), "\(report.text)")
        #expect(report.lines.contains(notChecked) && report.status == 1, "\(report.text)")
    }
}
