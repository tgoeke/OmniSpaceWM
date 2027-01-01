import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// The numbers are those of the acceptance criteria.
@Suite struct GatherTests {
    @Test func c1_bringsBackAWindowPastAnEdge() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        let report = try gather(on: mac)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
        #expect(report.status == 0)
        #expect(report.lines.starts(with: ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]))
    }

    @Test func c1_keepsTheSizeWhenTheScaleChanges() throws {
        let mac = FakeMac(behaviors: [1: .shrinksWhenMoved])
        mac.add(notes, lost)
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
        let place = CGPoint(x: 0, y: 30)
        #expect(mac.requests == [.position(0, place), .size(0, lost.size), .position(0, place)])
    }

    @Test func c1_keepsTheSizeWhenItChangesLater() throws {
        let mac = FakeMac(behaviors: [1: .shrinksLater])
        mac.add(notes, lost)
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
    }

    @Test func c2_bringsBackAWindowFromTheParkingDisplay() throws {
        let mac = FakeMac(displays: desk + [parking])
        mac.add(notes, rect(5200, 2000, 800, 600))
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
    }

    @Test func c3_leavesReachableWindowsAlone() throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.add(safari, lost)
        // Reachable, although most of it is out of view.
        mac.add(safari, rect(4952, 500, 800, 600))
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames[0] == inView && mac.frames[2] == rect(4952, 500, 800, 600))
        #expect(mac.requests == [.position(1, CGPoint(x: 0, y: 30))])
    }

    @Test(.timeLimit(.minutes(1))) func c1_bringsBackManyWindows() throws {
        let mac = FakeMac()
        for index in 0..<200 { mac.add(index % 2 == 0 ? notes : safari, rect(6000, Double(index), 1400, 1860)) }
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames.count == 200 && mac.frames.allSatisfy { rect(0, 30, 3360, 1860).contains($0) })
    }

    @Test func c4_keepsRescuedWindowsApart() throws {
        let mac = FakeMac()
        mac.add(safari, lost)
        mac.add(notes, lost)
        mac.add(safari, lost)
        #expect(try gather(on: mac).status == 0)
        // The window at the back comes first, so the ones in front do not cover its title bar.
        #expect(mac.frames.map(\.origin) == [CGPoint(x: 60, y: 90), CGPoint(x: 30, y: 60), CGPoint(x: 0, y: 30)])
        #expect(mac.frames.allSatisfy { mainArea.contains($0) })
    }

    /// As seen in the demo: a window as high as the display covered a smaller one completely.
    @Test func c4_aHighWindowIsMovedOnlyToTheSide() throws {
        let mac = FakeMac()
        mac.add(safari, rect(5051, 0, 800, 600))
        mac.add(notes, rect(5051, 0, 2160, 1860))
        mac.add(safari, rect(5051, 0, 1692, 1290))
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(60, 90, 800, 600), rect(30, 30, 2160, 1860), rect(0, 30, 1692, 1290)])
    }

    /// A limit. Both windows are in view, so nothing is lost.
    @Test func c4_aRescuedWindowCanCoverAnotherOne() throws {
        let full = FakeMac()
        full.add(notes, rect(5051, 0, 3360, 1860))
        full.add(safari, rect(5051, 0, 3360, 1860))
        #expect(try gather(on: full).status == 0)
        #expect(full.frames == [mainArea, mainArea])

        let twice = FakeMac()
        twice.add(notes, lost)
        #expect(try gather(on: twice).status == 0)
        twice.add(safari, lost)
        #expect(try gather(on: twice).status == 0)
        #expect(twice.frames == [rect(0, 30, 800, 600), rect(0, 30, 800, 600)])
    }

    @Test func c5_fitsAWindowThatIsTooLarge() throws {
        for behavior in [FakeMac.Behavior.normal, .refusesUntilItFits] {
            let mac = FakeMac(behaviors: [1: behavior])
            mac.add(notes, rect(5051, 0, 4000, 1000))
            #expect(try gather(on: mac).status == 0)
            #expect(mac.frames == [rect(0, 30, 3360, 1000)])
        }
    }

    /// 640 points of the first one stay out of view, and the second one is much smaller than it could be.
    @Test(arguments: [FakeMac.Behavior.refusesToShrink, .staysSmall])
    func c5_aWindowThatDoesNotFitIsNoSuccess(behavior: FakeMac.Behavior) throws {
        for arguments in [[], ["--all"]] {
            let mac = FakeMac(behaviors: [1: behavior])
            mac.add(notes, rect(5051, 0, 4000, 1000))
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1)
            #expect(report.lines.starts(with: [
                "Moved one window, but it's not fully visible or has the wrong size:", "  Notes: 1", "ERR: 1006",
            ]))
            #expect(mac.frames[0].origin == CGPoint(x: 0, y: 30))
        }
    }

    @Test func c5_acceptsASizeThatIsRounded() throws {
        let mac = FakeMac(behaviors: [1: .roundsItsSize])
        mac.add(notes, rect(5051, 0, 4000, 1000))
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(0, 30, 3357, 988)])
    }

    @Test func c6_usesTheLargestVisibleDisplay() throws {
        var main = parking
        main.isMain = true
        var center = center
        center.isMain = false
        let mac = FakeMac(displays: [main, right, center])
        mac.add(notes, rect(5200, 2000, 800, 600))
        let report = try gather(on: mac)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
        #expect(report.lines[0] == "Moved one window to the largest visible display:")
    }

    @Test func c6_needsAVisibleDisplay() throws {
        let mac = FakeMac(displays: [parking])
        mac.add(notes, lost)
        #expect(try gather(on: mac).status == 2)
        #expect(mac.requests.isEmpty)
    }

    @Test func c7_gathersEverything() throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.add(safari, lost)
        mac.add(notes, rect(3000, 200, 800, 600))
        mac.add(notes, rect(200, 200, 800, 600))
        mac.add(notes, inView, kind: .other)
        #expect(try gather(["--all"], on: mac).status == 0)
        #expect(mac.frames[..<4].allSatisfy { mainArea.contains($0) })
        // Already there, and not an ordinary window.
        #expect(mac.frames[3] == rect(200, 200, 800, 600) && mac.frames[4] == inView)
        #expect(try gather(["--all"], on: mac).lines == [
            "Every standard window is already on the main display. MSG: 1102",
        ])
    }

    @Test(arguments: [[], ["--all"]]) func c8_looksWithoutTouching(more: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.add(safari, inView)
        mac.add(safari, lost)
        let before = mac.frames
        let report = try gather(["--dry-run"] + more, on: mac)
        #expect(mac.requests.isEmpty && mac.frames == before)
        let safariCount = more.isEmpty ? 1 : 2
        #expect(report.lines.starts(with: [
            "Would move \(safariCount + 1) windows to the main display:", "  Notes: 1", "  Safari: \(safariCount)", "MSG: 1103",
        ]))
        #expect(report.status == 1)
    }

    @Test(arguments: [[], ["--all"]]) func c9_skipsWindowsThatAreHiddenOnPurpose(arguments: [String]) throws {
        let mail = app(3, "Mail", hidden: true)
        let mac = FakeMac(applications: [notes, safari, mail])
        mac.add(notes, lost, kind: .minimized)
        mac.add(notes, lost, kind: .minimized)
        mac.add(safari, right.frame, kind: .fullscreen)
        for _ in 0..<3 { mac.add(mail, lost) }
        let report = try gather(arguments, on: mac)
        #expect(mac.requests.isEmpty)
        #expect(report.text.contains(". [Skipped: 2 minimized, 1 fullscreen, 3 hidden] MSG: 110") && report.lines.count == 1)
        #expect(report.status == 0)
    }

    @Test(arguments: [
        ("OmniSpaceWM", "works.summitcode.omnispacewm"), ("OmniWM", "com.barut.OmniWM"), ("OmniWM", "com.barut.OmniWM.dev"),
    ])
    func c10_doesNotFightAWindowManager(name: String, id: String) throws {
        // The name comes from the identifier, not from what the application calls itself.
        let mac = FakeMac(applications: [notes, app(9, "Another name", id: id, background: true)])
        mac.add(notes, lost)
        for arguments in [[], ["--all"], ["--dry-run"]] {
            let report = try gather(arguments, on: mac)
            #expect(report.status == 2)
            #expect(report.lines == ["\(name) is running. Quit it first, or use --force. ERR: 1002"])
        }
        #expect(mac.requests.isEmpty)
        #expect(try gather(["--force"], on: mac).status == 0)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
    }

    @Test func c10_namesBothWindowManagers() throws {
        let managers = WindowManager.allCases.map { app(9, "x", id: $0.bundleIDs[0]) }
        let report = try gather(on: FakeMac(applications: [notes] + managers))
        #expect(report.lines.filter { $0.contains("is running") }.map { $0.prefix(8) } == ["OmniSpac", "OmniWM i"])
        // Something that only begins like one of them.
        let others = ["works.summitcode.omnispacewm.test-windows", "com.barut.OmniWMx"].map { app(9, "OmniWM", id: $0) }
        #expect(try gather(on: FakeMac(applications: others)).status == 0)
    }

    @Test(arguments: [FakeMac.Behavior.frozen, .neverAnswers])
    func c11_doesNotWaitForAFrozenApplication(behavior: FakeMac.Behavior) throws {
        let mac = FakeMac(behaviors: [2: behavior])
        defer { mac.thaw() }
        mac.add(safari, lost)
        mac.add(notes, lost)
        let time = try ContinuousClock().measure {
            let report = try gather(on: mac, limits: short)
            #expect(report.status == 1)
            #expect(report.lines.contains("One application did not answer (Safari). ERR: 1009"))
            #expect(report.lines.contains("  Notes: 1"))
        }
        #expect(time < .seconds(5))
        #expect(mac.frames == [lost, rect(0, 30, 800, 600)])
    }

    @Test func c11_limits() {
        let limits = Limits(Settings())
        #expect(limits.request == .seconds(1) && limits.whole == .seconds(8))
        // A slow application leaves time for the others.
        #expect(limits.moving - limits.reading >= .seconds(3) && limits.moving < limits.whole)
        #expect(limits.whole + limits.lastLook < limits.watchdog && limits.watchdog < .seconds(10))
    }

    /// Nothing is asked after the time limit. But a request that was already sent cannot be taken back, so the
    /// output must not say that the window did not move.
    @Test func c11_aLateAnswerLeadsToNoOtherRequest() async throws {
        let mac = FakeMac(behaviors: [1: .neverAnswers, 2: .stuckWhenMoved])
        mac.add(notes, lost)
        mac.add(safari, lost)
        mac.add(safari, lost)
        let report = try gather(on: mac, limits: short)
        #expect(report.status == 1)
        #expect(report.lines.starts(with: [
            "2 windows may not have moved in time. Run this again:", "  Safari: 2", "ERR: 1008",
        ]))
        #expect(mac.frames == [lost, lost, lost])
        let before = mac.requests
        #expect(before.count == 1)
        mac.thaw()
        try await Task.sleep(for: .milliseconds(200))
        #expect(mac.requests == before)
        // The one request that was sent, and only that one, is carried out late.
        #expect(mac.frames.filter { $0 == lost }.count == 2 && mac.frames.contains { mainArea.contains($0) })
    }

    /// The numbers only help to tell windows apart. All of them would take twice the time for reading.
    @Test func c11_slowNumbersDoNotStopARescue() throws {
        let mac = FakeMac(numberTakes: 0.1)
        for _ in 0..<20 { mac.add(notes, lost) }
        var limits = Limits(Settings())
        limits.reading = .seconds(1)
        limits.request = .milliseconds(400)
        limits.settle = .zero
        let report = try gather(on: mac, limits: limits)
        #expect(report.status == 0 && report.lines.contains("  Notes: 20"), "\(report.text)")
    }

    @Test func c11_ignoresAnApplicationThatHasEnded() throws {
        let mac = FakeMac(ended: [2])
        #expect(try gather(on: mac).status == 0)
    }

    @Test func c11_namesASilentHelperOnlyIfItHasAWindow() throws {
        let helper = app(3, "Helper", background: true)
        let mac = FakeMac(applications: [notes, helper], behaviors: [3: .frozen])
        #expect(try gather(on: mac).status == 0)
        mac.add(helper, inView)
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.text.contains("did not answer (Helper)."))
    }

    /// The lines of 1010.
    private func unchecked(_ count: String, _ terminal: String = "Warp", found: Bool) -> [String] {
        let them = count.lowercased() == "one" ? "it" : "them"
        return [
            (found ? "" : "No windows out of reach were found, but ") + "\(count) application\(them == "it" ? "" : "s") could not be checked.",
            "To include \(them), add \(them) for \(terminal) in System Settings > Privacy & Security > System & App Protection Override "
                + "and set \(them) to Always.",
            "ERR: 1010",
        ]
    }

    @Test func c12_saysHowManyApplicationsCouldNotBeChecked() throws {
        let other = app(3, "Mail")
        let cases: [([Int32: FakeMac.Behavior], String)] = [([2: .forbidden], "one"), ([2: .forbidden, 3: .silentlyForbidden], "2")]
        for (behaviors, count) in cases {
            for terminal in ["Warp", nil] {
                let mac = FakeMac(applications: [notes, safari, other], behaviors: behaviors, terminalName: terminal)
                mac.add(notes, inView)
                for arguments in [[], ["--dry-run"]] {
                    let report = try gather(arguments, on: mac)
                    #expect(report.status == 1 && report.lines == unchecked(count, terminal ?? "your terminal application", found: false), "\(report.text)")
                }
                mac.add(notes, lost)
                let report = try gather(on: mac)
                let lines = ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]
                #expect(report.lines == lines + unchecked(count == "one" ? "One" : "2", terminal ?? "your terminal application", found: true), "\(report.text)")
            }
        }
        // Before macOS 27.3, the permission is for all, so it has gone during the run.
        let old = try gather(on: FakeMac(behaviors: [2: .forbidden], canNameApplications: false))
        #expect(old.status == 1 && old.lines.count == 1 && old.lines[0].contains("Device Control and Data Access"), "\(old.text)")
    }

    /// Somebody chose only some applications for the terminal.
    @Test func c12_saysWhichApplicationsTheTerminalMayNotControl() throws {
        let helper = app(3, "Helper", background: true)
        for terminal in ["Warp", nil] {
            let mac = FakeMac(
                applications: [notes, safari, helper], behaviors: [2: .forbidden, 3: .forbidden], terminalName: terminal)
            mac.add(notes, lost)
            mac.add(safari, lost)
            let report = try gather(on: mac)
            #expect(report.status == 1 && report.lines.contains("  Notes: 1"))
            let start = terminal ?? "The application that runs this command"
            let click = "In System Settings > Privacy & Security > System & App Protection Override, click ⓘ beside "
                + "\(terminal ?? "the application that runs this command"), add"
            // What was done comes first. The window of Safari is out of reach.
            #expect(report.lines == [
                "Moved one window to the main display:", "  Notes: 1", "MSG: 1104",
                "\(start) needs permission to move the windows of this application:", "  Safari",
                "\(click) the application and set it to Always. Then run the command again.", "ERR: 1001",
            ], "\(report.text)")
            #expect(mac.frames == [rect(0, 30, 800, 600), lost])
            // Its window is in view, so only `--all` would move it.
            mac.add(helper, inView)
            let dryRun = try gather(["--dry-run"], on: mac)
            #expect(dryRun.status == 1 && dryRun.lines == Array(report.lines.suffix(4)), "\(dryRun.text)")
            // Only the log has 1010 beside 1001.
            let both = dryRun.lines + unchecked("One", terminal ?? "your terminal application", found: true)
            #expect(dryRun.logText == both.joined(separator: "\n") && report.logText == report.text)
            let all = try gather(["--dry-run", "--all"], on: mac)
            #expect(all.status == 1 && all.lines == [
                "\(start) needs permission to move the windows of these applications:", "  Helper", "  Safari",
                "\(click) the applications and set them to Always. Then run the command again.", "ERR: 1001",
            ], "\(all.text)")
            // The number ends the message, so what was skipped is said only in a list of windows.
            mac.add(notes, inView, kind: .minimized)
            #expect(try gather(["--dry-run"], on: mac).lines == dryRun.lines)
            mac.add(notes, lost)
            #expect(try gather(["--dry-run"], on: mac).lines == [
                "Would move one window to the main display:", "  Notes: 1", "[Skipped: 1 minimized, 0 fullscreen, 0 hidden]", "MSG: 1103",
            ] + dryRun.lines)
        }
    }

    /// macOS then says that the permission is missing. The application is still asked first, and only one without an answer
    /// is checked.
    @Test func c12_aMissingPermissionCanLookLikeSilence() throws {
        let mail = app(3, "Mail")
        let mac = FakeMac(applications: [notes, safari, mail], behaviors: [2: .silentlyForbidden, 3: .frozen])
        mac.add(notes, lost)
        let report = try gather(on: mac)
        #expect(report.lines.contains("  Notes: 1") && Set(mac.checked) == ["Safari", "Mail"], "\(report.text)")
        #expect(report.lines.contains("One application did not answer (Mail). ERR: 1009"))
        #expect(report.lines.suffix(3) == unchecked("One", found: true)[...])
        mac.add(safari, lost)
        #expect(try gather(on: mac).lines.contains("  Safari"))
        // Nothing can be checked before macOS 27.3 or without a bundle ID.
        let old = FakeMac(behaviors: [2: .silentlyForbidden], canNameApplications: false)
        #expect(try gather(on: old).text.contains("One application did not answer (Safari)."))
        let tool = Application(pid: 4, name: "Tool", bundleID: nil, isHidden: false, isBackground: false)
        let bare = FakeMac(applications: [tool], behaviors: [4: .silentlyForbidden])
        #expect(try gather(on: bare).text.contains("One application did not answer (Tool)."))
        // One that answers or refuses is not checked.
        let clear = FakeMac(behaviors: [2: .forbidden])
        _ = try gather(on: clear)
        #expect(clear.checked == [])
    }

    @Test func c12_tellsAForbiddenApplicationFromAFrozenOne() throws {
        let report = try gather(on: FakeMac(behaviors: [1: .frozen, 2: .forbidden]))
        #expect(report.status == 1)
        #expect(report.lines.starts(with: [
            "One application did not answer (Notes). ERR: 1009",
        ] + unchecked("one", found: false)), "\(report.text)")
    }

    @Test(arguments: [[], ["--dry-run"], ["--force", "--all"]])
    func c12_explainsAMissingPermission(arguments: [String]) throws {
        // Before macOS 27.3, without a list of windows, without a display and with no window to move.
        for mac in [
            FakeMac(isTrusted: false, canNameApplications: false), FakeMac(isTrusted: false, givesList: false),
            FakeMac(displays: [], isTrusted: false), FakeMac(applications: [app(1, "Notes", hidden: true)], isTrusted: false),
        ] {
            mac.add(mac.applications[0], lost)
            let report = try gather(arguments, on: mac)
            let list = mac.canNameApplications ? "System & App Protection Override" : "Device Control and Data Access"
            let line = "Warp needs permission to control other applications. Allow it in System Settings > Privacy & Security > \(list), "
                + "then run the command again. ERR: 1001"
            #expect(report.status == 2 && report.lines == [line] && mac.requests.isEmpty, "\(report.text)")
        }
        let mac = FakeMac(isTrusted: false)
        mac.add(safari, lost)
        mac.add(notes, lost)
        mac.add(notes, lost)
        let report = try gather(arguments, on: mac)
        #expect(report.status == 2 && mac.requests.isEmpty)
        #expect(report.lines == [
            "Warp needs permission to move the windows of these applications:", "  Notes", "  Safari",
            "Add Warp in System Settings > Privacy & Security > System & App Protection Override, then run the command again.", "ERR: 1001",
        ])
        #expect(try gather(on: FakeMac(isTrusted: false, terminalName: nil)).text.contains("application that runs"))
    }

    private func applicationsToAllow(_ arguments: [String] = [], on mac: FakeMac) throws -> [String] {
        let lines = try gather(["--dry-run"] + arguments, on: mac).lines
        guard let start = lines.firstIndex(where: { $0.contains(" to move the windows of ") }) else { return [] }
        return Array(lines[(start + 1)...].prefix { $0.hasPrefix("  ") })
    }

    /// The same windows as with the permission, as far as the list of macOS tells them apart.
    @Test func c12_namesOnlyApplicationsWithAWindowToMove() throws {
        func names(_ frame: CGRect, _ arguments: [String], alpha: Double = 1) throws -> [Bool] {
            try [true, false].map { isTrusted in
                let mac = FakeMac(behaviors: isTrusted ? [1: .forbidden] : [:], isTrusted: isTrusted)
                mac.add(notes, frame, alpha: alpha)
                return try applicationsToAllow(arguments, on: mac) == ["  Notes"]
            }
        }
        let underTheMenuBar = rect(100, 0, 300, 25)
        for (frame, isLost, wouldMove) in [
            (lost, true, true), (inView, false, true), (rect(100, 100, 800, 600), false, false), (underTheMenuBar, true, true),
            (rect(3400, 200, 800, 600), false, true), (center.frame, false, true),
        ] {
            #expect(try names(frame, []) == [isLost, isLost], "\(frame)")
            #expect(try names(frame, ["--all"]) == [wouldMove, wouldMove], "\(frame)")
        }
        #expect(try names(lost, [], alpha: 0) == [false, false])
    }

    /// The last list is missing, but the first one showed the window.
    @Test func c12_namesAnApplicationFromTheFirstList() throws {
        let mac = FakeMac(behaviors: [2: .forbidden])
        mac.add(safari, lost)
        mac.giveOnlyOneList()
        let report = try gather(on: mac, isAtTerminal: true)
        #expect(report.lines.contains("  Safari") && report.text.contains("ERR: 1015") && !report.text.contains("ERR: 1010"), "\(report.text)")
        #expect(mac.openings == 1)
    }

    /// Two can have the same name, and one can run twice. Nobody can add an application without a bundle ID.
    @Test func c12_namesTheApplicationsToAdd() throws {
        let applications = [app(1, "Notes", id: "a"), app(2, "Notes", id: "b"), app(3, "Notes", id: "b")]
        let none = Application(pid: 4, name: "Tool", bundleID: nil, isHidden: false, isBackground: false)
        for isTrusted in [true, false] {
            let mac = FakeMac(
                applications: applications + [none],
                behaviors: isTrusted ? [1: .forbidden, 2: .forbidden, 3: .forbidden, 4: .forbidden] : [:], isTrusted: isTrusted)
            for application in applications + [none] { mac.add(application, lost) }
            let report = try gather(on: mac, isAtTerminal: true)
            #expect(report.lines.starts(with: [
                "Warp needs permission to move the windows of these applications:", "  Notes", "  Notes",
            ]), "\(report.text)")
            #expect(mac.openings == 1)
            // Not in 1010 either, which says to add it.
            #expect(!report.logText.contains("1010"))
            #expect(report.lines.contains("Could not move one application window (Tool). Quit and reopen the application. ERR: 1011") == isTrusted)
        }
        let mac = FakeMac(applications: [none], isTrusted: false)
        mac.add(none, lost)
        #expect(try gather(on: mac).lines.first?.hasPrefix("Warp needs permission to control other applications.") == true)
    }

    /// macOS shows the lost window, so 1010 must not say that there is none.
    @Test func c12_neverDeniesALostWindowThatMacOSShows() throws {
        let tool = Application(pid: 4, name: "Tool", bundleID: nil, isHidden: false, isBackground: false)
        for offScreen in [nil, FakeMac.OffScreen.outsideEveryDisplay] {
            let mac = FakeMac(applications: [notes, tool], behaviors: [4: .forbidden])
            mac.add(tool, offScreen == nil ? lost : rect(9000, 0, 800, 600), reported: false, offScreen: offScreen)
            let report = try gather(on: mac)
            #expect(report.status == 1 && report.lines == [
                "Could not move one application window (Tool). Quit and reopen the application. ERR: 1011",
            ], "\(report.text)")
            #expect(try gather(on: mac, mayBeSaved: true).text.contains("(Tool). Run \"parktest restore\" first. ERR: 1011"))
        }
        // The lost window belongs to one that is frozen.
        let mac = FakeMac(behaviors: [1: .forbidden, 2: .frozen])
        mac.add(safari, lost)
        let report = try gather(on: mac)
        #expect(report.lines == ["One application did not answer (Safari). ERR: 1009"] + unchecked("One", found: true), "\(report.text)")
    }

    /// It is found out after the windows of the others were moved.
    @Test func c12_aMissingPermissionCanTakeLongerThanReading() throws {
        var limits = short
        limits.reading = .milliseconds(200)
        let mac = FakeMac(behaviors: [2: .slowlyForbidden])
        defer { mac.thaw() }
        mac.add(notes, lost)
        mac.add(safari, lost)
        let report = try gather(on: mac, limits: limits)
        #expect(report.lines.contains("  Notes: 1") && report.lines.contains("  Safari") && report.text.contains("ERR: 1001"), "\(report.text)")
        #expect(!report.text.contains("ERR: 1009"))
        #expect(mac.requestsBeforeCheck.count == 1 && mac.requestsBeforeCheck.allSatisfy { $0 > 0 })
    }

    /// Each lost window counts once, although the application told only about one before the permission was taken back.
    @Test func c12_countsEachWindowOfAnApplicationThatCannotBeAddedOnce() throws {
        let tool = Application(pid: 4, name: "Tool", bundleID: nil, isHidden: false, isBackground: false)
        let mac = FakeMac(applications: [tool], behaviors: [4: .forbiddenWhenMoved])
        mac.add(tool, lost)
        mac.add(tool, rect(5051, 900, 800, 600), reported: false)
        let report = try gather(on: mac)
        #expect(report.lines == ["Could not move 2 application windows (Tool). Quit and reopen the application. ERR: 1011"], "\(report.text)")
    }

    private let tool = Application(pid: 4, name: "Tool", bundleID: nil, isHidden: false, isBackground: true)

    /// The first window stays where it is, and the permission is taken back while the other one is read.
    @Test(arguments: [true, false]) func c12_givesEachWindowOneResult(givesNumbers: Bool) throws {
        func fake() -> FakeMac {
            let mac = FakeMac(applications: [tool], behaviors: [4: .ignoresMovesThenForbidden], givesNumbers: givesNumbers)
            mac.add(tool, lost)
            return mac
        }
        let mayHaveMoved = "One application window (Tool) may have moved. ERR: 1020"
        // 1010 would say to add it to the list.
        let one = try gather(on: fake())
        #expect(one.status == 1 && one.logText == mayHaveMoved, "\(one.logText)")
        let mac = fake()
        mac.add(tool, rect(5051, 900, 800, 600))
        // Its place no longer says which window it is.
        mac.beforeLastList { $0.change(1) { $0.frame.origin.y = 1000 } }
        let two = try gather(on: mac)
        #expect(two.lines == ["Could not move one window:", "  Tool: 1", "ERR: 1007", mayHaveMoved], "\(two.text)")
    }

    @Test func c12_aWindowThatIsLostAgainWasNotMoved() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.beforeLastList { $0.change(0) { $0.frame = lost } }
        let report = try gather(on: mac)
        #expect(report.status == 1)
        #expect(report.lines == ["One application window (Notes) is now out of reach. Run the command again. ERR: 1014"], "\(report.text)")
    }

    /// It had no window at the first look.
    @Test func c12_aWindowThatAHelperOpensBehindTheMenuBarIsAProblem() throws {
        let mac = FakeMac(applications: [safari, tool], behaviors: [4: .forbidden])
        mac.add(safari, lost)
        mac.add(tool, rect(500, 2, 300, 25), listed: false)
        mac.afterFirstMove { $0.change(1) { $0.isListed = true } }
        let report = try gather(on: mac)
        #expect(report.status == 1, "\(report.text)")
        #expect(report.lines.last == "Could not move one application window (Tool). Quit and reopen the application. ERR: 1011", "\(report.text)")
        // The same for one that cannot be checked.
        let frozen = FakeMac(applications: [safari, tool], behaviors: [4: .frozen])
        frozen.add(safari, lost)
        frozen.add(tool, rect(500, 2, 300, 25), listed: false)
        frozen.afterFirstMove { $0.change(1) { $0.isListed = true } }
        #expect(try gather(on: frozen).lines.last == "One application did not answer (Tool). ERR: 1009")
    }

    /// Nobody can add it, so there is nothing to say as long as macOS shows no window to move.
    @Test func c12_neverSaysToAddAnApplicationThatCannotBeAdded() throws {
        let mac = FakeMac(applications: [notes, tool], behaviors: [4: .forbidden])
        mac.add(tool, inView)
        let report = try gather(on: mac)
        #expect(report.status == 0 && report.logText == "No windows out of reach on the visible Spaces. MSG: 1101", "\(report.logText)")
        let all = try gather(["--all"], on: mac)
        #expect(all.status == 1 && all.logText == "Could not move one application window (Tool). Quit and reopen the application. ERR: 1011", "\(all.logText)")
    }

    /// Nobody can drag it from there, so it is out of reach for an application with and without a bundle ID.
    @Test func c12_aWindowBehindTheMenuBarIsOutOfReachToo() throws {
        let place = rect(500, 2, 300, 25)
        let tool = Application(pid: 4, name: "Tool", bundleID: nil, isHidden: false, isBackground: false)
        for (application, text) in [(safari, "  Safari"), (tool, "Could not move one application window (Tool). Quit and reopen the application. ERR: 1011")] {
            let mac = FakeMac(applications: [application], behaviors: [application.pid: .forbidden])
            mac.add(application, place)
            let report = try gather(on: mac)
            #expect(report.lines.contains(text) && !report.logText.contains("No windows out of reach"), "\(report.text)")
        }
    }

    /// A window can have moved already, so the result must not wait for a slow disk.
    @Test func c12_aSlowNameOfTheTerminalDoesNotDelayTheResult() throws {
        for isTrusted in [true, false] {
            let mac = FakeMac(behaviors: isTrusted ? [2: .forbidden] : [:], isTrusted: isTrusted, terminalNameTakes: 4)
            mac.add(notes, lost)
            mac.add(safari, lost)
            let start = ContinuousClock.now
            let report = try gather(on: mac, limits: short)
            #expect(ContinuousClock.now - start < .seconds(3))
            #expect(report.lines.contains("  Notes: 1") == isTrusted)
            #expect(report.text.contains("The application that runs this command needs permission to move the windows of"), "\(report.text)")
        }
    }

    /// The name and the list of System Settings share what is left of the whole time.
    @Test func c12_nothingForTheMessageTakesLongerThanTheWholeRun() throws {
        for isTrusted in [true, false] {
            for nameTakes in [0.3, 4] {
                let mac = FakeMac(
                    behaviors: isTrusted ? [2: .forbidden] : [:], isTrusted: isTrusted, openingTakes: 4, terminalNameTakes: nameTakes)
                mac.add(safari, lost)
                var limits = short
                (limits.request, limits.whole) = (.seconds(2), .milliseconds(1100))
                let start = ContinuousClock.now
                let report = try gather(on: mac, limits: limits, isAtTerminal: true)
                #expect(ContinuousClock.now - start < limits.whole + .milliseconds(250))
                // Without time, the list is not opened at all.
                #expect(mac.openings == (nameTakes < 1 ? 1 : 0) && !report.text.contains("just opened"), "\(report.text)")
            }
        }
    }

    /// The permission may be missing for all applications, or for Safari only.
    @Test func c12_opensTheListOfThePermission() throws {
        func opens(
            _ arguments: [String] = [], isTrusted: Bool = false, canName: Bool = true, givesList: Bool = true, places: [CGRect] = [inView, lost],
            isAtTerminal: Bool = true
        ) throws -> Bool {
            let applications = [
                Application(pid: 1, name: "Notes", bundleID: "com.example.notes", isHidden: false, isBackground: false),
                Application(pid: 2, name: "Safari", bundleID: "com.example.safari", isHidden: false, isBackground: false),
                Application(pid: 3, name: "Mail", bundleID: "com.example.mail", isHidden: false, isBackground: false),
            ]
            let mac = FakeMac(
                applications: applications, behaviors: isTrusted ? [2: .forbidden] : [:], isTrusted: isTrusted, givesList: givesList,
                canNameApplications: canName)
            for (application, place) in zip(applications, places) { mac.add(application, place) }
            let report = try gather(arguments, on: mac, isAtTerminal: isAtTerminal)
            #expect(report.text.contains("ERR: 1001") || isTrusted && report.text.contains("ERR: 1010"), "\(report.text)")
            #expect(mac.openings <= 1 && report.text.contains("In the list that just opened") == (mac.openings == 1), "\(report.text)")
            return mac.openings == 1
        }
        // A script, a check or another program reads the output.
        for arguments in [[], ["--all"], ["--dry-run"], ["--dry-run", "--all"]] {
            for isTrusted in [false, true] {
                #expect(try !opens(arguments, isTrusted: isTrusted, isAtTerminal: false))
                #expect(try !opens(arguments, isTrusted: isTrusted, canName: false, isAtTerminal: false))
            }
            // Nothing is allowed yet, so it opens in any case.
            #expect(try opens(arguments) && opens(arguments, places: [inView, inView]))
            #expect(try opens(arguments, canName: false) && opens(arguments, givesList: false))
        }
        for arguments in [[], ["--all"]] {
            #expect(try opens(arguments, isTrusted: true))
            #expect(try !opens(["--dry-run"] + arguments, isTrusted: true))
            #expect(try !opens(arguments, isTrusted: true, canName: false))
            #expect(try !opens(arguments, isTrusted: true, givesList: false))
        }
        #expect(try !opens(isTrusted: true, places: [inView, inView]))
    }

    @Test(arguments: ["Warp", nil]) func c12_saysWhatToDoInTheListThatOpened(terminal: String?) throws {
        let (start, name) = (terminal ?? "The application that runs this command", terminal ?? "the application that runs this command")
        func lines(
            _ places: [Application], isTrusted: Bool = false, canName: Bool = true, opensList: Bool = true
        ) throws -> [String] {
            let mac = FakeMac(
                behaviors: isTrusted ? [1: .forbidden, 2: .forbidden] : [:], isTrusted: isTrusted, terminalName: terminal,
                canNameApplications: canName, opensList: opensList)
            for application in places { mac.add(application, lost) }
            let report = try gather(on: mac, isAtTerminal: true)
            #expect(mac.openings == 1 && report.status == (isTrusted ? 1 : 2))
            return report.lines
        }
        let general = "\(start) needs permission to control other applications. "
        let (again, then) = (", then run the command again.", ". Then run the command again.")
        #expect(try lines([]) == [general + "In the list that just opened, click + and add \(name)\(again) ERR: 1001"])
        #expect(try lines([safari], canName: false) == [general + "In the list that just opened, turn on \(name) or add it with +\(again) ERR: 1001"])
        #expect(try lines([notes, safari]) == [
            "\(start) needs permission to move the windows of these applications:", "  Notes", "  Safari",
            "In the list that just opened, click + and add \(name)\(again)", "ERR: 1001",
        ])
        #expect(try lines([notes, safari], isTrusted: true).contains("In the list that just opened, click ⓘ beside \(name), add the applications and set them to Always\(then)"))
        #expect(try lines([safari], isTrusted: true).contains("In the list that just opened, click ⓘ beside \(name), add the application and set it to Always\(then)"))
        // macOS refused to open it, so the whole path is there.
        let path = "System Settings > Privacy & Security > System & App Protection Override"
        #expect(try lines([], opensList: false) == [general + "Allow it in \(path)\(again) ERR: 1001"])
        #expect(try lines([safari], opensList: false).contains("Add \(name) in \(path)\(again)"))
        #expect(try lines([safari], isTrusted: true, opensList: false).contains("In \(path), click ⓘ beside \(name), add the application and set it to Always\(then)"))
    }

    /// Only the messages about the permission have the names that System Settings shows.
    @Test func c12_namesApplicationsAsSystemSettingsDoes() throws {
        let names: [Int32: String] = [1: "Notizen", 2: "Safari Browser"]
        let mac = FakeMac(behaviors: [2: .forbidden], namesInSettings: names)
        mac.add(notes, lost)
        mac.add(safari, lost)
        let lines = try gather(on: mac).lines
        #expect(lines.contains("  Notes: 1") && lines.contains("  Safari Browser"), "\(lines)")
        let new = FakeMac(isTrusted: false, namesInSettings: names)
        new.add(notes, lost)
        #expect(try gather(on: new).lines[1] == "  Notizen")
        let frozen = FakeMac(behaviors: [2: .frozen], namesInSettings: names)
        #expect(try gather(on: frozen).text.contains("did not answer (Safari)."))
    }

    /// The result must not wait for System Settings longer than for the rest.
    @Test func c12_aListThatOpensTooSlowlyCountsAsNotOpened() throws {
        var limits = Limits(Settings())
        (limits.whole, limits.lastLook) = (.milliseconds(300), .milliseconds(100))
        let mac = FakeMac(isTrusted: false, openingTakes: 3)
        let start = ContinuousClock.now
        let report = try gather(on: mac, limits: limits, isAtTerminal: true)
        #expect(ContinuousClock.now - start < .seconds(2))
        #expect(report.lines[0].contains("Allow it in System Settings > ") && mac.openings == 1)
    }

    @Test func c13_nothingToDo() throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        for arguments in [[], ["--dry-run"], ["--all", "--dry-run"]] {
            let report = try gather(arguments, on: mac)
            #expect(report.status == 0)
            #expect(!report.text.contains("Skipped") && !report.text.contains("ERR"))
        }
    }

    @Test(arguments: [FakeMac.Behavior.ignoresMoves, .movesBack])
    func c13_judgesWhereTheWindowReallyIs(behavior: FakeMac.Behavior) throws {
        for (frame, arguments) in [(lost, []), (inView, ["--all"]), (rect(3000, 200, 800, 600), ["--all"])] {
            let mac = FakeMac(behaviors: [1: behavior])
            mac.add(notes, frame)
            mac.add(safari, lost)
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1)
            #expect(report.lines.starts(with: [
                "Moved one window to the main display:", "  Safari: 1", "MSG: 1104", "Could not move one window:", "  Notes: 1", "ERR: 1007",
            ]))
        }
    }

    /// One of its 60 points is behind the menu bar, so it is out of reach before and after.
    @Test func c13_aWindowThatIsStillOutOfReachWasNotMoved() throws {
        let mac = FakeMac(behaviors: [1: .ignoresMoves])
        mac.add(notes, rect(500, 29, 800, 60))
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.lines.starts(with: ["Could not move one window:", "  Notes: 1", "ERR: 1007"]))
    }

    @Test func c13_waitsForAWindowThatMovesBackLater() throws {
        #expect(Limits(Settings()).settle >= Settings().time(.testAppsPauseBeforeFightingBack) * 2)
        let mac = FakeMac(behaviors: [1: .movesBackLater])
        mac.add(notes, lost)
        var limits = Limits(Settings())
        limits.settle = .milliseconds(60)
        let report = try gather(on: mac, limits: limits)
        #expect(report.status == 1)
        #expect(report.lines.starts(with: ["Could not move one window:", "  Notes: 1", "ERR: 1007"]))
        // It does not fight the application.
        #expect(mac.frames == [lost])
    }

    /// The first look after the move is fine, but the last one gets no answer.
    @Test func c13_onlyTheLastLookCounts() throws {
        let mac = FakeMac(behaviors: [1: .movesBackAndStopsAnswering])
        mac.add(notes, lost)
        mac.add(safari, lost)
        let report = try gather(on: mac)
        #expect(report.status == 1)
        #expect(report.lines.starts(with: [
            "Moved one window to the main display:", "  Safari: 1", "MSG: 1104",
            "One window may not have moved in time. Run this again:", "  Notes: 1", "ERR: 1008",
        ]))
    }

    /// Another application can be slow, and meanwhile the owner goes on working.
    @Test func c3_leavesAWindowAloneThatIsInViewAgain() throws {
        for (place, arguments) in [(inView, []), (rect(200, 200, 800, 600), ["--all"])] {
            let mac = FakeMac()
            mac.add(notes, lost)
            mac.beforeMoving { $0.change(0) { $0.frame = place } }
            let report = try gather(arguments, on: mac)
            #expect(mac.requests.isEmpty && mac.frames == [place])
            #expect(report.status == 0 && !report.text.contains("Moved"))
        }
    }

    /// The owner took the window to another place and gave it another size, right after the first request or
    /// just before the last look.
    @Test func c3_doesNotUndoWhatTheOwnerDid() throws {
        let place = CGPoint(x: 0, y: 30)
        for behavior in [FakeMac.Behavior.normal, .isTakenElsewhereLater] {
            let mac = FakeMac(behaviors: [1: behavior])
            mac.add(notes, lost)
            if behavior == .normal { mac.afterFirstMove { $0.change(0) { $0.frame = elsewhere } } }
            _ = try gather(on: mac)
            #expect(mac.requests == [.position(0, place)] && mac.frames == [elsewhere])
        }
    }

    @Test func c9_leavesAWindowAloneThatWasHiddenMeanwhile() throws {
        let changes: [(@Sendable (FakeMac) -> Void, String)] = [
            ({ @Sendable in $0.hide(notes) }, "0 minimized, 0 fullscreen, 1 hidden"),
            ({ @Sendable in $0.change(0) { $0.kind = .minimized } }, "1 minimized, 0 fullscreen, 0 hidden"),
            ({ @Sendable in $0.change(0) { ($0.kind, $0.frame) = (.fullscreen, right.frame) } }, "0 minimized, 1 fullscreen, 0 hidden"),
        ]
        for (change, counts) in changes {
            let mac = FakeMac()
            mac.add(notes, lost)
            mac.beforeMoving(change)
            let report = try gather(on: mac)
            #expect(mac.requests.isEmpty)
            #expect(report.status == 0 && report.text.contains("[Skipped: \(counts)]"), "\(report.text)")
        }
    }

    /// Each request takes time from the windows of a slow application.
    @Test func c11_asksOnlyOnceIfAnApplicationIsHidden() throws {
        let mac = FakeMac()
        for _ in 0..<5 { mac.add(notes, lost) }
        mac.add(safari, lost)
        #expect(try gather(on: mac).status == 0)
        #expect(mac.hiddenReads == 2)
    }

    @Test func c5_usesTheSizeThatTheWindowHasNow() throws {
        let mac = FakeMac()
        mac.add(safari, lost)
        mac.add(notes, lost)
        mac.beforeMoving { $0.change(0) { $0.frame.size = CGSize(width: 3350, height: 700) } }
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(10, 60, 3350, 700), rect(0, 30, 800, 600)])
    }

    @Test(arguments: [[], ["--all"]]) func c6_movesNothingToADisplayThatIsGone(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.add(safari, lost)
        mac.beforeMoving { $0.changeDisplays() }
        let report = try gather(arguments, on: mac)
        #expect(mac.requests.isEmpty)
        #expect(report.status == 1 && report.lines[0] == "The displays may have changed. Run the command again. ERR: 1005")
    }

    @Test func c6_resizesNothingForADisplayThatIsGone() throws {
        let mac = FakeMac(behaviors: [1: .refusesUntilItFits])
        let large = rect(5051, 0, 4000, 1000)
        mac.add(notes, large)
        mac.afterFirstMove { $0.changeDisplays() }
        let report = try gather(on: mac)
        #expect(mac.requests == [.position(0, CGPoint(x: 0, y: 30))] && mac.frames == [large])
        #expect(report.status == 1 && report.lines[0] == "The displays may have changed. Run the command again. ERR: 1005")
    }

    @Test func c6_remembersThatTheDisplaysChanged() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.add(safari, lost)
        mac.beforeMoving { $0.changeDisplaysForAMoment() }
        let report = try gather(on: mac)
        #expect(mac.requests.isEmpty)
        #expect(report.status == 1 && report.lines[0] == "The displays may have changed. Run the command again. ERR: 1005")
    }

    /// Also with nothing to move, because the windows were compared with the old displays.
    @Test func c13_doesNotTrustOldDisplays() throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.changeDisplays()
        for arguments in [[], ["--dry-run"]] {
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1 && !report.text.contains("No windows out of reach"))
        }
    }

    @Test(arguments: [[], ["--dry-run"], ["--all"]]) func c13_namesALostDialog(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, lost, kind: .other)
        mac.add(safari, lost, kind: .other)
        mac.add(safari, rect(5051, 900, 400, 300), kind: .other)
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1)
        #expect(report.lines.starts(with: [
            "Could not move one application dialog or panel (Notes). ERR: 1013",
            "Could not move 2 application dialogs or panels (Safari). ERR: 1013",
        ]))
        #expect(mac.requests.isEmpty)
    }

    /// The numbers are those of Google Chrome in a live run.
    private func fullscreenMac(_ kind: AppWindow.Kind = .fullscreen, barsOf application: Application = notes) -> FakeMac {
        let top = Display(
            vendor: 3, product: 3, isMain: false, frame: rect(0, -1890, 3360, 1890), usable: rect(0, -1860, 3360, 1860))
        let mac = FakeMac(displays: desk + [top])
        mac.add(application, rect(0, -1931, 3360, 41), kind: .other)
        mac.add(application, rect(0, -1937, 3360, 47), kind: .other)
        mac.add(application, rect(0, -1890, 3360, 115), kind: .other)
        mac.add(notes, top.frame, kind: kind)
        return mac
    }

    @Test(arguments: [[], ["--dry-run"], ["--all"]]) func c13_theHiddenBarsOfAFullscreenWindowAreNotLost(arguments: [String]) throws {
        let mac = fullscreenMac()
        let report = try gather(arguments, on: mac)
        #expect(report.status == 0 && report.lines.count == 1, "\(report.text)")
        #expect(report.text.contains("[Skipped: 0 minimized, 1 fullscreen, 0 hidden]") && mac.requests.isEmpty)
    }

    /// The application and macOS report another place for the bar: one has it hidden, and the other in view.
    @Test(arguments: [[], ["--dry-run"], ["--all"]], [(-1931.0, 41.0), (-2005, 115)])
    func c13_aHiddenBarWithTwoPlacesIsNotInvisible(arguments: [String], bar: (y: Double, height: Double)) throws {
        for (reported, aside) in [(-1890, bar.y + 1890), (bar.y, -1890 - bar.y)] {
            let mac = fullscreenMac()
            mac.change(mac.add(notes, rect(0, reported, 3360, bar.height), kind: .other)) { $0.listedAside = CGVector(dx: 0, dy: aside) }
            let report = try gather(arguments, on: mac)
            #expect(report.status == 0 && report.lines.count == 1, "\(report.text)")
        }
    }

    /// Narrower than the window, or as wide but at a place where no bar is.
    @Test(arguments: [(rect(0, -1890, 3000, 41), CGVector(dx: 0, dy: -41)), (rect(0, -1931, 3360, 41), CGVector(dx: 0, dy: 3000))], [[], ["--dry-run"]])
    func c13_aDialogWithTwoPlacesBesideAFullscreenWindowIsNamed(dialog: (place: CGRect, aside: CGVector), arguments: [String]) throws {
        let mac = fullscreenMac()
        mac.change(mac.add(notes, dialog.place, kind: .other)) { $0.listedAside = dialog.aside }
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1 && report.lines[0].contains("(Notes)"), "\(report.text)")
    }

    @Test func c13_aBarThatHidesDuringTheRunIsNotLost() throws {
        let mac = fullscreenMac()
        mac.beforeLastList { $0.change(2) { $0.frame = rect(0, -2005, 3360, 115) } }
        #expect(try gather(on: mac).status == 0)
    }

    /// Elsewhere, at the same edge but narrower, as wide but above it, and at the edge of another display.
    @Test(arguments: [lost, rect(500, -2300, 800, 410), rect(0, -2400, 3360, 47), rect(0, 1880, 3360, 47)], [[], ["--dry-run"]])
    func c13_namesALostDialogBesideAFullscreenWindow(dialog: CGRect, arguments: [String]) throws {
        let mac = fullscreenMac()
        mac.add(notes, dialog, kind: .other)
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1)
        #expect(report.lines.first == "Could not move one application dialog or panel (Notes). ERR: 1013", "\(report.text)")
    }

    /// A higher one, a narrower one, or one of another application can be an ordinary window.
    @Test(arguments: [[], ["--dry-run"]]) func c13_aHiddenBarThatIsNotReportedIsNotLost(arguments: [String]) throws {
        for (application, bar, isNamed) in [
            (notes, rect(0, -1931, 3360, 41), false), (notes, rect(0, -2690, 3360, 800), true), (notes, rect(0, -1931, 3000, 41), true),
            (safari, rect(0, -1931, 3360, 41), true),
        ] {
            let mac = fullscreenMac()
            mac.add(safari, inView)
            mac.add(application, bar, reported: false)
            let report = try gather(arguments, on: mac)
            #expect((report.status == 1) == isNamed && report.text.contains("Quit and reopen the application.") == isNamed, "\(bar): \(report.text)")
        }
    }

    @Test func c13_barsWithoutTheirOwnFullscreenWindowAreNamed() throws {
        for mac in [fullscreenMac(.ordinary), fullscreenMac(barsOf: safari)] {
            #expect(try gather(["--dry-run"], on: mac).text.contains("Could not move 2 application dialogs or panels"))
        }
    }

    @Test func c13_anOrdinaryWindowInThePlaceOfABarIsMoved() throws {
        let mac = fullscreenMac()
        let window = mac.add(notes, rect(0, -1937, 3360, 47))
        #expect(try gather(on: mac).lines.starts(with: ["Moved one window to the main display:", "  Notes: 1"]))
        #expect(mac.frames[window].origin == CGPoint(x: 0, y: 30))
    }

    @Test(arguments: [true, false]) func c13_namesALostDialogBesideAWindow(dialogIsInFront: Bool) throws {
        let mac = FakeMac()
        if dialogIsInFront { mac.add(notes, lost, kind: .other) }
        mac.add(notes, lost)
        if !dialogIsInFront { mac.add(notes, lost, kind: .other) }
        let report = try gather(on: mac)
        #expect(report.status == 1)
        #expect(report.lines.starts(with: ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]))
        #expect(report.text.contains("Could not move one application dialog or panel (Notes)."))
    }

    @Test func c13_aWindowThatClosesIsNoFailure() throws {
        let mac = FakeMac(behaviors: [1: .closesWhenMoved])
        mac.add(notes, lost, listed: false)
        #expect(try gather(on: mac).status == 0)
    }

    /// The list only names the applications in the message.
    @Test func c13_withoutPermissionNothingIsAskedAfterTheWholeTime() throws {
        var limits = Limits(Settings())
        limits.lastLook = .seconds(2)
        let mac = FakeMac(isTrusted: false, listTakes: 1)
        mac.add(notes, lost)
        let start = ContinuousClock.now
        let report = Gather(GatherOptions(), limits: limits, start: start - limits.whole).run(on: mac)
        #expect(.now - start < .milliseconds(800) && report.status == 2 && report.text.contains("ERR: 1001"), "\(report.text)")
    }

    @Test func c13_permissionComesBeforeEverythingElse() throws {
        let mac = FakeMac(behaviors: [1: .frozen], isTrusted: false)
        #expect(try gather(["--dry-run"], on: mac).status == 2)
    }

    /// No type in the libraries can hold a title, so the check is that the code never asks for one or saves anything.
    @Test func c14_neverReadsATitleOrWritesAnotherFile() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Sources")
        let forbidden = [
            "kAXTitle", "AXTitle", "kCGWindowName", "kAXDocument", "AXDocument", "kAXValueAttribute",
            "kAXDescription", "FileManager", "FileHandle", "UserDefaults", "write(to", "fopen", "NSLog", "Logger",
            "print(", "O_CREAT", "O_WRONLY", "O_RDWR", "rename(", "renamex_np(", "renameatx_np(", "mkdir(", ".write(", "createDirectory",
        ]
        // The saved positions, for parktest restore, and the logs. The lock file stays empty.
        let mayWrite = [
            "SavedFolder.swift": ["O_CREAT", "O_WRONLY", "rename(", "renamex_np(", "mkdir(", ".write("],
            "FileLock.swift": ["O_CREAT", "O_RDWR"],
            // It only passes the text on to LogFile.
            "RunLog.swift": [".write("],
            "LogFile.swift": ["O_CREAT", "O_WRONLY"],
            "LogFolder.swift": ["mkdir(", "FileHandle"],
        ]
        // These save nothing. The first two delete what Test Reopener saved, and check that it is gone.
        let harmless = [
            "UserDefaults.standard.removePersistentDomain(forName: domain)",
            "UserDefaults.standard.persistentDomain(forName: domain)", "FileHandle.nullDevice",
            "FileManager.default.displayName(atPath: path)",
        ]
        var files = 0
        for folder in ["OmniSpaceParkCore", "OmniSpaceParkMac", "gather-windows", "parktest"] {
            let names = try FileManager.default.contentsOfDirectory(atPath: root.appending(path: folder).path)
            for name in names where name.hasSuffix(".swift") {
                files += 1
                var code = try String(contentsOf: root.appending(path: "\(folder)/\(name)"), encoding: .utf8)
                for phrase in harmless { code = code.replacingOccurrences(of: phrase, with: "") }
                for word in forbidden where mayWrite[name]?.contains(word) != true { #expect(!code.contains(word), "\(name) contains \(word)") }
            }
        }
        #expect(files >= 10)
    }

    @Test(arguments: [[], ["--dry-run"]], [true, false])
    func c15_namesAWindowThatIsNotReported(arguments: [String], isInFront: Bool) throws {
        for givesNumbers in [true, false] {
            let mac = FakeMac(givesNumbers: givesNumbers)
            // Parked at the same place as a window that is reported.
            if isInFront { mac.add(notes, lost, reported: false) }
            mac.add(notes, lost)
            if !isInFront { mac.add(notes, lost, reported: false) }
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1)
            #expect(report.lines.contains(
                "Could not move one application window (Notes). Quit and reopen the application. ERR: 1011"))
            #expect(mac.frames[isInFront ? 0 : 1] == lost)
        }
    }

    /// Two windows at the same place, and only the first one is reported. It needs no rescue any more.
    @Test func c15_aWindowThatIsBackDoesNotHideAnotherOne() throws {
        let changes: [@Sendable (inout FakeMac.Window) -> Void] = [
            { $0.frame = inView }, { $0.isClosed = true }, { $0.kind = .minimized },
        ]
        for (change, givesNumbers) in changes.flatMap({ [($0, true), ($0, false)] }) {
            let mac = FakeMac(givesNumbers: givesNumbers)
            mac.add(notes, lost)
            mac.add(notes, lost, reported: false)
            mac.beforeMoving { $0.change(0, change) }
            let report = try gather(on: mac)
            #expect(report.status == 1 && mac.requests.isEmpty)
            #expect(report.lines[0].hasPrefix("Could not move one application window (Notes)."), "\(report.text)")
        }
    }

    /// The first one has just 100 points in view, and the second one only 99.
    @Test(arguments: [[], ["--dry-run"]], [true, false])
    func c15_aWindowInReachDoesNotHideTheOneBesideIt(arguments: [String], isInFront: Bool) throws {
        let mac = FakeMac(displays: [center])
        if isInFront { mac.add(notes, rect(3261, 500, 800, 600), reported: false) }
        mac.add(notes, rect(3260, 500, 800, 600))
        if !isInFront { mac.add(notes, rect(3261, 500, 800, 600), reported: false) }
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1 && mac.requests.isEmpty)
        #expect(report.lines[0].hasPrefix("Could not move one application window (Notes)."), "\(report.text)")
    }

    /// The owner or an application did this while another window was rescued.
    @Test func c13_namesAWindowThatWasLostDuringTheRun() throws {
        let mail = app(3, "Mail", hidden: true)
        let away = rect(9000, 0, 800, 600)
        // Nothing else shows that these are open now.
        let cases: [(add: (FakeMac) -> Void, change: @Sendable (FakeMac) -> Void, name: String)] = [
            ({ $0.add(notes, lost, kind: .minimized) }, { $0.change(1) { $0.kind = .ordinary } }, "Notes"),
            ({ $0.add(notes, away, kind: .minimized, offScreen: .tab) },
                { $0.change(1) { ($0.kind, $0.offScreen) = (.ordinary, .outsideEveryDisplay) } }, "Notes"),
            ({ $0.add(notes, inView) }, { $0.change(1) { $0.frame = lost } }, "Notes"),
            ({ $0.add(notes, lost, reported: false, listed: false) }, { $0.change(1) { $0.isListed = true } }, "Notes"),
            ({ $0.add(mail, lost) }, { $0.show(mail) }, "Mail"),
        ]
        for (index, (add, change, name)) in cases.enumerated() {
            let mac = FakeMac(applications: [notes, safari, mail])
            mac.add(safari, lost)
            add(mac)
            mac.afterFirstMove(change)
            let report = try gather(on: mac)
            #expect(report.status == 1, "\(index)")
            #expect(report.lines.filter { !$0.hasPrefix("[Skipped: ") }.starts(with: [
                "Moved one window to the main display:", "  Safari: 1", "MSG: 1104",
                "One application window (\(name)) is now out of reach. Run the command again. ERR: 1014",
            ]), "\(index): \(report.text)")
        }
    }

    @Test func c13_namesADialogThatWasLostDuringTheRun() throws {
        let mac = FakeMac()
        mac.add(safari, lost)
        mac.add(notes, inView, kind: .other)
        mac.afterFirstMove { $0.change(1) { $0.frame = lost } }
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.text.contains("Could not move one application dialog or panel (Notes)."))
    }

    @Test func c13_namesASilentHelperWhoseWindowWasLostDuringTheRun() throws {
        let helper = app(4, "Helper", background: true)
        let mac = FakeMac(applications: [safari, helper], behaviors: [4: .frozen])
        mac.add(safari, lost)
        mac.add(helper, lost, listed: false)
        mac.afterFirstMove { $0.change(1) { $0.isListed = true } }
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.text.contains("did not answer (Helper)."), "\(report.text)")
    }

    /// The size is corrected at the last look, and the application undoes that too.
    @Test func c13_aCorrectionThatIsUndoneIsNoSuccess() throws {
        let mac = FakeMac(behaviors: [1: .growsBackLater])
        let large = rect(0, 30, 4000, 600)
        mac.add(notes, large)
        var limits = Limits(Settings())
        limits.settle = .milliseconds(60)
        let report = try gather(["--all"], on: mac, limits: limits)
        #expect(report.status == 1 && mac.frames == [large])
        #expect(report.lines.starts(with: ["Could not move one window:", "  Notes: 1", "ERR: 1007"]), "\(report.text)")
        // It does not fight the application.
        #expect(mac.requests.filter { if case .size = $0 { true } else { false } }.count == 2)
    }

    /// macOS has such a window, but does not list it as on the screen.
    @Test(arguments: [[], ["--dry-run"]]) func c15_namesAWindowWhollyOutsideEveryDisplay(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, rect(9000, 0, 800, 600), reported: false, offScreen: .outsideEveryDisplay)
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1)
        #expect(report.lines[0].hasPrefix("Could not move one application window (Notes)."))
    }

    @Test func c1_bringsBackAWindowWhollyOutsideEveryDisplay() throws {
        let mac = FakeMac()
        mac.add(notes, rect(9000, 0, 800, 600), offScreen: .outsideEveryDisplay)
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
    }

    /// Only 10 points of it are in view.
    @Test func c15_namesALowWindow() throws {
        let mac = FakeMac()
        mac.add(notes, rect(5042, 200, 500, 40), reported: false)
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.lines[0].hasPrefix("Could not move one application window (Notes)."))
    }

    @Test func c15_doesNotSayToQuitBecauseOfASheet() throws {
        let sheet = rect(5201, 250, 500, 300)
        let advice = "One application window (Notes) is still out of reach. Quit and reopen the application. ERR: 1012"
        for (arguments, behavior) in [(["--dry-run"], FakeMac.Behavior.normal), ([], .ignoresMoves)] {
            let mac = FakeMac(behaviors: [1: behavior])
            mac.add(notes, sheet, reported: false)
            mac.add(notes, lost)
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1)
            #expect(report.lines.contains(advice))
            #expect(!report.text.contains("Could not move one application window"))
        }
        // The window was moved and this one did not follow, so it is no sheet.
        let mac = FakeMac()
        mac.add(notes, sheet, reported: false)
        mac.add(notes, lost)
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.text.contains("Could not move one application window (Notes)."))
    }

    @Test func c15_raisesNoFalseAlarm() throws {
        let mail = app(3, "Mail", hidden: true)
        let mac = FakeMac(applications: [notes, safari, mail])
        // Dialogs and panels that are in view, transparent, tiny or not on the screen.
        mac.add(notes, inView, kind: .other)
        mac.add(notes, lost, kind: .other, alpha: 0)
        mac.add(notes, rect(9000, 0, 1, 1), kind: .other)
        mac.add(notes, rect(7000, 0, 500, 400), kind: .other, listed: false)
        mac.add(notes, inView, reported: false)
        // Wholly on a display, but mostly under the menu bar.
        mac.add(notes, rect(500, 0, 400, 60), reported: false)
        mac.add(notes, lost, reported: false, alpha: 0)
        mac.add(notes, lost, reported: false, layer: 25)
        mac.add(notes, rect(9000, 0, 1, 1), reported: false)
        mac.add(notes, rect(9000, 0, 500, 10), reported: false)
        // macOS has these too, but they are not open here.
        mac.add(notes, lost, reported: false, offScreen: .tab)
        mac.add(notes, lost, reported: false, offScreen: .otherSpace)
        mac.add(notes, rect(9000, 0, 1, 1), reported: false, offScreen: .outsideEveryDisplay)
        // In no list.
        mac.add(notes, lost, reported: false, listed: false)
        // Belongs to a program that is not an application.
        mac.add(app(77, "Agent"), lost, reported: false)
        // Gone at the second look.
        mac.add(notes, lost, reported: false, goesAway: true)
        mac.add(mail, lost, reported: false)
        for arguments in [[], ["--dry-run"]] {
            let report = try gather(arguments, on: mac)
            #expect(report.status == 0, "\(report.text)")
            #expect(report.lines == ["No windows out of reach on the visible Spaces. MSG: 1101"])
        }
    }

    @Test func c15_saysWhenThereIsNoWindowList() throws {
        for mac in [FakeMac(givesList: false), FakeMac(givesOffScreenList: false)] {
            let report = try gather(on: mac)
            #expect(report.status == 1 && report.text.contains("Some windows could not be checked. Run the command again. ERR: 1015"))
        }
    }

    @Test(arguments: [[], ["--dry-run"]]) func c15_saysWhenMacOSRefusesToSayIfAWindowIsOpen(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, rect(9000, 0, 800, 600), reported: false, offScreen: .refused)
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1 && report.text.contains("Some windows could not be checked. Run the command again. ERR: 1015"))
        #expect(!report.text.contains("No windows out of reach"))
    }

    @Test func c15_aRefusalDoesNotHideTheOtherWindows() throws {
        let helper = app(4, "Helper", background: true)
        let mac = FakeMac(applications: [notes, safari, helper], behaviors: [helper.pid: .frozen])
        mac.add(notes, rect(9000, 0, 800, 600), reported: false, offScreen: .refused)
        mac.add(safari, rect(9000, 0, 800, 600), reported: false, offScreen: .outsideEveryDisplay)
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.text.contains("Some windows could not be checked. Run the command again. ERR: 1015"))
        #expect(report.text.contains("Could not move one application window (Safari)."), "\(report.text)")
        #expect(!report.text.contains("Helper"), "\(report.text)")
    }

    @Test(arguments: [[], ["--dry-run"]]) func c15_askingAgainKeepsWhatWasFound(arguments: [String]) throws {
        // The last list has two looks, because of Notes.
        let mac = FakeMac()
        mac.add(notes, rect(9000, 0, 800, 600), reported: false, offScreen: .refusedAtLook(2))
        mac.add(safari, rect(9000, 0, 800, 600), reported: false, offScreen: .openButRefusedAtLook(3))
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1)
        #expect(report.text.contains("Could not move one application window (Safari)."), "\(report.text)")
        // What only the first list found says nothing about the end.
        let old = FakeMac()
        old.add(notes, rect(9000, 0, 800, 600), reported: false, offScreen: .refusedAndGone)
        old.add(safari, rect(9000, 0, 800, 600), reported: false, offScreen: .openThenRefused)
        #expect(try gather(arguments, on: old).lines == ["Some windows could not be checked. Run the command again. ERR: 1015"])
    }

    /// The first one has closed at the next look, but macOS then does not say whether another one is open.
    @Test func c15_aWindowThatAppearsAtTheRepeatedLookCounts() throws {
        let mac = FakeMac()
        mac.add(notes, rect(9000, 0, 800, 600), reported: false, offScreen: .refusedAtLook(2))
        mac.add(safari, rect(9000, 0, 800, 600), reported: false, offScreen: .refusedAtLook(3))
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.lines == ["Some windows could not be checked. Run the command again. ERR: 1015"], "\(report.text)")
    }

    /// Part of the window is in view, so the public list has it.
    @Test func c15_namesAWindowWithoutThePrivateList() throws {
        for mac in [FakeMac(givesOffScreenList: false), FakeMac(offScreenListTakes: 3)] {
            mac.add(notes, lost, reported: false)
            let report = try gather(on: mac, limits: short)
            #expect(report.status == 1 && report.text.contains("Some windows could not be checked. Run the command again. ERR: 1015"))
            #expect(report.text.contains("Could not move one application window (Notes)."), "\(report.text)")
        }
    }

    @Test func c15_raisesNoAlarmForARefusalThatDoesNotMatter() throws {
        let mail = app(3, "Mail", hidden: true)
        let mac = FakeMac(applications: [notes, safari, mail])
        mac.add(notes, rect(9000, 0, 800, 600), reported: false, offScreen: .refusedAndGone)
        mac.add(notes, inView, reported: false, offScreen: .refused)
        mac.add(notes, rect(9000, 0, 1, 1), reported: false, offScreen: .refused)
        mac.add(mail, lost, reported: false, offScreen: .refused)
        mac.add(app(77, "Agent"), lost, reported: false, offScreen: .refused)
        let report = try gather(on: mac)
        #expect(report.status == 0 && report.lines == ["No windows out of reach on the visible Spaces. MSG: 1101"], "\(report.text)")
    }

    private var short: Limits {
        var limits = Limits(Settings())
        limits.reading = .milliseconds(500)
        limits.moving = .milliseconds(1000)
        limits.whole = .milliseconds(1100)
        limits.settle = .zero
        return limits
    }
}
