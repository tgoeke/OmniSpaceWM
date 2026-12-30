import CoreGraphics
import Foundation
import OmniSpaceParkCore
import OmniSpaceParkSettings
import TestAppCore
import Testing

@testable import CheckCore

/// The numbers are those of the acceptance criteria in story S1.09.
@MainActor @Suite struct ManyCheckTests {
    private let marker = "marker12345"

    private func check(_ desk: FakeCrowd, _ arguments: [String] = []) throws -> CheckReport {
        ManyCheck.run(on: desk, options: try ManyOptions(arguments), marker: marker, settings: desk.settings)
    }

    private func numbers(_ word: String, in report: CheckReport) -> Set<Int> {
        Set(report.lines.filter { $0.hasPrefix(word) }.compactMap {
            Int($0.dropFirst(word.count).drop { $0 == " " }.prefix { $0 != "." })
        })
    }

    @Test func workingToolsPassEveryCheck() throws {
        let desk = FakeCrowd()
        let report = try check(desk)
        #expect(numbers("passed", in: report) == [1, 2, 3, 5, 6, 8], "\(report.lines)")
        #expect(report.status == 0)
        #expect(report.lines[0].contains("200 windows of 4 applications, on the displays: 100, 100"))
        #expect(report.lines[1].contains("200 of 200 back, run 1 took 3.3 s"))
        // 201 windows, 0.1 seconds each, and one second since the look before the first one.
        #expect(report.lines[2].contains("201 windows, 200 of them test windows, hidden in 21.0 s"), "\(report.lines[2])")
        #expect(report.lines[2].contains("and returned in 10."), "\(report.lines[2])")
        #expect(report.lines[4].contains("before 800 MB, with the windows open 900 MB, while they were hidden 1000 MB"))
        #expect(report.lines.contains { $0.contains("Right moved and was put back.") }, "\(report.lines)")
        #expect(!report.lines.contains { $0.contains("Details:") })
        #expect(!report.lines.contains { $0.contains("Notes from Main") })
        #expect(desk.steps == ["gather --dry-run", "open", "move", "move", "gather --dry-run", "gather ", "move", "parktest apps --all --put-back", "close"])
        #expect(desk.tests.isEmpty)
    }

    // MARK: Options

    @Test func readsTheOptions() throws {
        #expect(try ManyOptions([]).windows == 200 && !ManyOptions([]).keepOpen)
        let options = try ManyOptions(["--keep-open", "--windows", "4"])
        #expect(options.windows == 4 && options.keepOpen)
    }

    @Test(arguments: [
        ["--windows"], ["--windows", "3"], ["--windows", "201"], ["--windows", "x"], ["--windows", "4", "--windows", "5"],
        ["--keep-open", "--keep-open"], ["--all"],
    ])
    func refusesBadOptions(_ arguments: [String]) {
        #expect(throws: ManyOptions.Bad.self) { try ManyOptions(arguments) }
    }

    // MARK: 1

    @Test(arguments: [(4, [1, 1, 1, 1]), (50, [13, 13, 12, 12]), (200, [50, 50, 50, 50])])
    func c1_fourApplicationsShareTheWindows(count: Int, expected: [Int]) throws {
        let desk = FakeCrowd()
        #expect(try check(desk, ["--windows", "\(count)"]).status == 0)
        #expect(desk.counts == expected)
        for screen in desk.screens {
            #expect(desk.places.count { screen.usable.contains($0) } == count / 2)
        }
        #expect(Set(desk.places.map(\.text)).count == count)
    }

    @Test func c1_everyPlaceIsWhollyOnItsDisplay() {
        let displays = [
            CGRect(x: 0, y: 30, width: 3360, height: 1860), CGRect(x: -2160, y: -900.5, width: 2160, height: 3840),
            CGRect(x: 3360, y: 0, width: 1692, height: 3008), CGRect(x: 0, y: 1890, width: 1024, height: 744),
        ]
        for display in displays {
            for index in 0..<200 {
                let frame = CGRect(origin: ManyCheck.place(index, on: display), size: CGSize(width: 300, height: 200))
                #expect(display.contains(frame), "\(index) on \(display)")
            }
        }
    }

    @Test func c1_aDisplayOfAnySizeHasPlaces() {
        for length in [1e20, .infinity] {
            #expect(ManyCheck.place(5, on: CGRect(x: 0, y: 0, width: length, height: length)).x == (length == 1e20 ? 180 : 30))
        }
    }

    /// A faulty application can put its window anywhere.
    @Test func c2_aWindowCanBeFartherAwayThanAWholeNumberReaches() throws {
        #expect(CGRect(x: 1e20, y: 2.5, width: 300, height: 200).text == "1e+20,2.5 300 x 200")
        for place in [1e20, -.infinity] {
            let desk = FakeCrowd()
            desk.before = { desk, step in if step == "gather " { desk.change(1) { $0.frame.origin.x = place } } }
            let report = try check(desk)
            #expect(report.status == 1 && report.lines[1].contains("Notes, window 1 of process 1: 100,100"), "\(report.lines)")
        }
    }

    @Test(arguments: [1, 3]) func c1_saysWhichWindowsAreMissingAndEnds(missing: Int) throws {
        let desk = FakeCrowd()
        desk.missing = missing
        let report = try check(desk)
        #expect(report.status == 2)
        #expect(report.lines[0].contains("macOS lists \(200 - missing) of 200 test windows"), "\(report.lines)")
        #expect(desk.tests.isEmpty)
        #expect(desk.steps == ["gather --dry-run", "open", "close"])
        #expect(numbers("passed", in: report) == [5])
    }

    // MARK: 2

    @Test func c2_runsAgainIfTheTimeWasNotEnough() throws {
        let desk = FakeCrowd()
        desk.movesPerRun = 90
        let report = try check(desk)
        #expect(report.status == 0, "\(report.lines)")
        #expect(report.lines[1].contains("run 1 took 8.0 s and left 110, run 2 took 8.0 s and left 20, run 3 took 3.3 s"))
    }

    @Test func c2_runsAtMostFiveTimes() throws {
        let desk = FakeCrowd()
        desk.fault = .neverFinishesTheRescue
        let report = try check(desk)
        #expect(desk.steps.count { $0 == "gather " } == 5)
        #expect(report.status == 1)
        #expect(report.lines[1].contains("195 of 200 windows were still out of reach"), "\(report.lines)")
        // The times are there although it failed.
        #expect(report.lines.contains { $0.hasPrefix("gather-windows: 5 of 200 back, run 1 took 8.0 s") })
    }

    @Test func c2_endsIfTheWindowsAreNotOutOfReach() throws {
        let desk = FakeCrowd()
        desk.macOSPullsBack = true
        let report = try check(desk)
        #expect(report.status == 2 && !desk.steps.contains("gather "))
        #expect(report.lines.contains { $0.contains("did not leave 200 test windows out of reach") }, "\(report.lines)")
    }

    @Test func c2_nothingMoreRunsOnceAWindowOfTheOwnerMoved() throws {
        let desk = FakeCrowd()
        desk.fault = .movesTheOwnersWindow
        desk.movesPerRun = 90
        #expect(try check(desk).lines.contains { $0.contains("Notes, window 1 of process 1: 100,100 800 x 600 to 103,100 800 x 600") })
        #expect(desk.steps.count { $0 == "gather " } == 1)
        #expect(!desk.steps.contains { $0.hasPrefix("parktest") })
    }

    /// It then gives no number for them.
    @Test func c2_aTestApplicationThatDidNotAnswerMeansAnotherRun() throws {
        let desk = FakeCrowd()
        desk.silentAtFirst = [100, 102]
        let report = try check(desk)
        #expect(report.status == 0, "\(report.lines)")
        #expect(report.lines[1].contains("run 1 took 3.3 s and left 100, run 2 took"))
        #expect(report.lines.contains { $0.hasPrefix("Run 1: gather-windows did not say how many it left") })

        // The number that it gives for the others must still be right.
        for (fault, status) in [(nil, 0), (CrowdFault.namesTooFew, 1)] {
            let desk = FakeCrowd()
            desk.silentAtFirst = [100]
            desk.movesPerRun = 120
            desk.fault = fault
            #expect(try check(desk).status == status)
        }
    }

