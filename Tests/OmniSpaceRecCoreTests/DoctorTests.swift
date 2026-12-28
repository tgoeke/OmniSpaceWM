import Foundation
import Testing
@testable import OmniSpaceRecCore

@Suite struct DoctorTests {
    private let leak = Synthetic.window(1, hidden: "workspace-inactive")
    private let parked = Synthetic.window(1, Rect(x: 5051, y: 500, width: 800, height: 600), hidden: "workspace-inactive")

    private func report(_ records: [Record], hours: Double = 1, now: Int64) throws -> DoctorReport {
        let folder = try TemporaryFolder()
        _ = try Journal(directory: folder.journal).append(records)
        return try Doctor.report(directory: folder.journal, hours: hours, now: now)
    }

    /// One full snapshot, then diffs, as the recorder writes them.
    private func chain(_ snapshots: [Snapshot]) -> [Record] {
        [Synthetic.record(snapshots[0])] + zip(snapshots, snapshots.dropFirst()).map(Synthetic.diff)
    }

    private func recorded(_ kind: AnomalyKind = .leaked, window: Int = 1, first: Int64, t: Int64) -> Record {
        var r = Record(t: t, kind: .anomaly)
        (r.anomaly, r.firstSeen) = (Anomaly(kind: kind, windowId: window, display: "1"), first)
        return r
    }

