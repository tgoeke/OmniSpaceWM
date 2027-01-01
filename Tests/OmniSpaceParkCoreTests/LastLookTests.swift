import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

private let bothRuns = [[], ["--dry-run"]]
private let nothingLost = "No windows out of reach on the visible Spaces. MSG: 1101"
private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
private let farAway = rect(9000, 0, 800, 600)
private let farAside = CGVector(dx: 9000, dy: 0)

/// What comes apart or goes out of reach only late, or is easy to overlook.
@Suite struct LastLookTests {
    // MARK: Mission Control

    /// The window can be back already, so its application is not to be allowed for that.
    @Test func missionControlBetweenTheLastTwoListsNamesNoApplicationToAllow() throws {
        let mac = FakeMac(behaviors: [2: .forbidden])
        mac.add(safari, lost)
        let reads = Shared(0)
        mac.duringOffScreenList { mac in
            let read = reads.value.withLock { $0 += 1; return $0 }
            if read == 2 { mac.set(.open) }
        }
        let report = try gather(on: mac, isAtTerminal: true)
        #expect(!report.text.contains("ERR: 1001") && report.text.contains("1010") && report.lines.contains(notChecked) && mac.openings == 0, "\(report.text)")
    }
}