    @Test(arguments: [
        ("One application did not answer (Ospark Test Windows). ERR: 1009", "a test application that did not answer"),
        ("Some windows could not be checked. Run the command again. ERR: 1015", "windows that could not be checked"),
        ("The displays may have changed. Run the command again. ERR: 1005", "because of displays that changed"),
        ("One application window (Notes) is now out of reach. Run the command again. ERR: 1014", "a problem with Notes"),
        ("One window may not have moved in time. Run this again:\n  Notes: 1\nERR: 1008", "a problem with Notes"),
    ])
    func c2_acceptsAKnownReasonOnceEveryWindowIsBack(warning: String, reason: String) throws {
        let desk = FakeCrowd()
        desk.warning = warning
        let report = try check(desk)
        #expect(report.status == 0 && desk.steps.count { $0 == "gather " } == 1, "\(report.lines)")
        #expect(report.lines.contains { $0.hasPrefix("Run 1: every window was back") && $0.contains(reason) }, "\(report.lines)")
    }

    private nonisolated static let named = "Terminal needs permission to move the windows of this application:\n  Notes\nAdd Terminal in System Settings > "
        + "Privacy & Security > System & App Protection Override, then run the command again.\nERR: 1001"

    /// Without the permission, it cannot have brought them back, so the missing list is wrong.
    @Test func c2_aMissingPermissionDoesNotExplainAMissingList() throws {
        let desk = FakeCrowd()
        desk.changeRun = { run, arguments in if arguments.isEmpty { run = Run(output: Self.named, status: 1, seconds: 3) } }
        let report = try check(desk)
        #expect(report.status == 1)
        #expect(report.lines.contains { $0.contains("brought back 200 windows, but gather-windows listed 0") }, "\(report.lines)")
    }

    /// It must end with 1 if it reports a problem.
    @Test(arguments: [named, "One application did not answer (Notes). ERR: 1009"])
    func c2_aProblemWithTheStatusZeroIsWrong(warning: String) throws {
        let desk = FakeCrowd()
        desk.warning = warning
        desk.changeRun = { run, arguments in if arguments.isEmpty { run.status = 0 } }
        let report = try check(desk)
        #expect(report.status == 1 && report.lines.contains { $0.contains("run 1 ended with 0, and its answer does not add up") }, "\(report.lines)")
    }

    private nonisolated static let generic = "Terminal needs permission to control other applications. Allow it in System Settings > "
        + "Privacy & Security > Device Control and Data Access, then run the command again. ERR: 1001"
    private nonisolated static let unchecked = "2 applications could not be checked.\nTo include them, add them for Terminal in System Settings > "
        + "Privacy & Security > System & App Protection Override and set them to Always.\nERR: 1010"

    /// Also if every window is back.
    @Test(arguments: [
        named, generic, unchecked, "One application window (Notes) may have moved. ERR: 1020",
        "Could not move one application window (Notes). Quit and reopen the application. ERR: 1011",
        "One application did not answer (Notes). ERR: 1009",
    ]) func c2_nothingIsHiddenWithoutThePermission(warning: String) throws {
        let desk = FakeCrowd()
        desk.changeRun = { run, arguments in
            if arguments.isEmpty { run = Run(output: run.output + "\n" + warning, status: 1, seconds: 3) }
        }
        let report = try check(desk)
        #expect(!desk.steps.contains { $0.hasPrefix("parktest") } && desk.steps.contains("gather "), "\(desk.steps)")
        #expect(report.status != 0 && report.lines.contains { $0.contains(["1009", "1011"].contains(warning.suffix(4)) ? "cannot move a window of: Notes" : "The terminal ") }, "\(report.lines)")
    }

    @Test func c2_anEmptyDryRunIsNoAnswer() throws {
        let desk = FakeCrowd()
        desk.changeRun = { run, _ in run = Run(output: "", status: 0, seconds: 0.5) }
        let report = try check(desk)
        #expect(report.status != 0 && desk.opened == 0 && !desk.steps.contains("gather "), "\(desk.steps)")
    }

    @Test(arguments: [CrowdFault.saysOneWithEveryWindowBack, .resizes, .movesTheOwnersWindow, .rescueNeverEnds])
    func c2_showsWhatGatherWindowsSaidIfSomethingWasWrong(fault: CrowdFault) throws {
        let desk = FakeCrowd()
        desk.fault = fault
        #expect(try check(desk).lines.contains { $0.hasPrefix("gather-windows said in run 1:") })
    }

    @Test func c2_showsTheOutputOfEveryRunThatEndedWithOne() throws {
        let desk = FakeCrowd()
        desk.movesPerRun = 90
        let lines = try check(desk).lines
        let said = lines.filter { $0.hasPrefix("gather-windows said in run ") }
        #expect(said.count == 2 && said.allSatisfy { $0.contains("\n    Ospark Test Windows: 90\n") }, "\(lines)")
        #expect(try !check(FakeCrowd()).lines.contains { $0.hasPrefix("gather-windows said") })
    }

    @Test func c8_anOutputWithATitleIsNotShown() throws {
        let desk = FakeCrowd()
        desk.fault = .rescuePrintsATitle
        desk.warning = "Some windows could not be checked. Run the command again. ERR: 1015"
        #expect(try !check(desk).lines.contains { $0.hasPrefix("gather-windows said") || $0.contains(marker) })
    }

    /// With the real words of `gather-windows`.
    @Test func c2_countsWhatGatherWindowsSaysIsLeft() {
        let name = "Ospark Test Windows"
        let output = """
            Moved 90 windows to the main display:
              \(name): 90
            [Skipped: 7 minimized, 0 fullscreen, 0 hidden]
            MSG: 1104
            Moved 2 windows, but they're not fully visible or have the wrong size:
              \(name): 2
            ERR: 1006
            Could not move 4 windows:
              Mail: 1
              \(name): 3
            ERR: 1007
            60 windows may not have moved in time. Run this again:
              \(name): 60
            ERR: 1008
            2 applications did not answer (Mail, \(name)). ERR: 1009
            Could not move one application window (\(name)). Quit and reopen the application. ERR: 1011
            Could not move 9 application windows (Mail). Quit and reopen the application. ERR: 1011
            5 application windows (\(name)) are now out of reach. Run the command again. ERR: 1014
            """
        let run = Run(output: output, status: 1, seconds: 8)
        #expect(run.unfinishedTestWindows(["Mail", name]) == 71)
        #expect(run.reasonsNotToCountTestWindows(["Mail", name]) == ["a test application that did not answer"])
        let one = "Moved one window, but it's not fully visible or has the wrong size:\n  \(name): 1\nERR: 1006"
        #expect(Run(output: one, status: 1, seconds: 8).unfinishedTestWindows([name]) == 1)
        let silent = "One application did not answer (\(name)). ERR: 1009"
        #expect(Run(output: silent, status: 1, seconds: 8).unfinishedTestWindows([name]) == 0)
        let invisible = "5 application windows (Mail, \(name)) may still be invisible. "
            + "Click each application in the Dock, then choose Window > Center in the menu bar. ERR: 1021"
        #expect(Run(output: invisible, status: 1, seconds: 8).unfinishedTestWindows(["Mail", name]) == 4)
    }

    /// Such a window can be back, but it is not in the list of the moved ones.
    @Test func c2_aWrongPositionExplainsAWindowThatIsNotListed() {
        let name = TestAppKind.windows.name
        let back = [Window(number: 1, pid: 1, application: name, isTest: true, isOnScreen: true, frame: .zero)]
        let center = "in the Dock, then choose Window > Center in the menu bar. ERR: 1021"
        for (line, count) in [
            ("One application window (\(name)) may still be invisible. Click \(name) \(center)", 1),
            ("2 application windows (Mail, \(name)) may still be invisible. Click each application \(center)", 1),
            ("One application window (Mail) may still be invisible. Click Mail \(center)", 0),
        ] {
            let run = Run(output: line, status: 1, seconds: 8)
            #expect(run.lists(back, ["Mail", name]) == (count == 1) && !run.lists(back + back, ["Mail", name]), "\(line)")
        }
    }

    /// It opens after the check has begun, and is too small for the checks of the window list.
    @Test func c2_looksAgainBeforeEachRescue() throws {
        for run in 1...2 {
            let desk = FakeCrowd()
            desk.movesPerRun = 90
            var dryRuns = 0
            desk.before = { desk, step in
                if step == "gather --dry-run" { dryRuns += 1 }
                guard step == "gather --dry-run", dryRuns == run + 1 else { return }
                desk.list?.append(
                    Window(
                        number: 9, pid: 1, application: "Notes", isTest: false, isOnScreen: true,
                        frame: CGRect(x: 4480, y: 300, width: 90, height: 40)))
            }
            let report = try check(desk)
            #expect(desk.steps.count { $0 == "gather " } == run - 1)
            #expect(report.lines.contains { $0.contains("out of reach: Notes.") } && report.status == 2, "\(report.lines)")
            #expect(desk.list?.last?.frame.minX == 4480)
        }
    }