    @Test func fixtureContainsEveryAnomalyKind() throws {
        let folder = try TemporaryFolder()
        try FileManager.default.createDirectory(at: folder.journal, withIntermediateDirectories: true)
        try Synthetic.fixture("all-anomalies.jsonl").write(to: folder.current)
        let t: Int64 = 1_800_000_000_000
        let r = try Doctor.report(directory: folder.journal, hours: 1, now: t + 51_000)
        #expect(r.counts == ["leaked": 1, "stranded": 1, "missing": 1, "wrong_display": 1, "uncovered_display": 1])
        #expect(r.exitStatus == 1)
        #expect(r.occurrences.allSatisfy { $0.firstSeen == t + 10_000 && $0.lastSeen == t + 14_000 && !$0.recordedOnly })
        #expect(r.skippedLines == 2)
        #expect(r.unusableDiffs == 0)
        #expect(r.evaluatedSnapshots == 9)
        #expect(r.gaps == [.init(from: t + 30_000, to: t + 40_000, reason: "app_unavailable")])
        #expect(r.evaluatedMs == 40_000)
        let marker = try #require(r.markers.first)
        #expect(marker.anomalies.count == 5)
        #expect(marker.windowChanges == 4 && marker.workspaceSwitches == 1 && marker.evaluatedSnapshots == 6)
        #expect(try Doctor.examine(directory: folder.journal, hours: 1, now: t + 51_000).text
            == "5 layout problems in the last hour: 1 hidden window in view, 1 lost window, 1 missing window, 1 on the wrong display, "
            + "1 display without a workspace. ERR: 3002")
        #expect(try JSONDecoder().decode(DoctorReport.self, from: JSONEncoder().encode(r)) == r)
    }

    @Test func exitStatusFollowsTheEvidence() throws {
        let now: Int64 = 100_000
        #expect(try report([], now: now).exitStatus == 2)
        #expect(try report([Synthetic.record(Synthetic.snapshot(now - 100, [parked]))], now: now).exitStatus == 0)
        #expect(try report([Synthetic.record(Synthetic.snapshot(now, [leak], conditions: Conditions(screenLocked: true)))], now: now).exitStatus == 2)
        #expect(try report([Synthetic.record(Synthetic.snapshot(now, unavailable: ["windows"]))], now: now).exitStatus == 2)
        let missing = try TemporaryFolder()
        #expect(try Doctor.report(directory: missing.journal, hours: 24, now: now).exitStatus == 2)
    }

    @Test(arguments: [0, -1, 0.049, .nan, .infinity, 1e12])
    func rejectsInvalidHours(hours: Double) {
        #expect(throws: DoctorError.invalidHours) { try report([], hours: hours, now: 0) }
    }

    @Test func recordedAndReplayedAnomalyCountOnce() throws {
        let t: Int64 = 1_000_000
        var records = chain([0, 1000, 2000, 3000].map { Synthetic.snapshot(t + $0, [leak]) })
        records.append(recorded(first: t, t: t + 3020))
        let r = try report(records, now: t + 4000)
        #expect(r.counts["leaked"] == 1 && r.occurrences.count == 1)
    }

    @Test func recordedAnomalyWithoutSnapshotsIsStillReported() throws {
        let r = try report([recorded(first: 1_000_000, t: 1_003_000)], now: 1_004_000)
        #expect(r.counts["leaked"] == 1 && r.exitStatus == 1)
        #expect(r.occurrences.first?.recordedOnly == true)
        #expect(r.notes.contains { $0.contains("own records") })
    }

    @Test func reportsAWindowThatWasNeverHidden() throws {
        let t: Int64 = 1_000_000
        let shown = Synthetic.window(1, workspace: "2", visible: false)
        let r = try report(chain((0...5).map { Synthetic.snapshot(t + $0 * 1000, [shown]) }), now: t + 5000)
        #expect(r.counts["leaked"] == 1 && r.exitStatus == 1)
    }

    @Test func separateOccurrencesAreGrouped() throws {
        let t: Int64 = 1_000_000
        let r = try report(chain([(0, leak), (3000, leak), (4000, parked), (5000, leak), (8000, leak)]
            .map { Synthetic.snapshot(t + $0.0, [$0.1]) }), now: t + 9000)
        #expect(r.groups.count == 1)
        #expect(r.groups.first?.occurrences == 2)
        #expect(r.groups.first?.firstSeen == t && r.groups.first?.lastSeen == t + 8000)
    }

    @Test func lastingAnomalyIsOneOccurrenceAcrossHeartbeats() throws {
        let t: Int64 = 1_000_000
        let r = try report(chain([0, 3000, 63_000, 123_000].map { Synthetic.snapshot(t + $0, [leak]) }), now: t + 124_000)
        #expect(r.occurrences.map(\.lastSeen) == [t + 123_000])
    }

    @Test func markerSummaryCoversSixtySecondsAndItsOwnSnapshot() throws {
        let t: Int64 = 1_000_000
        let states = [
            Synthetic.snapshot(t - 60_001, [Synthetic.window(9)]),
            Synthetic.snapshot(t - 60_000, [parked]),
            Synthetic.snapshot(t - 20_000, [parked], conditions: Conditions(missionControl: true)),
            Synthetic.snapshot(t - 1000, [leak]),
            Synthetic.snapshot(t + 100, [leak]),
        ]
        var records = chain(states)
        records.insert(Synthetic.mark(t), at: 4)
        let m = try #require(try report(records, now: t + 200).markers.first)
        #expect(m.evaluatedSnapshots == 3 && m.suppressedSnapshots == 1 && m.inconclusiveSnapshots == 0)
        #expect(m.anomalies.isEmpty)
        #expect(m.unconfirmed.map(\.kind) == [.leaked])
    }

    @Test func separatesSuppressedInconclusiveAndUnobservedTime() throws {
        let t: Int64 = 10_000_000
        let records = [
            Synthetic.record(Synthetic.snapshot(t, [parked])),
            Synthetic.record(Synthetic.snapshot(t + 10_000, [parked], conditions: Conditions(screenLocked: true))),
            Synthetic.record(Synthetic.snapshot(t + 30_000, unavailable: ["windows"])),
            Synthetic.gap(t + 35_000, t + 45_000),
            Synthetic.record(Synthetic.snapshot(t + 45_000, [parked])),
            // Nothing for longer than the recorder ever stays silent.
            Synthetic.record(Synthetic.snapshot(t + 245_000, [parked])),
        ]
        let r = try report(records, now: t + 246_000)
        #expect(r.evaluatedMs == 11_000)
        #expect(r.suppressedMs == ["screen_locked": 20_000])
        #expect(r.inconclusiveMs == ["unavailable_windows": 5000])
        #expect(r.gaps.map(\.reason) == ["synthetic_gap", "no_records"])
        #expect(r.gapMs == 210_000)
    }

    @Test func overlappingGapsAreNotCountedTwice() throws {
        let t: Int64 = 10_000_000
        let r = try report([Synthetic.record(Synthetic.snapshot(t)), Record(t: t + 50_000, kind: .start), Synthetic.gap(t, t + 50_000),
                            Synthetic.record(Synthetic.snapshot(t + 50_000))], now: t + 50_000)
        #expect(r.gaps.count == 2 && r.gapMs == 50_000)
    }

    @Test func timeInsideAGapIsNotAlsoInconclusive() throws {
        let t: Int64 = 10_000_000
        let r = try report([Synthetic.record(Synthetic.snapshot(t, unavailable: ["windows"])), Synthetic.record(Synthetic.snapshot(t + 40_000)),
                            Synthetic.gap(t, t + 41_000)], now: t + 41_000)
        #expect(r.inconclusiveMs.isEmpty && r.evaluatedMs == 0 && r.gapMs == 41_000)
    }

    @Test(arguments: [(Int64(3500), 1), (3501, 2)])
    func downtimeAfterAStopIsAGap(downtime: Int64, gaps: Int) throws {
        let t: Int64 = 10_000_000
        let r = try report([Synthetic.record(Synthetic.snapshot(t)), Synthetic.gap(t, t + 1000), Record(t: t + 1000 + downtime, kind: .start)],
                           now: t + 1000 + downtime)
        #expect(r.gaps.count == gaps)
    }

    /// What the recorder writes after `mark` ran in another process: a diff from its own old state, then the same state in full.
    @Test func fullSnapshotRepeatingADiffCountsOnce() throws {
        let t: Int64 = 1_000_000
        let own = Synthetic.snapshot(t, [leak]), foreign = Synthetic.snapshot(t + 500, [leak]), next = Synthetic.snapshot(t + 1000, [leak])
        let afterMark = try report([own, foreign].map(Synthetic.record) + [Synthetic.diff(own, next), Synthetic.record(next)], now: t + 1100)
        #expect(afterMark.unusableDiffs == 0 && afterMark.evaluatedSnapshots == 3)
        let afterRotation = try report([Synthetic.record(own), Synthetic.diff(own, next), Synthetic.record(next)], now: t + 1100)
        #expect(afterRotation.unusableDiffs == 0 && afterRotation.evaluatedSnapshots == 2)
    }

    @Test func pendingAnomalyDoesNotSurviveAGap() throws {
        let t: Int64 = 1_000_000
        let r = try report([Synthetic.record(Synthetic.snapshot(t, [leak])), Synthetic.gap(t + 100, t + 2900),
                            Synthetic.record(Synthetic.snapshot(t + 3000, [leak]))], now: t + 3100)
        #expect(r.exitStatus == 0)
    }

    @Test func diffWithoutItsBaseIsSkippedUntilTheNextFullSnapshot() throws {
        let t: Int64 = 1_000_000
        let s = [0, 1000, 2000, 3000].map { Synthetic.snapshot(t + $0, [leak]) }
        // The diff to s[1] is lost, so the diff to s[2] has no base.
        let r = try report([Synthetic.record(s[0]), Synthetic.diff(s[1], s[2]), Synthetic.record(s[3])], now: t + 4000)
        #expect(r.unusableDiffs == 1 && r.evaluatedSnapshots == 2)
        #expect(r.counts["leaked"] == 1)
    }

    @Test func replayContinuesAcrossRotation() throws {
        let folder = try TemporaryFolder(), t: Int64 = 1_000_000
        let records = chain([0, 1000, 2000, 3000].map { Synthetic.snapshot(t + $0, [leak]) })
        let first = try JSONEncoder().encode(records[0]).count + 10
        let journal = try Journal(directory: folder.journal, maxBytes: first)
        _ = try journal.append([records[0]])
        #expect(try journal.append(Array(records.dropFirst())).rotated)
        let r = try Doctor.report(directory: folder.journal, hours: 1, now: t + 4000)
        #expect(r.counts["leaked"] == 1 && r.unusableDiffs == 0)
    }

    @Test func periodLimitsCountsButNotState() throws {
        let hour: Int64 = 3_600_000, now = 10 * hour, start = now - hour
        // Ends before the period, and another that starts before it and lasts into it.
        let old = chain([0, 3000, 4000].map { Synthetic.snapshot(start - 100_000 + $0, [$0 == 4000 ? parked : leak]) })
        #expect(try report(old, now: now).counts["leaked"] == 0)
        let lasting = chain([-4000, -1000, 1000].map { Synthetic.snapshot(start + $0, [leak]) })
        let r = try report(lasting, now: now)
        #expect(r.counts["leaked"] == 1 && r.evaluatedSnapshots == 1)
    }

    @Test func saysWhyThereIsNotEnoughData() throws {
        let t: Int64 = 100_000_000, hour: Int64 = 3_600_000
        func outage(_ t: Int64, _ reason: String, from: Int64? = nil) -> Record {
            var r = Synthetic.gap(from ?? t, t)
            r.reason = reason
            return r
        }
        func snapshot(_ at: Int64, unavailable: [String] = [], _ conditions: Conditions = Synthetic.clear) -> Record {
            Synthetic.record(Synthetic.snapshot(at, conditions: conditions, unavailable: unavailable))
        }
        var noDisplays = Synthetic.snapshot(t)
        noDisplays.displays = []
        let noApp = ["windows", "displays", "workspaces"]
        let cases: [([Record], MissingData)] = [
            ([], .noSnapshots),
            ([Record(t: t - 100_000, kind: .start)], .noSnapshots),
            ([Record(t: t, kind: .start), outage(t, "recorder_stopped")], .notRecording),
            ([Synthetic.mark(t)], .noSnapshots),
            // A mark after the stop, with and without an answer from OmniSpaceWM.
            ([outage(t - 5 * hour, "recorder_stopped"), Synthetic.mark(t), snapshot(t)], .notRecording),
            ([outage(t - 5 * hour, "recorder_stopped"), Synthetic.mark(t), snapshot(t, unavailable: noApp)], .notRecording),
            ([outage(t - 5 * hour, "recorder_stopped"), Synthetic.mark(t), snapshot(t), Record(t: t + 50, kind: .start)], .noSnapshots),
            ([outage(t, "app_not_running"), snapshot(t, unavailable: noApp)], .appNotRunning),
            ([outage(t - 5 * hour, "app_not_running"), snapshot(t, unavailable: noApp)], .appNotRunning),
            ([outage(t - 5 * hour, "app_not_running"), outage(t, "transport_failure"), snapshot(t, unavailable: noApp)], .incomplete),
            ([outage(t - 5 * hour, "app_not_running"), outage(t - 4 * hour, "recorder_stopped"), snapshot(t, unavailable: noApp)], .incomplete),
            ([outage(t, "app_not_running"), snapshot(t, unavailable: noApp), outage(t + 99, "recorder_stopped")], .appNotRunning),
            ([outage(t, "app_not_running"), snapshot(t, unavailable: ["windows"])], .incomplete),
            ([outage(t - 5 * hour, "app_not_running"), outage(t - 4 * hour, "app_not_running", from: t - 5 * hour), snapshot(t, unavailable: noApp)],
             .incomplete),
            // Rotation has left a snapshot as the first record.
            ([snapshot(t - 5 * hour), outage(t - 4 * hour, "app_not_running", from: t - 5 * hour + 20),
              outage(t - 3 * hour, "app_not_running", from: t - 4 * hour), snapshot(t, unavailable: noApp)], .incomplete),
            ([outage(t - 5 * hour, "app_not_running"), snapshot(t - 4 * hour), snapshot(t, unavailable: noApp)], .incomplete),
            ([outage(t, "app_not_running"), snapshot(t, unavailable: noApp), snapshot(t + 9, Conditions(screenLocked: true))], .incomplete),
            // OmniSpaceWM ran again, but did not answer every question.
            ([outage(t, "app_not_running"), snapshot(t, unavailable: noApp), outage(t + 50, "app_not_running", from: t),
              snapshot(t + 60, unavailable: ["windows"])], .incomplete),
            ([outage(t, "app_not_running"), snapshot(t, unavailable: noApp), Record(t: t + 50, kind: .start), snapshot(t + 60, unavailable: noApp)], .incomplete),
            ([outage(t, "app_not_running"), snapshot(t, unavailable: noApp), snapshot(t + 9, unavailable: noApp, Conditions(screenLocked: true))], .appNotRunning),
            // The first snapshot of a recorder comes before it knows the reason.
            ([snapshot(t, unavailable: noApp), outage(t + 50, "app_not_running", from: t + 20), snapshot(t + 60, unavailable: noApp)], .appNotRunning),
            ([snapshot(t, unavailable: noApp), outage(t + 50, "app_not_running", from: t + 30), snapshot(t + 60, unavailable: noApp)], .incomplete),
            ([snapshot(t, Conditions(displaysAsleep: true))], .screenOff),
            ([snapshot(t, Conditions(missionControl: true))], .missionControl),
            ([snapshot(t, Conditions(msSinceSpaceChange: 5))], .changing),
            ([Synthetic.record(noDisplays)], .noDisplays),
            ([snapshot(t, unavailable: ["coreGraphics"])], .noWindows),
            ([Synthetic.diff(Synthetic.snapshot(t), Synthetic.snapshot(t + 1))], .unreadable),
        ]
        for (records, reason) in cases {
            let folder = try TemporaryFolder()
            _ = try Journal(directory: folder.journal).append(records)
            let result = try Doctor.examine(directory: folder.journal, hours: 1, now: t + 1000)
            #expect(result.report.exitStatus == 2 && result.text == Messages.notEnoughData(reason), "\(reason)")
        }
    }

    @Test func textHasNothingFromTheJournal() throws {
        let folder = try TemporaryFolder()
        _ = try Journal(directory: folder.journal).append([Synthetic.record(Synthetic.snapshot(1000)), Synthetic.mark(1000, source: "a\u{1B}[31m\u{202E}b")])
        #expect(try Doctor.examine(directory: folder.journal, hours: 1, now: 2000).text == Messages.noLayoutProblemsInCheckedTime)
    }

    /// The unreadable line stands before, inside or behind the only record.
    @Test(arguments: [(["start", "bad"], MissingData.unreadable), (["bad", "old"], .noSnapshots), (["old", "bad"], .unreadable), (["bad", "start"], .unreadable),
                      (["other today"], .unreadable), (["other today", "old"], .unreadable), (["other"], .noSnapshots)])
    func knowsWhenTheRecordingIsUnreadable(lines: [String], reason: MissingData) throws {
        let folder = try TemporaryFolder(), now: Int64 = 100_000_000
        try FileManager.default.createDirectory(at: folder.journal, withIntermediateDirectories: true)
        let known = ["bad": "cut off", "start": #"{"kind":"start","schema":2,"t":\#(now)}"#, "old": #"{"kind":"start","schema":2,"t":1000}"#,
                     "other": #"{"schema":3,"t":1000}"#, "other today": #"{"schema":3,"t":\#(now)}"#]
        let text = lines.compactMap { known[$0] }.joined(separator: "\n")
        try Data(text.utf8).write(to: folder.current)
        #expect(try Doctor.examine(directory: folder.journal, hours: 1, now: now).text == Messages.notEnoughData(reason))
    }

    /// One snapshot a minute. The screen is locked in some, and OmniSpaceWM does not answer in others.
    @Test(arguments: [(60, 0, 0, true), (59, 0, 0, false), (59, 1, 0, false), (59, 0, 1, false)])
    func claimsTheWholePeriodOnlyIfAllOfItWasChecked(clear: Int, locked: Int, silent: Int, isWhole: Bool) throws {
        let folder = try TemporaryFolder(), now: Int64 = 100_000_000, count = clear + locked + silent
        let records = (0 ..< count).map { i in
            Synthetic.record(Synthetic.snapshot(now - Int64(count - i) * 60_000, conditions: (clear ..< clear + locked).contains(i) ? Conditions(screenLocked: true) : Synthetic.clear,
                                                unavailable: i >= clear + locked ? ["windows"] : []))
        }
        _ = try Journal(directory: folder.journal).append(records)
        #expect(try Doctor.examine(directory: folder.journal, hours: 1, now: now).text
            == (isWhole ? Messages.noLayoutProblems(hours: 1) : Messages.noLayoutProblemsInCheckedTime))
    }

    /// Any period then includes a sample of a recorder that has not been silent for too long.
    @Test func theShortestPeriodIsLongerThanThePauseBetweenSamples() {
        #expect(Int64(Doctor.minHours * 3_600_000) > Replay.maxSilenceMs + Recorder.heartbeatMs)
    }

    @Test func theShortestPeriodShowsAProblemThatLasts() throws {
        let t: Int64 = 1_000_000
        let records = chain(([0, 1, 2, 3] + (1...10).map { $0 * 60 }).map { Synthetic.snapshot(t + $0 * 1000, [leak]) })
        let result = try examine(records, now: t + 600_000 + Replay.maxSilenceMs)
        #expect(result.status == 1 && result.text.hasPrefix("One layout problem "))
    }

    /// The last sample with the problem is 10 seconds older than the period. The screen is locked 27 seconds after its beginning.
    @Test(arguments: [true, false])
    func aProblemAtTheBeginningOfThePeriodCounts(lasts: Bool) throws {
        let t: Int64 = 1_000_000, folder = try TemporaryFolder()
        var snapshots = [0, 1000, 2000, 3000].map { Synthetic.snapshot(t + $0, [leak]) }
        if !lasts { snapshots.append(Synthetic.snapshot(t + 4000, [parked])) }
        snapshots += (0 ..< 1440).map { Synthetic.snapshot(t + 40_000 + $0 * 60_000, [lasts ? leak : parked], conditions: Conditions(screenLocked: true)) }
        _ = try Journal(directory: folder.journal, maxBytes: .max).append(chain(snapshots))
        let result = try Doctor.examine(directory: folder.journal, hours: 24, now: t + 13_000 + 24 * 3_600_000)
        #expect(result.report.evaluatedMs == 27_000 && result.report.exitStatus == (lasts ? 1 : 0))
        #expect(result.report.occurrences.map(\.lastSeen) == (lasts ? [t + 3000] : []), "when it was seen, which is before the period")
    }

    /// The recorder last saw the problem 5 seconds before the period. A mark in the period is the first to show that it is over.
    @Test func aMarkDoesNotHideAProblemThatLastedIntoThePeriod() throws {
        let t: Int64 = 1_000_000, start = t + 8000
        let leaks = [0, 1000, 2000, 3000].map { Synthetic.record(Synthetic.snapshot(t + $0, [leak])) }
        let mark = [Synthetic.mark(start + 5000), Synthetic.record(Synthetic.snapshot(start + 5000, [parked]))]
        let later = [20_000, 80_000, 140_000].map { Synthetic.record(Synthetic.snapshot(start + $0, [parked])) }
        let r = try report(leaks + mark + later, hours: Doctor.minHours, now: start + 180_000)
        #expect(r.exitStatus == 1 && r.occurrences.map(\.lastSeen) == [t + 3000])
        // A mark before the period shows that it did not last.
        let early = [Synthetic.mark(start - 1000), Synthetic.record(Synthetic.snapshot(start - 1000, [parked]))]
        #expect(try report(leaks + early + later, hours: Doctor.minHours, now: start + 180_000).exitStatus == 0)
    }

    /// The layout was still recorded while the subscription was interrupted, but its end turns all of that time into a gap.
    @Test func aProblemDoesNotLastIntoAPeriodThatBeginsInAGap() throws {
        let t: Int64 = 1_000_000, start = t + 8000
        let leaks = [0, 1000, 2000, 3000].map { Synthetic.record(Synthetic.snapshot(t + $0, [leak])) }
        let later = [15_100, 75_000, 135_000].map { Synthetic.record(Synthetic.snapshot(start + $0, [parked])) }
        let records = [Synthetic.gap(t - 2000, t - 1000)] + leaks + [Synthetic.record(Synthetic.snapshot(start + 5000, [parked])), Synthetic.gap(t - 1000, start + 15_000)]
        let r = try report(records + later, hours: Doctor.minHours, now: start + 180_000)
        #expect(r.exitStatus == 0 && r.evaluatedMs == 164_900)
    }

    /// The shortest period, three minutes.
    private func examine(_ records: [Record], now: Int64) throws -> (status: Int32, text: String) {
        let folder = try TemporaryFolder()
        _ = try Journal(directory: folder.journal).append(records)
        let result = try Doctor.examine(directory: folder.journal, hours: Doctor.minHours, now: now)
        return (result.report.exitStatus, result.text)
    }

    @Test func aMarkerShowsOneMomentOnly() throws {
        let t: Int64 = 1_000_000
        func mark(_ t: Int64) -> [Record] { [Synthetic.mark(t), Synthetic.record(Synthetic.snapshot(t))] }
        let marks = try examine(mark(t) + mark(t + 45_000), now: t + 45_100)
        #expect(marks == (2, Messages.notEnoughData(.noSnapshots)))
        // While it runs, a marker does not interrupt it.
        let recorder = [0, 60_000, 120_000].map { Synthetic.record(Synthetic.snapshot(t + $0)) }
        #expect(try examine([recorder[0]] + mark(t + 25_000) + recorder[1...], now: t + 180_000) == (0, Messages.noLayoutProblems(hours: Doctor.minHours)))
    }

    /// The recorder stopped soon after the period began, so its only sample is older. Then an interruption that covers its sample.
    @Test func checkedTimeDecidesTheExitStatus() throws {
        let t: Int64 = 1_000_000
        #expect(try examine([Synthetic.record(Synthetic.snapshot(t)), Synthetic.gap(t + 20_000, t + 20_100)], now: t + 190_000)
            == (0, Messages.noLayoutProblemsInCheckedTime))
        #expect(try examine([Synthetic.record(Synthetic.snapshot(t)), Synthetic.gap(t, t + 50_000)], now: t + 30_000) == (2, Messages.notEnoughData(.incomplete)))
    }

    /// The recorder looked before the period and in it.
    @Test(arguments: ["none", "without a time", "before", "inside"])
    func unreadableLinesLeaveAPeriodUnclear(line: String) throws {
        let start: Int64 = 1_000_000, end = start + 180_000
        func snapshot(_ second: Int64) throws -> String {
            String(decoding: try JSONEncoder().encode(Synthetic.record(Synthetic.snapshot(start + second * 1000))), as: UTF8.self)
        }
        let bad = ["without a time": "cut off", "before": #"{"schema":3,"t":\#(start - 20_000)}"#, "inside": #"{"schema":3,"t":\#(start)}"#][line] ?? ""
        func text(_ lines: [String]) throws -> String {
            let folder = try TemporaryFolder()
            try FileManager.default.createDirectory(at: folder.journal, withIntermediateDirectories: true)
            try Data(lines.joined(separator: "\n").utf8).write(to: folder.current)
            return try Doctor.examine(directory: folder.journal, hours: Doctor.minHours, now: end).text
        }
        let whole = Messages.noLayoutProblems(hours: Doctor.minHours), part = Messages.noLayoutProblemsInCheckedTime
        let later = try [30, 90, 150].map(snapshot)
        #expect(try text([snapshot(-40), bad] + later) == (line == "none" ? whole : part))
        // A later observation from before the period shows how it began. A marker's snapshot does not.
        #expect(try text([snapshot(-80), bad, snapshot(-10)] + later) == (line == "inside" ? part : whole))
        let mark = String(decoding: try JSONEncoder().encode(Synthetic.mark(start - 10_000)), as: UTF8.self)
        #expect(try text([snapshot(-40), bad, mark, snapshot(-10)] + later) == (line == "none" ? whole : part))
    }

    @Test func lostChangesLeaveAPeriodUnclear() throws {
        let start: Int64 = 1_000_000
        let s = [-60_000, -40_000, -20_000, -10_000, 10_000].map { Synthetic.snapshot(start + $0) }
        let later = [70_000, 140_000].map { Synthetic.record(Synthetic.snapshot(start + $0)) }, now = start + 180_000
        let unusable = Synthetic.diff(s[1], s[2]), part = Messages.noLayoutProblemsInCheckedTime
        #expect(try examine([Synthetic.record(s[0]), unusable, Synthetic.record(s[4])] + later, now: now).text == part)
        #expect(try examine([Synthetic.record(s[0]), unusable, Synthetic.record(s[3]), Synthetic.record(s[4])] + later, now: now).text
            == Messages.noLayoutProblems(hours: Doctor.minHours))
        #expect(try examine([Synthetic.record(s[3]), Synthetic.diff(s[1], s[4])] + later, now: now).text == part)
    }

    @Test func normalWorkspaceSwitchesProduceNoAnomaly() throws {
        let t: Int64 = 1_000_000
        // Twenty switches; each shows the leaving window over the display for one second, as an animation would.
        let snapshots = (0 ..< 60).map { i in
            Synthetic.snapshot(t + Int64(i) * 1000, [i % 3 == 0 ? leak : parked])
        }
        #expect(try report(chain(snapshots), now: t + 60_000).exitStatus == 0)
    }
}
