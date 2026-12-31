import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// An application that is slow with every answer gets more time as long as it answers.
@Suite struct SlowApplicationTests {
    /// Every limit is a fifth of the usual one, and so is each answer.
    private static let scale = 5
    private var limits: Limits {
        var limits = Limits(Settings())
        for limit in [
            \Limits.request, \.reading, \.moving, \.whole, \.secondLook, \.settle, \.lastLook, \.missionControl, \.extraTime, \.watchdog,
        ] { limits[keyPath: limit] /= Self.scale }
        return limits
    }

    private func add(_ count: Int, to mac: FakeMac) {
        for index in 0..<count { mac.add(notes, lost.offsetBy(dx: 0, dy: CGFloat(index * 10))) }
    }

    private func slowMac(_ count: Int = 90, _ behaviors: [Int32: FakeMac.Behavior] = [:], milliseconds: Double) -> FakeMac {
        let mac = FakeMac(behaviors: behaviors)
        mac.slowDown(by: milliseconds / 1000 / Double(Self.scale)) { $0 == notes.pid }
        add(count, to: mac)
        return mac
    }

    private func movedOnes(_ mac: FakeMac) -> Int { mac.frames.count { mainArea.contains($0) } }

    /// No window may be asked to move once the result is known.
    private func expectNoLateRequest(_ mac: FakeMac) {
        let count = mac.requests.count
        Thread.sleep(forTimeInterval: 0.3)
        #expect(mac.requests.count == count)
    }

    // MARK: Reading

    /// 90 windows cannot be read in the usual time.
    private func slowToRead(extraTime: Duration) -> (mac: FakeMac, limits: Limits) {
        var limits = limits
        (limits.reading, limits.extraTime) = (.milliseconds(400), extraTime)
        return (slowMac(milliseconds: 50), limits)
    }

    @Test(arguments: [["--dry-run"]]) func windowsAreReadOnAsLongAsItAnswers(arguments: [String]) throws {
        let (mac, limits) = slowToRead(extraTime: .seconds(20))
        let report = try gather(arguments, on: mac, limits: limits)
        #expect(report.lines.contains("  Notes: 90") && !report.text.contains("ERR"), "\(report.text)")
    }

    /// Those that were read are moved. The others are not called unknown to their application.
    @Test func whatWasReadInTimeIsMoved() throws {
        let (mac, limits) = slowToRead(extraTime: .milliseconds(100))
        let report = try gather(on: mac, limits: limits)
        let moved = movedOnes(mac)
        #expect(moved > 5 && moved < 90 && report.status == 1)
        #expect(report.lines.first == "Moved \(moved) windows to the main display:", "\(report.text)")
        #expect(report.lines.contains("One application did not answer (Notes). ERR: 1009") && !report.text.contains("ERR: 1011"), "\(report.text)")
        expectNoLateRequest(mac)
    }

    /// There was no time to ask for the numbers. Another window is where the application reports this one.
    @Test func withoutTimeForTheNumbersAHiddenWindowIsNoSuccess() throws {
        let mac = FakeMac(applications: [notes], numberTakes: 0.5)
        mac.add(notes, inView)
        mac.change(mac.add(notes, CGRect(origin: inView.origin, size: CGSize(width: 905, height: 700)))) { $0.listedAside = CGVector(dx: -2000, dy: 0) }
        var limits = limits
        limits.reading = .milliseconds(200)
        let report = try gather(on: mac, limits: limits)
        #expect(report.lines.last == "Some windows could not be checked. Run the command again. ERR: 1015" && report.status == 1, "\(report.text)")
    }
}