    /// gather-windows only prints names, so nothing tells its window from the others.
    @Test func c2_nothingMovesWhileAnotherApplicationHasTheNameOfOurs() throws {
        for run in 0...1 {
            let desk = FakeCrowd()
            var dryRuns = 0
            desk.before = { desk, step in
                guard step == (run == 0 ? "wait" : "gather --dry-run"), desk.tests.isEmpty == false else { return }
                dryRuns += 1
                guard dryRuns == 1 else { return }
                desk.list?.append(
                    Window(
                        number: 9, pid: 1, application: TestAppKind.windows.name, isTest: false, isOnScreen: true,
                        frame: CGRect(x: 4480, y: 300, width: 90, height: 40)))
            }
            let report = try check(desk)
            #expect(!desk.steps.contains("gather ") && report.status == 2, "\(report.lines)")
            #expect(desk.list?.contains { $0.number == 9 && $0.frame.minX == 4480 } == true)
        }
    }

    /// One more than the test windows that are out of reach, or rows of another list.
    @Test(arguments: ["count", "list", "dialog", "another", "status", "status 2", "status 3"]) func c2_nothingMovesIfTheListIsNotAboutTheTestWindows(_ fault: String) throws {
        let desk = FakeCrowd()
        desk.changeRun = { run, arguments in
            guard arguments == ["--dry-run"], run.status == 1 else { return }
            let one = run.output.replacing("200 windows", with: "one window").replacing(": 200", with: ": 1")
            switch fault {
            case "count": run.output.replace("200", with: "201")
            case "list": run.output = run.output.replacing("Would move", with: "Moved").replacing("MSG: 1103", with: "MSG: 1104")
            // Neither is a reason to know of fewer.
            case "dialog": run.output = one + "\nCould not move one application dialog or panel (\(TestAppKind.windows.name)). ERR: 1013"
            case "another": run.output = one + "\nOne application did not answer (\(TestAppKind.frozen.name)). ERR: 1009"
            case "status": run.status = 0
            default: run.status = fault == "status 2" ? 2 : 3
            }
        }
        let report = try check(desk)
        let isStatus = fault.hasPrefix("status")
        // A wrong status is a fault of the command, whatever the list says.
        #expect(!desk.steps.contains("gather ") && report.status == (isStatus ? 1 : 2), "\(report.lines)")
        #expect(numbers("FAILED", in: report) == (isStatus ? [2] : []))
    }

    /// It says that nothing was lost, prints nothing, or lists one less or one more than came back.
    @Test(arguments: ["nothing lost", "nothing", "less", "more"]) func c2_aRescueMustListWhatItBrought(_ fault: String) throws {
        let desk = FakeCrowd()
        desk.changeRun = { run, arguments in
            guard arguments.isEmpty else { return }
            switch fault {
            case "nothing lost":
                run.output = "No windows out of reach on the visible Spaces. MSG: 1101"
            case "nothing": run.output = ""
            default: run.output.replace("200", with: fault == "less" ? "199" : "201")
            }
        }
        #expect(numbers("FAILED", in: try check(desk)) == [2])
    }

    /// One of the four test applications did not answer, so only its 50 windows can be missing in the list.
    @Test(arguments: [(150, 0), (149, 1)]) func c2_aSilentApplicationExcusesOnlyItsOwnWindows(listed: Int, status: Int32) throws {
        let desk = FakeCrowd()
        desk.changeRun = { run, arguments in
            guard arguments.isEmpty else { return }
            run.output = run.output.replacing("200", with: "\(listed)")
                + "\nOne application did not answer (\(TestAppKind.windows.name)). ERR: 1009"
            run.status = 1
        }
        let report = try check(desk)
        #expect(report.status == status && numbers("FAILED", in: report) == (status == 0 ? [] : [2]), "\(report.lines)")
    }

    /// A request of the first run takes effect after the second dry run, so the second run does not list that window.
    @Test func c2_aWindowThatComesBackBetweenTwoRunsIsNotCounted() throws {
        let desk = FakeCrowd()
        desk.movesPerRun = 120
        // The dry run itself still ends with a look at the windows.
        var looks: Int?
        desk.beforeList = { [unowned desk] in
            guard desk.steps.last == "gather --dry-run", desk.steps.contains("gather "), looks != 0 else { return }
            looks = (looks ?? 2) - 1
            guard looks == 0, let late = desk.tests.first(where: { $0.frame.minX > 4400 }) else { return }
            desk.change(late.number) { $0.frame.origin.x = 100 }
        }
        let report = try check(desk)
        #expect(looks == 0 && report.status == 0, "\(report.lines)")
    }

    /// The real run would then find nothing to do, and pass.
    @Test func c2_aDryRunThatMovesTheTestWindowsIsAFailure() throws {
        let desk = FakeCrowd()
        desk.changeRun = { [unowned desk] _, arguments in
            guard arguments == ["--dry-run"] else { return }
            for window in desk.tests where window.frame.minX > 4400 { desk.change(window.number) { $0.frame.origin.x = 100 } }
        }
        let report = try check(desk)
        #expect(!desk.steps.contains("gather ") && numbers("FAILED", in: report).contains(2), "\(report.lines)")
    }

    @Test func c2_aRescueMustSayWhatItMoved() throws {
        let desk = FakeCrowd()
        desk.changeRun = { run, arguments in
            guard arguments.isEmpty else { return }
            run.output = run.output.replacing("Moved", with: "Would move").replacing("MSG: 1104", with: "MSG: 1103")
        }
        #expect(numbers("FAILED", in: try check(desk)).contains(2))
    }

    @Test func c2_aRescueWithAnUnfinishedListProvesNothing() throws {
        let desk = FakeCrowd()
        desk.movesPerRun = 90
        desk.changeRun = { run, arguments in
            if arguments == [] { run.output = run.output.replacing("\nERR: 1008", with: "") }
        }
        let report = try check(desk)
        #expect(numbers("FAILED", in: report).contains(2) && report.lines[1].contains("its answer does not add up"), "\(report.lines)")
        #expect(desk.steps.count { $0 == "gather " } == 1)
    }

    @Test func c2_noticesThatASmallWindowOfTheOwnerMoved() throws {
        let desk = FakeCrowd()
        desk.fault = .movesTheOwnersWindow
        desk.change(1) { $0.frame.size = CGSize(width: 90, height: 40) }
        let report = try check(desk)
        #expect(numbers("FAILED", in: report) == [2, 5])
        #expect(report.lines[1].contains("Notes, window 1 of process 1: 100,100 90 x 40 to 103,100 90 x 40"), "\(report.lines)")
        #expect(!desk.steps.contains { $0.hasPrefix("parktest") })
    }

    /// It was closed or on another Space before the run, and `gather-windows` caught it.
    @Test(arguments: [false, true]) func c2_reportsTheOldPlaceOfASmallWindowThatWasNotInView(isElsewhere: Bool) throws {
        let desk = FakeCrowd()
        desk.list?.append(
            Window(
                number: 9, pid: 1, application: "Notes", isTest: false, isOnScreen: false,
                frame: CGRect(x: 4480, y: 300, width: 90, height: 40)))
        if isElsewhere { desk.elsewhere = [9] }
        desk.before = { desk, step in
            if step == "gather " { desk.change(9) { $0.isOnScreen = !isElsewhere; $0.frame.origin = CGPoint(x: 0, y: 30) } }
        }
        let report = try check(desk)
        #expect(report.status == 1)
        #expect(report.lines[1].contains("Notes, window 9 of process 1: 4480,300 90 x 40 to 0,30 90 x 40"), "\(report.lines)")
    }

    /// Its application opened it at another place. From then on, it must stay there.
    @Test(arguments: [false, true]) func c2_aWindowThatOpensDuringADryRunIsNoFailure(movesLater: Bool) throws {
        let desk = FakeCrowd()
        desk.list?.append(
            Window(
                number: 9, pid: 1, application: "Notes", isTest: false, isOnScreen: false,
                frame: CGRect(x: 100, y: 300, width: 300, height: 200)))
        desk.before = { desk, step in
            if step == "gather --dry-run" { desk.change(9) { ($0.isOnScreen, $0.frame.origin.x) = (true, 500) } }
            if movesLater, step == "close" { desk.change(9) { $0.frame.origin.x = 600 } }
        }
        let report = try check(desk)
        #expect(numbers("FAILED", in: report) == (movesLater ? [5] : []), "\(report.lines)")
        #expect(report.lines[3].contains("Notes, window 9 of process 1: 500,300 300 x 200 to 600,300 300 x 200") == movesLater, "\(report.lines)")
    }

