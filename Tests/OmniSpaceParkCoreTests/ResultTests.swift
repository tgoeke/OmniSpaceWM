import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// The exit status and the stream of every kind of result. Other programs use them, so they stay the same if a text
/// changes. All of them are as in commit d05cd6abb.
@MainActor
@Suite struct ResultTests {
    private typealias Change = @MainActor (FakeParkingMac) -> Void

    private let notesPlace = rect(-2000, 0, 800, 600)

    private func deskWithNotes() -> FakeParkingMac {
        let mac = FakeParkingMac()
        mac.add(1, notes, notesPlace)
        return mac
    }

    /// "1 out" is status 1 and the normal output.
    private func result(_ report: ParkingReport) -> String { "\(report.status) \(report.isRefusal ? "err" : "out")" }

    private func hide(_ change: Change) throws -> ParkingReport {
        let mac = deskWithNotes()
        change(mac)
        return try #require(ParkingTest(.apps(nil, putBack: false), on: mac, settings: Settings())).run()
    }

    private func restore(_ change: Change) throws -> ParkingReport {
        let first = deskWithNotes()
        var crashed: FakeParkingMac?
        first.at(.seconds(10)) { [first] in crashed = first.afterCrash() }
        _ = try #require(ParkingTest(.apps(nil, putBack: false), on: first, settings: Settings())).run()
        let mac = try #require(crashed)
        change(mac)
        return ParkingRestore(on: mac, settings: SettingsFile(path: "/no/such/file")).run()
    }

    @Test func tests() throws {
        let gone = FakeParkingMac.parkingID
        let cases: [(String, String, Change)] = [
            ("2101", "0 out", { _ in }),
            // Refused
            ("2001", "2 err", { $0.saved = Data("{}".utf8) }), ("2002", "2 err", { $0.lockResult = .busy }),
            ("2004", "2 err", { $0.applications.append(app(8, "OmniWM", id: "com.barut.OmniWM")) }),
            ("1001", "2 err", { $0.isTrusted = false }), ("2006", "2 err", { $0.gatherWindows = nil }),
            ("2008", "2 err", { $0.canNumberWindows = false }), ("2017", "2 err", { $0.windowsByNumber[1]?.kind = .other }),
            ("1003", "2 err", { $0.displays = [] }),
            // Stopped, with everything back
            ("2104", "2 out", { mac in mac.onMove = { [mac] _ in mac.stopWasRequested = true } }),
            ("2021", "2 out", { $0.savesLeft = 0 }), ("2021", "2 out", { $0.macStart = nil }),
            ("2030", "2 out", { $0.createdDisplay = nil }),
            ("2033", "2 out", { $0.placing = { _, _ in [gone: CGPoint(x: 5052, y: 849)] } }),
            // Something is not as before
            ("2047", "1 out", { $0.removes = false }),
            ("2075", "1 out", { mac in
                mac.windowsByNumber[1]?.frame = rect(3280, 200, 160, 600)
                mac.removes = false
                mac.onRemove = { [mac] in
                    mac.after(ParkingLimits(Settings()).leaving + .milliseconds(500)) { mac.displays.removeAll { $0.id == gone } }
                }
            }),
            ("2046", "1 out", { mac in
                mac.removes = false
                mac.onRemove = { [mac] in mac.cannotListDisplays = true }
            }),
            ("2048", "1 out", { mac in
                mac.onMove = { [mac] _ in mac.frozenUntil[notes.pid] = .seconds(100_000) }
            }),
            ("2053", "1 out", { mac in mac.onMove = { [mac] in mac.windowsByNumber[$0] = nil } }),
            ("2063", "1 out", { $0.canDelete = false }),
        ]
        for (code, expected, change) in cases {
            let report = try hide(change)
            #expect(result(report) == expected && report.text.contains(": \(code)"), "\(code): \(result(report)), \(report.logText)")
        }
    }

    @Test func restores() throws {
        let cases: [(String, String, Change)] = [
            ("2102", "0 out", { _ in }), ("2103", "0 out", { $0.saved = nil }),
            ("2002", "2 err", { $0.lockResult = .busy }), ("1001", "2 err", { $0.isTrusted = false }),
            ("2004", "2 err", { $0.applications.append(app(8, "OmniWM", id: "com.barut.OmniWM")) }),
            ("2020", "2 err", { $0.macStart = nil }), ("2068", "2 err", { $0.saved = Data("{}".utf8) }),
            ("2069", "2 err", { $0.macStart = FakeParkingMac.nextStart }),
            ("2049", "1 out", { $0.ignoresMoves = [1] }), ("2050", "1 out", { $0.windowsByNumber[1]?.kind = .minimized }),
            ("2051", "1 out", { $0.windowsByNumber[1]?.isReported = false }), ("2063", "1 out", { $0.canDelete = false }),
            ("2061", "1 out", { mac in
                mac.onMove = { [mac] _ in mac.applications.append(app(8, "OmniWM", id: "com.barut.OmniWM")) }
            }),
        ]
        for (code, expected, change) in cases {
            let report = try restore(change)
            #expect(result(report) == expected && report.text.contains(": \(code)"), "\(code): \(result(report)), \(report.logText)")
        }
    }

    @Test func plansAndSettings() throws {
        let mac = FakeParkingMac()
        #expect(result(ParkingReport.plan(on: mac)) == "0 out")
        mac.displays = []
        #expect(result(ParkingReport.plan(on: mac)) == "2 err")
        let folder = FileManager.default.temporaryDirectory.appending(path: "ospark-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let bad = folder.appending(path: "settings.json")
        try Data("{".utf8).write(to: bad)
        for (path, expected) in [("/no/such/file", ["0 out", nil, nil]), (bad.path, ["2 err", "2 err", nil])] {
            let file = SettingsFile(path: path)
            #expect([.settings, .own(putBack: false), .restore].map { ParkingReport.withoutMac($0, settings: file).map(result) } == expected)
        }
    }

    /// Lines and details that are added later change neither.
    @Test func whatIsAddedKeepsTheStream() {
        let stopped = ParkingReport(ParkingResults(
            stop: .requested, windows: [], areOwnWindows: true, appTrial: nil, start: [], end: [], isEndKnown: true, notCompared: [],
            shifts: [], removal: .inTime, parking: nil, sleepNotes: [], savedNote: nil, changedSettings: [], ended: .zero))
        #expect(result(stopped) == "2 out" && result(stopped.adding(["…"], details: ["…"])) == "2 out")
        #expect(result(ParkingReport.refused(["…"]).adding(details: ["…"], status: 1)) == "1 err")
    }
}
