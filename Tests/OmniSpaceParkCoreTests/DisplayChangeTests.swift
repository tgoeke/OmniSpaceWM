import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// Changes of the displays that macOS does not announce.
@Suite struct DisplayChangeTests {
    private let displaysChanged = "The displays may have changed. Run the command again. ERR: 1005"

    private var limits: Limits {
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook, limits.displayLook) = (.zero, .zero, .milliseconds(10))
        return limits
    }

    /// It is over before the run asks for the displays the next time.
    @Test(arguments: [[], ["--dry-run"], ["--all"]]) func aShortChangeIsSeen(arguments: [String]) throws {
        let mac = FakeMac(listTakes: 0.6)
        mac.add(notes, elsewhere)
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: 0.1)
            mac.changeDisplays()
            Thread.sleep(forTimeInterval: 0.15)
            mac.restoreDisplays()
        }
        #expect(try gather(arguments, on: mac, limits: limits).lines == [displaysChanged])
    }

    /// It is over before macOS says whether Mission Control is open.
    @Test(arguments: [true, false]) func aShortChangeDuringTheFirstQuestionIsSeen(isTrusted: Bool) throws {
        let mac = FakeMac(isTrusted: isTrusted)
        mac.add(notes, lost)
        mac.afterMissionControlRead { mac, read in
            guard read == 1 else { return }
            mac.changeDisplays()
            Thread.sleep(forTimeInterval: 0.3)
            mac.restoreDisplays()
        }
        let report = try gather(on: mac, limits: limits)
        #expect(isTrusted ? report.lines == [displaysChanged] : !report.text.contains("Notes"), "\(report.text)")
        #expect(mac.requests.isEmpty)
    }

    /// The list for the message would have old places.
    @Test func aShortChangeIsSeenWithoutThePermission() throws {
        let mac = FakeMac(isTrusted: false, listTakes: 0.6)
        mac.add(notes, lost)
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: 0.1)
            mac.changeDisplays()
            Thread.sleep(forTimeInterval: 0.15)
            mac.restoreDisplays()
        }
        let report = try gather(on: mac, limits: limits)
        #expect(report.text.contains("ERR: 1001") && !report.text.contains("Notes"), "\(report.text)")
    }

    @Test func nobodyLooksAfterTheRun() throws {
        let mac = FakeMac(listTakes: 0.1)
        mac.add(notes, lost)
        _ = try gather(on: mac, limits: limits)
        // The last look can still be on its way.
        Thread.sleep(forTimeInterval: 0.1)
        let looks = mac.displayLooks
        Thread.sleep(forTimeInterval: 0.2)
        #expect(looks > 5 && mac.displayLooks == looks)
    }

    @Test func aLookWithoutAnAnswerHoldsUpNothing() throws {
        let mac = FakeMac(listTakes: 0.1)
        defer { mac.thaw() }
        mac.add(notes, lost)
        mac.hangAtFirstDisplayLook()
        #expect(try gather(on: mac, limits: limits).lines == ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"])
    }
}