    // MARK: 8

    @Test func c8_knowsAnApplicationThatWasOpenOnlyForAMoment() throws {
        let desk = FakeCrowd()
        desk.notOrdinary = [9]
        desk.before = { desk, step in
            if step == "parktest apps --all --put-back" {
                desk.extraLine = "One application window stays in view, because it is not ordinary or could not be identified (Updater). MSG: 2110"
                desk.list?.append(
                    Window(
                        number: 9, pid: 9, application: "Updater", isTest: false, isOnScreen: true,
                        frame: CGRect(x: 100, y: 800, width: 90, height: 40)))
            }
            if step == "parktest", desk.now > .seconds(30) { desk.list?.removeAll { $0.number == 9 } }
        }
        let report = try check(desk)
        #expect(report.status == 0 && report.lines.contains { $0.contains("(Updater)") }, "\(report.lines)")
    }

    /// It could be the title of a window of the owner, which the check cannot know.
    @Test func c8_anUnknownLineIsNeverRepeated() throws {
        let desk = FakeCrowd()
        desk.extraLine = "Private budget draft"
        desk.changeRun = { run, arguments in if arguments.isEmpty { run.output += "\nPrivate budget draft" } }
        desk.warning = "One application window (Notes) is now out of reach. Run the command again. ERR: 1014"
        let report = try check(desk)
        #expect(!(report.lines + desk.said).contains { $0.contains("budget") }, "\(report.lines)")
        // The answer of gather-windows is then not understood, so the rescue counts as failed.
        #expect(numbers("not run", in: report) == [8] && numbers("FAILED", in: report) == [2] && report.status == 1, "\(report.lines)")
        let line = try #require(report.lines.first { $0.contains(" 8. ") })
        // The dry run at the start and the one before the rescue come first.
        #expect(line.contains("run 3 printed 1 line") && line.contains("run 4 printed 1 line"), "\(line)")
        #expect(report.lines.contains { $0.contains("  One application window (Notes) is now out of reach. Run the command again. ERR: 1014") })
        #expect(report.lines.contains { $0.contains("Right moved and was put back") })
    }

    // MARK: Faults

    nonisolated static let faults: [(CrowdFault, Set<Int>)] = [
        (.dryRunMovesTheOwnersWindow, [2, 5]), (.losesAWindow, [2]), (.saysZeroWithWindowsLeft, [2]), (.namesTooFew, [2]),
        (.neverFinishesTheRescue, [2]), (.resizes, [2]), (.movesTheOwnersWindow, [2, 5]), (.rescueNeverEnds, [2]),
        (.saysOneWithEveryWindowBack, [2]), (.rescuePrintsATitle, [2, 8]),
        (.leavesATestWindowOut, [3]), (.hidesOneLess, [3]), (.overlooksAWindow, [3]), (.leavesAPieceInView, [3]), (.showsAWindowForAMoment, [3]),
        (.hidesTooShortly, [3]), (.doesNotReturnATestWindow, [3]), (.returnsTwoPointsOff, [3]), (.returnsAnotherSize, [3]),
        (.doesNotReturnTheOwnersWindow, [3, 5]), (.parktestCrashes, [3, 5]), (.parktestEndsLate, [3]),
        (.parktestIsSlow, [3]), (.parktestPrintsATitle, [8]),
        (.leavesTheParkingDisplay, [5]), (.leavesADisplayMoved, [5]), (.leavesAnotherRefreshRate, [5]), (.swapsTwoDisplays, [5]),
        (.movesAWindowElsewhere, [5]), (.movesTheTerminal, [5]), (.leavesATestApplication, [5]),
    ]

    @Test(arguments: faults) func theRightCheckFails(fault: CrowdFault, expected: Set<Int>) throws {
        let desk = FakeCrowd()
        desk.fault = fault
        desk.elsewhere = [3]
        let report = try check(desk)
        #expect(numbers("FAILED", in: report) == expected, "\(report.lines)")
        #expect(report.status == 1)
        #expect(!(report.lines + desk.said).contains { $0.contains(marker) })
        #expect(desk.tests.isEmpty)
    }

    @Test func everyFaultIsTried() {
        #expect(Set(Self.faults.map(\.0)) == Set(CrowdFault.allCases))
    }

    // MARK: 3

    /// `parktest` returns the window, which then leaves by itself, before the others are back.
    private func moveItself(_ desk: FakeCrowd, _ number: Int = 1, to place: CGPoint, line: String?) {
        let earlier = desk.before
        var home: CGRect?
        var wasHidden = false
        desk.before = { desk, step in
            earlier(desk, step)
            let frame = desk.list?.first { $0.number == number }?.frame
            if step == "parktest apps --all --put-back" { (home, desk.extraDetail) = (frame, line) }
            guard step == "parktest", let home else { return }
            if frame != home { wasHidden = true } else if wasHidden { desk.change(number) { $0.frame.origin = place } }
        }
    }

    private func line(_ place: String, of application: String = "Notes", window: Int = 1) -> String {
        "\(application) moved its window \(window) back by itself 5 times, so it was left there. It is in view at \(place) points."
    }

    /// Across two displays. The line can be one point off.
    @Test(arguments: ["(2500, 100), 800 x 600", "(2501, 99.5), 800 x 600"])
    func c3_aWindowThatKeepsMovingItselfIsNoFailure(place: String) throws {
        let desk = FakeCrowd()
        moveItself(desk, to: CGPoint(x: 2500, y: 100), line: line(place))
        let report = try check(desk)
        #expect(report.status == 0, "\(report.lines)")
        let text = "Notes, window 1 of process 1: 100,100 800 x 600 to 2500,100 800 x 600, moved itself, and is in view"
        #expect(report.lines[2].hasPrefix("passed  3.") && report.lines[2].contains(text), "\(report.lines)")
        #expect(report.lines[3].hasPrefix("passed  5.") && report.lines[3].contains(text), "\(report.lines)")

        // `parktest` prints it if there is no log.
        let withoutLog = FakeCrowd()
        withoutLog.leavesALog = false
        moveItself(withoutLog, to: CGPoint(x: 2500, y: 100), line: line(place))
        #expect(try check(withoutLog).status == 0)
    }

    @Test func c3_anyOtherWindowThatIsNotBackIsAFailure() throws {
        let right = "(2500, 100), 800 x 600"
        let cases: [(String?, CGPoint)] = [
            (nil, CGPoint(x: 2500, y: 100)),
            (line(right, of: "Mail"), CGPoint(x: 2500, y: 100)),
            (line(right, window: 9), CGPoint(x: 2500, y: 100)),
            (line("(2502, 100), 800 x 600"), CGPoint(x: 2500, y: 100)),
            (line("(2500, 100), 800 x 602"), CGPoint(x: 2500, y: 100)),
            // Past the right edge of the last display.
            (line("(3800, 100), 800 x 600"), CGPoint(x: 3800, y: 100)),
        ]
        for (line, place) in cases {
            let desk = FakeCrowd()
            moveItself(desk, to: place, line: line)
            let report = try check(desk)
            #expect(numbers("FAILED", in: report) == [3, 5], "\(line ?? "no line"): \(report.lines)")
            #expect(report.lines.contains { $0.contains("1 window did not return") })
        }
    }

    @Test func c8_aLogThatNobodyCanReadProvesNothing() throws {
        let desk = FakeCrowd()
        desk.canReadTheLog = false
        let report = try check(desk)
        #expect(numbers("not run", in: report) == [8] && numbers("FAILED", in: report) == [], "\(report.lines)")
    }

    /// No first line, no result, the result of another run, or cut off in the middle of a line. Or `parktest` says so.
    @Test(arguments: ["", "start", "end", "heading", "status", "cut", "1016"]) func c8_aLogThatIsNotWholeProvesNothing(_ part: String) throws {
        let desk = FakeCrowd()
        desk.changeParktest = { result in
            guard case .text(var text) = result.log else { return }
            switch part {
            case "": text = ""
            case "start": text.replace("ospark log", with: "log")
            case "end": text = text.components(separatedBy: "Result,")[0]
            case "heading": text = text.components(separatedBy: "Result,")[0] + "Result, with exit status 1:\n"
            case "status": text.replace("exit status 1", with: "exit status 0")
            case "cut": text.removeLast()
            default: result.run.output += "\nThe log of this run is not complete: Main ERR: 1016"
            }
            result.log = .text(text)
        }
        let report = try check(desk)
        #expect(numbers("not run", in: report) == [8] && numbers("FAILED", in: report) == [], "\(report.lines)")
    }

    /// `parktest` says that it has no log, but a file is there. Or its output is cut off, and the log is there.
    @Test(arguments: ["log", "output"]) func c8_doesNotTrustWhatItCouldNotRead(_ part: String) throws {
        let desk = FakeCrowd()
        desk.changeParktest = { result in
            if part == "output" { result.run.outputIsComplete = false } else {
                result.run.output += "\nThe log could not be written in Main ERR: 1017"
                result.log = .unreadable
            }
        }
        let report = try check(desk)
        #expect(numbers("not run", in: report).contains(8), "\(report.lines)")
    }

    /// Every window is back, but the file would stop the next test.
    @Test(arguments: [true, nil] as [Bool?]) func c5_savedPositionsAreNoPass(_ isSaved: Bool?) throws {
        let desk = FakeCrowd()
        desk.before = { desk, step in if step.hasPrefix("parktest ") { desk.parktestHasSavedPositions = isSaved } }
        let report = try check(desk)
        #expect(numbers(isSaved == true ? "FAILED" : "not run", in: report) == [5] && report.status != 0, "\(report.lines)")
    }

    @Test func c8_aTitleInTheLogIsAFailure() throws {
        let desk = FakeCrowd()
        desk.logsATitle = true
        let report = try check(desk)
        #expect(numbers("FAILED", in: report) == [8], "\(report.lines)")
    }

    /// Its name could be a title.
    @Test func c3_aLineWithAnUnknownNameExcusesNothing() throws {
        let desk = FakeCrowd()
        moveItself(desk, to: CGPoint(x: 2500, y: 100), line: line("(2500, 100), 800 x 600", of: "Private"))
        let report = try check(desk)
        #expect(numbers("FAILED", in: report) == [3, 5] && !report.lines.contains { $0.contains("Private") }, "\(report.lines)")
    }

    @Test func c3_aTestWindowMustReturn() throws {
        let desk = FakeCrowd()
        moveItself(desk, 100, to: CGPoint(x: 500, y: 500), line: line("(500, 500), 300 x 200", of: "Ospark Test Windows", window: 100))
        let report = try check(desk)
        #expect(numbers("FAILED", in: report) == [3], "\(report.lines)")
    }

    /// Two of one application at the same place.
    @Test(arguments: [[1], [9], [1, 1], [1, 9]]) func c3_oneLineExcusesOneWindow(named: [Int]) throws {
        let desk = FakeCrowd()
        desk.list?.append(
            Window(
                number: 9, pid: 1, application: "Notes", isTest: false, isOnScreen: true,
                frame: CGRect(x: 200, y: 200, width: 800, height: 600)))
        let place = CGPoint(x: 2500, y: 100)
        let text = named.map { line("(2500, 100), 800 x 600", window: $0) }.joined(separator: "\n")
        moveItself(desk, 1, to: place, line: text)
        moveItself(desk, 9, to: place, line: text)
        let report = try check(desk)
        #expect(numbers("FAILED", in: report) == (named == [1, 9] ? [] : [3, 5]), "\(report.lines)")
        #expect(report.lines.contains { $0.contains("1 window did not return") } == (named != [1, 9]))
    }

    @Test func c5_aWindowThatMovedItselfMustThenStay() throws {
        let desk = FakeCrowd()
        moveItself(desk, to: CGPoint(x: 2500, y: 100), line: line("(2500, 100), 800 x 600"))
        let earlier = desk.before
        desk.before = { desk, step in
            earlier(desk, step)
            if step == "close" { desk.change(1) { $0.frame.origin.x = 2400 } }
        }
        let report = try check(desk)
        #expect(numbers("FAILED", in: report) == [5], "\(report.lines)")
    }

    /// The window is at 2500 after criterion 3, and maybe somewhere else right before the crash test.
    @Test(arguments: [
        // Where it was before the crash
        (true, true, 1, 2500.0, 2500.0, "passed"), (true, true, 1, 2450, 2450, "passed"),
        // Elsewhere, but in view
        (true, true, 1, 2500, 2400, "not run"), (true, true, 1, 2450, 2500, "not run"),
        // As at the start
        (true, true, 1, 2500, 100, "passed"),
        // Past an edge, without a crash test, never excused, and another window
        (true, true, 1, 2500, 3800, "FAILED"), (true, false, 1, 2500, 2400, "FAILED"),
        (false, true, 1, 100, 2400, "FAILED"), (true, true, 2, 900, 200, "FAILED"),
    ])
    func c5_afterTheCrashTestItMustBeWhereItWasBefore(
        isExcused: Bool, isRunByHand: Bool, number: Int, before: Double, after: Double, result: String
    ) throws {
        let desk = FakeCrowd()
        if isExcused { moveItself(desk, to: CGPoint(x: 2500, y: 100), line: line("(2500, 100), 800 x 600")) }
        let report = try keepOpen(desk) { wait in
            if wait == 1 { desk.change(number) { $0.frame.origin.x = before } }
            if isRunByHand {
                if wait == 10 { desk.hideForACrash() }
                if wait == 100 { desk.crash() }
                if wait == 200 { desk.restore() }
            }
            if wait == 201 { desk.change(number) { $0.frame.origin.x = after } }
        }
        #expect(report.lines[4].hasPrefix(result) && report.lines[4].contains(" 5. "), "\(report.lines)")
        let isMissing = (isRunByHand ? [] : [4]) + (result == "not run" ? [5] : [])
        #expect(numbers("not run", in: report) == Set(isMissing))
        if result == "not run" {
            #expect(report.lines[4].contains(
                "Notes, window 1 of process 1: \(Int(before)),100 800 x 600 before the crash test to \(Int(after)),100 800 x 600. "
                    + "Compare this with the line \"moved its window 1 back by itself\" in the log of parktest restore"), "\(report.lines)")
            #expect(!report.lines[4].contains("moved itself, and is in view") && report.status == 2)
        }
    }

    /// A first `parktest` by hand ended normally, but left the window somewhere else.
    @Test func c5_onlyThePlaceBeforeTheFirstParktestByHandCounts() throws {
        let desk = FakeCrowd()
        moveItself(desk, to: CGPoint(x: 2500, y: 100), line: line("(2500, 100), 800 x 600"))
        let report = try keepOpen(desk) { wait in
            if wait == 10 || wait == 60 { desk.hideForACrash() }
            if wait == 30 {
                desk.change(1) { $0.frame.origin.x = 2400 }
                desk.restore()
            }
            if wait == 40 { (desk.parkingDisplay, desk.parktestPids) = (nil, []) }
            if wait == 100 { desk.crash() }
            if wait == 200 { desk.restore() }
        }
        #expect(numbers("not run", in: report).contains(5), "\(report.lines)")
    }

    @Test func c3_namesEveryWindowThatDidNotReturn() throws {
        let desk = FakeCrowd()
        desk.fault = .returnsTwoPointsOff
        let report = try check(desk)
        #expect(report.lines.contains { $0.contains("  Ospark Test Windows, window 100 of process 100: 30,60 300 x 200 to 30,62 300 x 200") }, "\(report.lines)")
        #expect(report.lines.contains { $0.contains("1 window did not return") })
    }

    @Test func c3_showsWhyParktestDidNotStart() throws {
        let desk = FakeCrowd()
        desk.before = { desk, step in
            if step.hasPrefix("parktest") { desk.refusal = "One application did not answer (Slack). ERR: 1009" }
        }
        let report = try check(desk)
        #expect(report.status == 2)
        #expect(report.lines.contains("  One application did not answer (Slack). ERR: 1009"), "\(report.lines)")
        // What was completed before keeps its result and its times.
        #expect(numbers("passed", in: report) == [1, 2, 5])
        #expect(numbers("not run", in: report) == [3, 6, 8])
        #expect(report.lines[1].contains("200 of 200 back, run 1 took 3.3 s"), "\(report.lines)")
        #expect(report.lines[4].contains("before 800 MB, with the windows open 900 MB"), "\(report.lines)")
    }

    @Test func c3_parktestGetsTheTimeThatTheWindowsStayHiddenOnTop() throws {
        let desk = FakeCrowd(try Settings(json: Data(#"{ "parking.timeHidden": 30, "check.parktestTime": 100 }"#.utf8)))
        let report = try check(desk)
        #expect(desk.parktestLimit == .seconds(130))
        #expect(report.status == 0, "\(report.lines)")
        #expect(report.lines.suffix(3) == [
            "Changed settings:", "  parking.timeHidden: 30 s, default 20 s", "  check.parktestTime: 100 s, default 600 s",
        ])
    }

    /// Even though `parktest` announces fewer windows.
    @Test(arguments: [CrowdFault.overlooksAWindow, .hidesOneLess]) func c3_namesAWindowThatStayedInView(fault: CrowdFault) throws {
        let desk = FakeCrowd()
        desk.fault = fault
        let report = try check(desk)
        #expect(report.lines[2].contains("only 200 of 201 windows were hidden at the same time"), "\(report.lines)")
        #expect(report.lines.contains("  Notes, window 1 of process 1: 100,100 800 x 600"))
    }

    /// The check had too few looks to know how long the windows were hidden.
    @Test func c3_isNotRunIfTheTimeIsNotCertain() throws {
        let desk = FakeCrowd()
        desk.canLook = { Int($0.inSeconds) % 4 == 0 }
        let report = try check(desk)
        #expect(numbers("not run", in: report) == [3] && report.status == 2, "\(report.lines)")
        #expect(report.lines[2].contains("too far apart") && report.lines[2].contains("201 windows, 200"), "\(report.lines)")
    }

    /// `parktest` can end between two looks.
    @Test func c3_looksOnceMoreAfterParktestHasEnded() throws {
        let desk = FakeCrowd()
        desk.canLook = { $0 < .seconds(45) }
        let report = try check(desk)
        #expect(report.status == 0 && !report.lines[2].contains("not measured"), "\(report.lines)")
    }

    @Test func c3_dialogsAndTheTerminalStay() throws {
        let desk = FakeCrowd()
        desk.notOrdinary = [1]
        let report = try check(desk)
        #expect(report.status == 0 && report.lines[2].contains("200 windows, 200 of them test windows"), "\(report.lines)")
    }

    /// It was moved after the check had begun.
    @Test func c3_hidesNothingIfATerminalWindowLiesAcrossTwoDisplays() throws {
        let desk = FakeCrowd()
        var moves = 0
        desk.before = { desk, step in
            if step == "move" { moves += 1 }
            if moves == 3 { desk.change(2) { $0.frame.origin.x = 2500 } }
        }
        let report = try check(desk)
        #expect(report.lines.contains { $0.hasPrefix("Not wholly on one display: Terminal") }, "\(report.lines)")
        #expect(!desk.steps.contains { $0.hasPrefix("parktest") })
    }

    /// Such as a floating panel. An overlay is not reported by its application, and nobody could move it.
    @Test(arguments: [[9], nil, []] as [Set<Int>?], [2500.0, 100]) func c3_hidesNothingIfAPanelCouldBeMovedByMacOS(
        reported: Set<Int>?, x: Double
    ) throws {
        let desk = FakeCrowd()
        desk.list?.append(
            Window(
                number: 9, pid: 1, application: "Notes", isTest: false, isOnScreen: true,
                frame: CGRect(x: x, y: 300, width: 700, height: 200)))
        desk.notOrdinary = [9]
        desk.reported[1] = .some(reported)
        let report = try check(desk)
        let isRefused = x == 2500 && reported != []
        #expect(desk.steps.contains { $0.hasPrefix("parktest") } == !isRefused, "\(report.lines)")
        #expect(report.status == (isRefused ? 2 : 0))
        #expect(
            report.lines.contains {
                $0.hasPrefix("Not wholly on one display: Notes, window 9 of process 1, 2500,300 700 x 200.")
            } == isRefused)
    }

    /// `parktest` hides and returns it.
    @Test func c3_anOrdinaryWindowMayLieAcrossTwoDisplays() throws {
        let desk = FakeCrowd()
        desk.change(1) { $0.frame.origin.x = 2500 }
        desk.reported[1] = [1]
        let report = try check(desk)
        #expect(report.status == 0, "\(report.lines)")
    }

    @Test func c3_hidesNothingIfItCannotKnowWhatToExpect() throws {
        for (reason, prepare) in [
            ("Notes did not say which windows it has", { $0.silent = [1] }), ("application that runs this command", { $0.terminalPid = nil }),
        ] as [(String, (FakeCrowd) -> Void)] {
            let desk = FakeCrowd()
            prepare(desk)
            let report = try check(desk)
            #expect(report.status == 2 && report.lines.contains { $0.contains(reason) }, "\(report.lines)")
            #expect(!desk.steps.contains { $0.hasPrefix("parktest") })
        }
    }

    @Test func c3_namesEachOfTwoWindowsOfOneApplication() throws {
        let desk = FakeCrowd()
        desk.list?.append(
            Window(
                number: 9, pid: 1, application: "Notes", isTest: false, isOnScreen: true,
                frame: CGRect(x: 200, y: 200, width: 500, height: 400)))
        desk.before = { desk, step in
            if step == "parktest", desk.now > .seconds(30) { desk.list?.removeAll { $0.number == 1 || $0.number == 9 } }
        }
        let lines = try check(desk).lines
        #expect(lines.contains { $0.contains("2 windows did not return") }, "\(lines)")
        #expect(lines.contains("  Notes, window 1 of process 1: 100,100 800 x 600, and no longer in view"))
        #expect(lines.contains("  Notes, window 9 of process 1: 200,200 500 x 400, and no longer in view"))
    }

    /// `parktest` hides small ordinary windows too, and counts them.
    @Test func c3_countsSmallWindowsToo() throws {
        let desk = FakeCrowd()
        desk.list?.append(
            Window(
                number: 9, pid: 1, application: "Notes", isTest: false, isOnScreen: true,
                frame: CGRect(x: 100, y: 800, width: 90, height: 40)))
        let report = try check(desk)
        #expect(report.status == 0, "\(report.lines)")
        #expect(report.lines[2].contains("202 windows, 200 of them test windows"))
    }

    @Test func c3_aSmallHelperThatClosesDoesNotSpoilTheTimes() throws {
        let desk = FakeCrowd()
        desk.list?.append(
            Window(
                number: 9, pid: 2, application: "Terminal", isTest: false, isOnScreen: true,
                frame: CGRect(x: 100, y: 800, width: 90, height: 40)))
        desk.before = { desk, step in if step == "parktest" { desk.list?.removeAll { $0.number == 9 } } }
        let report = try check(desk)
        #expect(report.status == 0 && report.lines[2].contains("returned in 10.1 s"), "\(report.lines)")
    }

    @Test func c3_isNotEndedByForce() throws {
        let desk = FakeCrowd()
        desk.fault = .parktestEndsLate
        desk.lateTimes = 3
        var openWhenSaid: [Int] = []
        desk.before = { desk, step in
            if step == "parktest", desk.said.last?.hasPrefix("parktest still runs") == true { openWhenSaid.append(desk.tests.count) }
        }
        let report = try check(desk)
        let said = desk.said.filter { $0.hasPrefix("parktest still runs") }
        #expect(said.count == 3 && said[0].contains("0 windows are still hidden, and the parking display is still there"), "\(said)")
        #expect(openWhenSaid == [200, 200])
        #expect(desk.steps.last == "close" && desk.tests.isEmpty)
        #expect(report.lines[2].contains("took longer than 5 minutes to end after it was asked to stop"), "\(report.lines)")
    }

    // MARK: 4

    /// Runs the check with `--keep-open`, and `step` with the count of each wait after that.
    private func keepOpen(_ desk: FakeCrowd, _ step: @escaping (Int) -> Void) throws -> CheckReport {
        var waits = 0
        let earlier = desk.before
        desk.before = { desk, now in
            earlier(desk, now)
            guard now == "wait", desk.said.contains(where: { $0.contains("stay open for the crash test") }), !desk.wasStopped else { return }
            waits += 1
            step(waits)
            if waits == 1000 { desk.pressCtrlC() }
        }
        return try check(desk, ["--keep-open"])
    }

    @Test(arguments: [0, 1]) func c4_judgesTheCrashTestUntilCtrlC(missing: Int) throws {
        let desk = FakeCrowd()
        let report = try keepOpen(desk) { wait in
            if wait == 10 { desk.hideForACrash() }
            if wait == 100 { desk.crash() }
            if wait == 200 { desk.restore(allBut: missing) }
        }
        #expect(numbers("FAILED", in: report) == (missing == 0 ? [] : [4]), "\(report.lines)")
        #expect(report.status == (missing == 0 ? 0 : 1))
        #expect(report.lines[3].contains("\(200 - missing) of 200 test windows were in their places before Ctrl-C"), "\(report.lines)")
        #expect(report.lines.contains("  Ospark Test Windows, window 100 of process 100: 30,60 300 x 200 to 32,60 300 x 200") == (missing == 1))
        #expect(desk.said.last?.hasPrefix("The crash was seen") == true)
        #expect(desk.said.dropLast().last == "All 200 test windows are hidden. You can end parktest by force now.")
        #expect(desk.said.count { $0.hasPrefix("All 200") } == 1)
        let said = try #require(desk.said.last { $0.contains("stay open") })
        #expect(said.contains("passed  3.") && said.contains("Ctrl-C") && !said.contains(" 4. ") && !said.contains(" 5. "))
        #expect(said.contains("Follow the steps in docs/testing.md"))
    }

    @Test func c4_failsIfNotEveryWindowWasHiddenOrRestored() throws {
        let half = FakeCrowd()
        #expect(numbers("FAILED", in: try keepOpen(half) { wait in
            if wait == 10 {
                half.hideForACrash()
                half.change(100) { $0.frame.origin = CGPoint(x: 0, y: 30) }
            }
            if wait == 100 { half.crash() }
            if wait == 200 { half.restore() }
        }) == [4])
        #expect(!half.said.contains { $0.hasPrefix("All ") })
        let saved = FakeCrowd()
        #expect(numbers("FAILED", in: try keepOpen(saved) { wait in
            if wait == 10 { saved.hideForACrash() }
            if wait == 100 { saved.crash() }
            if wait == 200 {
                saved.restore()
                saved.parktestHasSavedPositions = true
            }
        }) == [4, 5])
        let unknown = FakeCrowd()
        #expect(numbers("not run", in: try keepOpen(unknown) { wait in
            if wait == 10 { unknown.hideForACrash() }
            if wait == 100 { unknown.crash() }
            if wait == 200 {
                unknown.restore()
                unknown.parktestHasSavedPositions = nil
            }
        }) == [4, 5])
    }

    /// On a line of its own, so that it can be pasted.
    private func commands(in text: String) -> Int {
        text.split(separator: "\n").count { $0 == "  '/my tools/parktest' restore" }
    }

    @Test func printsACommandThatWorksEverywhere() throws {
        let early = FakeCrowd()
        early.parktestHasSavedPositions = true
        #expect(commands(in: try check(early).lines.joined(separator: "\n")) == 1)

        let late = FakeCrowd()
        late.fault = .parktestEndsLate
        late.extraLine = "One application window did not return (Notes). Run \"parktest restore\", then \"gather-windows\" if it is still missing. ERR: 2048"
        late.before = { desk, step in if step == "close" { desk.parktestHasSavedPositions = true } }
        var lines = try check(late).lines
        #expect(commands(in: lines.joined(separator: "\n")) == 1, "\(lines)")
        #expect(late.said.contains { commands(in: $0) == 1 && $0.contains("pkill") }, "\(late.said)")
        #expect(lines.contains { $0.contains("Run '/my tools/parktest' restore, then") }, "\(lines)")

        // Also if macOS gives no window list at the end.
        let blind = FakeCrowd()
        blind.before = { desk, step in if step == "close" { (desk.parktestHasSavedPositions, desk.listFails) = (true, true) } }
        lines += try check(blind).lines
        #expect(commands(in: lines.joined(separator: "\n")) == 2, "\(lines)")

        let crash = FakeCrowd()
        lines += try keepOpen(crash) { wait in
            if wait == 10 { crash.hideForACrash() }
            if wait == 100 { crash.crash() }
            if wait == 200 { crash.restore() }
        }.lines
        #expect(crash.said.last.map(commands) == 1)
        for text in lines + early.said + late.said + blind.said + crash.said {
            // The title of criterion 4 names it too, but tells nobody to run it.
            #expect(!text.lowercased().contains("run \"parktest restore\""), "\(text)")
        }
    }

    /// Without a crash, or if `parktest` ended by itself, the test did not take place.
    @Test(arguments: [false, true]) func c4_isNotRunWithoutACrash(endsNormally: Bool) throws {
        let desk = FakeCrowd()
        let report = try keepOpen(desk) { wait in
            guard endsNormally else { return }
            if wait == 10 { desk.hideForACrash() }
            if wait == 100 {
                desk.restore()
                desk.parktestHasSavedPositions = true
                desk.parkingDisplay = nil
            }
            // One window is still saved, so parktest ends as it does after a failed return.
            if wait == 110 { desk.parktestPids = [] }
            if wait == 120 { desk.parktestHasSavedPositions = false }
        }
        #expect(!desk.said.contains { $0.hasPrefix("The crash was seen") })
        #expect(numbers("not run", in: report) == [4] && report.status == 2, "\(report.lines)")
        #expect(numbers("passed", in: report) == [1, 2, 3, 5, 6, 8])
    }

    @Test(arguments: [50, 200]) func c4_isNotRunIfTheTestApplicationsCloseThemselves(closed: Int) throws {
        let desk = FakeCrowd()
        let report = try keepOpen(desk) { wait in
            if wait == 10 { desk.hideForACrash() }
            if wait == 100 { desk.crash() }
            if wait == 200 { desk.restore() }
            if wait == 300 { desk.list?.removeAll { $0.isTest && $0.number < 100 + closed } }
        }
        #expect(numbers("not run", in: report) == [4] && report.status == 2, "\(report.lines)")
        #expect(report.lines[3].contains("\(closed) test windows were closed before Ctrl-C"), "\(report.lines)")
    }

    /// The next look already shows `parktest restore`, which has the same name.
    @Test func c4_aPromptRestoreDoesNotHideTheCrash() throws {
        let desk = FakeCrowd()
        let report = try keepOpen(desk) { wait in
            if wait == 10 { desk.hideForACrash() }
            if wait == 100 {
                desk.crash()
                desk.parktestPids = [501]
            }
            if wait == 105 {
                desk.restore()
                desk.parktestPids = []
            }
        }
        #expect(report.status == 0 && desk.said.count { $0.hasPrefix("The crash was seen") } == 1, "\(report.lines)")
    }

    /// The windows can be one point away from where the check put them, and `parktest` saves where they are.
    @Test(arguments: [(-2, 1), (1, 0), (2, 1)]) func c4_comparesWithThePlacesBeforeTheCrashTest(offset: Int, status: Int32) throws {
        let desk = FakeCrowd()
        let report = try keepOpen(desk) { wait in
            if wait == 5 { desk.change(100) { $0.frame.origin.x = 31 } }
            if wait == 10 { desk.hideForACrash() }
            if wait == 100 { desk.crash() }
            if wait == 200 {
                desk.restore()
                desk.change(100) { $0.frame.origin.x = CGFloat(31 + offset) }
            }
        }
        #expect(report.status == status, "\(report.lines)")
    }

    @Test func c4_anOldLookIsNoResult() throws {
        let desk = FakeCrowd()
        let report = try keepOpen(desk) { wait in
            if wait == 10 { desk.hideForACrash() }
            if wait == 100 { desk.crash() }
            if wait == 200 { desk.restore() }
            if wait == 900 { desk.listFails = true }
        }
        #expect(report.lines[3].hasPrefix("not run 4.") && report.lines[3].contains("no window list"), "\(report.lines)")
        #expect(report.status == 2)
    }

    @Test func c4_tellsACrashFromAnOrdinaryEnd() {
        func crashes(_ looks: [(Int?, Set<Int32>?)]) -> Bool {
            var watch = CrashWatch()
            return looks.contains { watch.note(hidden: $0.0, running: $0.1) }
        }
        #expect(crashes([(0, []), (5, [1]), (5, [1]), (0, [])]))
        #expect(crashes([(5, [1, 2]), (5, [1]), (0, [3])]))
        #expect(!crashes([(5, [1, 2]), (5, [1])]))
        #expect(!crashes([(5, [1]), (0, [1]), (0, [])]))
        // Nobody saw whether it returned the windows.
        #expect(!crashes([(5, [1]), (nil, [1]), (0, [])]))
        #expect(!crashes([(5, [1]), (0, nil), (5, [1])]))
        // The next try is a new one.
        #expect(crashes([(5, [1]), (0, [1]), (0, []), (5, [2]), (0, [])]))
    }

    /// One look without an answer from macOS in between does not matter.
    @Test func c4_aMissingWindowListIsNoLook() throws {
        let desk = FakeCrowd()
        var kept: [Window]?
        let report = try keepOpen(desk) { wait in
            if wait == 10 { desk.hideForACrash() }
            if wait == 100 { desk.crash() }
            if wait == 200 { desk.restore() }
            if wait == 990 { (kept, desk.list) = (desk.list, nil) }
            if wait == 995 { desk.list = kept }
        }
        #expect(report.status == 0, "\(report.lines)")
    }

    // MARK: 5

    /// Before each step, and during every wait.
    @Test(arguments: ["open", "move", "gather ", "wait"], 1...3)
    func c5_ctrlCEndsTheCheckAtEveryStep(step: String, time: Int) throws {
        let desk = FakeCrowd()
        var count = 0
        desk.before = { desk, now in
            if now == step { count += 1 }
            if now == step, count == time { desk.pressCtrlC() }
        }
        let report = try check(desk)
        guard count >= time else { return }
        #expect(desk.tests.isEmpty)
        #expect(report.status == 2, "\(report.lines)")
        #expect(report.lines.contains("The check was stopped early."), "\(report.lines)")
        guard desk.steps.contains("open") else { return #expect(report.lines.contains("No test window was opened and nothing was moved.")) }
        #expect(numbers("passed", in: report).contains(5) && numbers("not run", in: report).isSuperset(of: [3, 6, 8]))
        #expect(!desk.steps.contains { $0.hasPrefix("parktest") } || step == "wait")
    }

    @Test(arguments: [0, 50, 250, 420]) func c5_ctrlCWhileWindowsAreHiddenReturnsThemFirst(look: Int) throws {
        let desk = FakeCrowd()
        var looks = 0
        desk.before = { desk, step in
            guard step == "parktest" else { return }
            looks += 1
            if looks > look { desk.isStopping = true }
        }
        let report = try check(desk)
        #expect(report.status == 2, "\(report.lines)")
        // The memory too, if every window was hidden by then.
        #expect(numbers("passed", in: report).subtracting([6]) == [1, 2, 5])
        #expect(desk.list?.first?.frame.origin == CGPoint(x: 100, y: 100))
    }

    @Test func c5_aMissingResolutionAtTheEndIsNotAChange() throws {
        let desk = FakeCrowd()
        desk.before = { desk, step in if step == "parktest", desk.now > .seconds(30) { desk.refreshRates[1] = nil } }
        let report = try check(desk)
        #expect(numbers("not run", in: report) == [5] && numbers("FAILED", in: report) == [], "\(report.lines)")
    }

    /// Macs can give two equal displays the same identifier.
    @Test func c5_comparesTheDisplaysOneByOne() {
        func display(_ identity: String, _ x: CGFloat, _ rate: Double = 60) -> DisplayState {
            DisplayState(
                identity: identity, frame: CGRect(x: x, y: 0, width: 100, height: 50),
                mode: DisplayState.Mode(pixels: CGSize(width: 200, height: 100), refreshRate: rate), isMirror: false)
        }
        let start = [display("a", 0), display("a", 100), display("b", 200)]
        #expect([start[2], start[1], start[0]].changes(since: start) == [])
        #expect([start[0], start[1], display("b", 200, 50)].changes(since: start) == [
            "a physical display went from 200,0 100 x 50, 200 x 100 pixels, 60 Hz to 200,0 100 x 50, 200 x 100 pixels, 50 Hz"
        ])
        #expect([start[0], start[2]].changes(since: start).first?.hasSuffix("to not connected") == true)
        #expect((start + [display("c", 300)]).changes(since: start).count == 1)
        #expect([display("b", 0), display("a", 100), display("a", 200)].changes(since: start).count == 2)
    }

    @Test func c5_nothingMoreRunsOnceTheDisplaysChanged() throws {
        let desk = FakeCrowd()
        desk.before = { desk, step in if step == "gather " { desk.screens.removeLast() } }
        let report = try check(desk)
        #expect(report.lines.contains { $0.contains("The displays changed") })
        #expect(!desk.steps.contains { $0.hasPrefix("parktest") })
        #expect(numbers("FAILED", in: report) == [5])
    }

    @Test func c5_opensNothingIfItCannotRun() throws {
        let long = try Settings(json: Data(#"{ "parking.timeHidden": 3600 }"#.utf8))
        let reasons: [(String, Settings, (FakeCrowd) -> Void)] = [
            ("OmniWM is running", Settings(), { $0.windowManagers = [.omniWM] }),
            ("OmniSpaceWM is running", Settings(), { $0.windowManagers = [.omniSpaceWM] }),
            ("needs permission to control other applications", Settings(), { $0.isTrusted = false }),
            ("already running", Settings(), { $0.alreadyRuns = true }),
            ("no window list", Settings(), { $0.list = nil }),
            ("out of reach: Notes.", Settings(), { $0.change(1) { $0.frame.origin.x = 4450 } }),
            ("saved positions. First run:\n  '/my tools/parktest' restore", Settings(), { $0.parktestHasSavedPositions = true }),
            // Before any advice that could close a window.
            ("saved positions. First run:\n  '/my tools/parktest' restore", long, {
                $0.parktestHasSavedPositions = true
                $0.change(1) { $0.frame.origin.x = 4450 }
            }),
            ("not known whether an earlier parktest left saved positions. To see why, run:\n  '/my tools/parktest' restore", Settings(), {
                $0.parktestHasSavedPositions = nil
            }),
            ("out of reach: Mail.", Settings(), { $0.refusal = "Would move one window to the main display:\n  Mail: 1\nMSG: 1103" }),
            ("an answer from, or cannot move a window of: Mail", Settings(), { $0.refusal = "One application did not answer (Mail). ERR: 1009" }),
            ("Not wholly on one display: Terminal, window 2 of process 2, 2500,100 800 x 600", Settings(), {
                $0.change(2) { $0.frame.origin.x = 2500 }
            }),
            ("did not give the resolution", Settings(), { $0.refreshRates[1] = nil }),
            ("close themselves after 4200 s", long, { _ in }),
        ]
        for (reason, settings, prepare) in reasons {
            let desk = FakeCrowd(settings)
            prepare(desk)
            let report = try check(desk)
            #expect(report.lines.first?.contains(reason) == true, "\(reason): \(report.lines)")
            #expect(report.status == 2 && desk.opened == 0 && desk.said.isEmpty)
            #expect(report.lines.contains("No test window was opened and nothing was moved."))
        }
    }

    @Test func c5_aTestApplicationThatDoesNotAnswerEndsTheCheck() throws {
        let desk = FakeCrowd()
        desk.doesNotMove = true
        #expect(try check(desk).status == 2)
        #expect(desk.tests.isEmpty)
    }

    // MARK: 6

    @Test(arguments: 0..<3) func c6_isNotRunIfAnyMemoryIsUnknown(missing: Int) throws {
        let desk = FakeCrowd()
        desk.memory[missing] = nil
        let report = try check(desk)
        #expect(report.status == 2)
        #expect(numbers("not run", in: report) == [6] && numbers("FAILED", in: report) == [], "\(report.lines)")
        #expect(report.lines[4].contains("not measured") && report.lines[4].contains("00 MB"))
    }

    // MARK: 7

    /// A good run on the desk has other lines too.
    @Test func c7_theStepsSayWhichLinesMustPass() throws {
        let lines = try check(FakeCrowd()).lines
        #expect(lines.contains("parktest said:") && lines.contains("0 failed, 0 not run"))
        #expect(lines.contains { $0.contains("Right moved and was put back") })
        let project = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let steps = try String(contentsOf: project.appending(path: "docs/testing.md"), encoding: .utf8)
        for text in [
            "\n5. Go on only if every numbered line begins with `passed`, the count at the end is `0 failed, 0 not run`, "
                + "and your windows are where they were. ",
            "`parktest said:` that the U32J59x moved and was put back. That is no failure. "
                + "Otherwise stop here and keep the output.\n6. Do the same with `--windows 100`, "
                + "and check the same things.",
        ] {
            #expect(steps.contains(text), "\(text)")
        }
    }
}
