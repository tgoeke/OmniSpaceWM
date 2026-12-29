import CoreGraphics
import Foundation
import OmniSpaceParkCore
import Testing

@testable import OmniSpaceParkSettings
@testable import OmniSpaceParkTrial

/// No test here starts the program or adds a display. `FakeTrialMac` stands in for GitHub's Mac.
@MainActor @Suite struct TrialTests {
    private static let hosted = ["GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted"]
    private static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func run(_ mac: FakeTrialMac) -> [DisplayTrial.Answer] { DisplayTrial(on: mac, limits: .init(Settings())).run() }
    private func text(_ path: String) throws -> String { try String(contentsOf: Self.root.appending(path: path), encoding: .utf8) }

    // MARK: Only on GitHub's Macs

    private struct Machine {
        let environment: [String: String]
        let isVirtual: Bool
    }

    /// The last one is what our own virtual Mac says.
    private static let otherMachines = [
        Machine(environment: [:], isVirtual: false), Machine(environment: hosted, isVirtual: false),
        Machine(environment: [:], isVirtual: true), Machine(environment: ["CI": "true"], isVirtual: true),
        Machine(environment: ["GITHUB_ACTIONS": "true"], isVirtual: true),
        Machine(environment: ["RUNNER_ENVIRONMENT": "github-hosted"], isVirtual: true),
        Machine(environment: ["GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "GitHub-hosted"], isVirtual: true),
        Machine(environment: ["GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "self-hosted"], isVirtual: true),
    ]

    @Test func everyOtherMacIsRefusedBeforeAnythingIsMade() {
        for machine in Self.otherMachines {
            var said: [String] = []
            let status = DisplayTrial.start(
                on: GitHubsMac(machine.environment, virtualMachine: machine.isVirtual),
                settings: {
                    Issue.record("It read the settings: \(machine)")
                    return Settings()
                },
                say: { said.append($0) },
                mac: { _, _ in
                    Issue.record("It went on: \(machine)")
                    return FakeTrialMac()
                })
            #expect(status == 2 && said == [DisplayTrial.refused], "\(machine)")
        }
    }

    @Test func gitHubsMacIsAccepted() {
        let mac = FakeTrialMac()
        let status = DisplayTrial.start(
            on: GitHubsMac(Self.hosted, virtualMachine: true), settings: { Settings() }, say: { _ in Issue.record("It refused") },
            mac: { _, _ in mac })
        #expect(status == 0 && mac.requests.first == "add PA32QCV")
    }

    /// The program itself is never started by a test, so this reads how it begins.
    @Test func theProgramAsksFirstAndNobodyElseAddsDisplays() throws {
        let main = try text("Sources/ospark-display-trial/main.swift")
        let code = main.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.hasPrefix("//") && !$0.hasPrefix("import ") }
        #expect(Array(code.prefix(3)) == ["exit(", "DisplayTrial.start(", "on: GitHubsMac(), settings: { SettingsFile.fromStarter().settings }, say: { sayLast($0, to: STDOUT_FILENO) },"])
        let real = try text("Sources/ospark-display-trial/RunningTrialMac.swift")
        #expect(real.matches(of: /\binit\(/).count == 1 && real.contains("init(_: GitHubsMac, _ settings: Settings)"))

        let sources = Self.root.appending(path: "Sources")
        var users: [String] = []
        for path in try FileManager.default.subpathsOfDirectory(atPath: sources.path) where path.hasSuffix(".swift") {
            if try String(contentsOf: sources.appending(path: path), encoding: .utf8).contains("CVirtualDisplay(") { users.append(path) }
        }
        #expect(users.sorted() == ["OmniSpaceParkMac/RunningParkingMac.swift", "ospark-display-trial/RunningTrialMac.swift"])
    }

    // MARK: The desk

    @Test func theDeskIsAsInTheTestedConfigurations() {
        let desk = TrialDisplay.desk
        #expect(desk.map { "\($0.name) \($0.frame.size.text) \(scaleText($0.scale))" } == [
            "PA32QCV 3360 x 1890 2x", "TYPE-C 3360 x 1890 2x", "U32J59x 2160 x 3840 1x", "LG Ultra HD 1692 x 3008 2x",
        ])
        for displays in [desk, TrialDisplay.changingPlaces(desk)] {
            for (index, display) in displays.enumerated() {
                for other in displays[(index + 1)...] { #expect(display.frame.intersection(other.frame).isEmpty, "\(display.name), \(other.name)") }
            }
        }
        let changed = TrialDisplay.changingPlaces(desk).map(\.frame)
        #expect(changed[2].minX == desk[0].frame.maxX && changed[3].maxX == desk[0].frame.minX)
        #expect(changed[..<2] == desk.map(\.frame)[..<2])
    }

    @Test func everyDifferenceIsNamed() {
        let wanted = TrialDisplay.desk[3]
        #expect(wanted.differences(from: FakeTrialMac.state(1, wanted.frame, scale: 2).state) == [])
        var other = FakeTrialMac.state(1, CGRect(x: 3360, y: 0, width: 1504, height: 2672), scale: 1).state
        other.isMirror = true
        #expect(wanted.differences(from: other) == [
            "wanted at (3360, -1079), is at (3360, 0)", "wanted 1692 x 3008 points, has 1504 x 2672", "wanted 2x, has 1x",
            "shows the same as another display",
        ])
    }

    // MARK: The answers

    @Test func everythingWorks() {
        let mac = FakeTrialMac()
        #expect(run(mac) == [.works, .works, .works, .works])
        #expect(mac.requests == [
            "add PA32QCV", "add TYPE-C", "add U32J59x", "add LG Ultra HD", "positions", "remove LG Ultra HD", "add LG Ultra HD", "positions",
            "positions", "open the window", "move to TYPE-C", "move to PA32QCV", "move to U32J59x", "move to LG Ultra HD",
            "close the test application",
        ] + mac.requests.suffix(4))
        #expect(Set(mac.requests.suffix(4)) == Set(TrialDisplay.desk.map { "remove \($0.name)" }))
        #expect(mac.displays.map(\.id) == [1])
        #expect(mac.lines.suffix(5) == [
            "Results", "1. One virtual display: works", "2. The four displays of the desk: works", "3. Displays that come and go: works",
            "4. A real window: works",
        ])
        // The time until macOS reported it, and not until it was certain.
        #expect(mac.lines.contains("macOS listed it after 0.3 s.") && mac.lines.contains("It was gone after 0.3 s."), "\(mac.lines)")
        #expect(mac.lines.contains("  PA32QCV: at (0, 0), 3360 x 1890 points, 2x, main"))
    }

    @Test(arguments: [true, false])
    func itStopsIfOneDisplayDoesNotWork(isRefused: Bool) {
        let mac = FakeTrialMac()
        if isRefused { mac.refused = ["PA32QCV"] } else { mac.neverListed = ["PA32QCV"] }
        let reason = isRefused ? "PA32QCV was not added: macOS refused the resolution" : "macOS did not list PA32QCV within 10 seconds"
        let rest = DisplayTrial.Answer.notTried("one display does not work")
        #expect(run(mac) == [.doesNotWork([reason]), rest, rest, rest])
        #expect(!mac.requests.contains("add TYPE-C") && !mac.requests.contains("open the window"))
        #expect(mac.requests.contains("remove PA32QCV") == !isRefused)
        #expect(mac.lines.contains("1. One virtual display: does not work") && mac.lines.contains("   - \(reason)"))
        #expect(mac.lines.last == "4. A real window: not tried, because one display does not work")
    }

    @Test func aMissingDisplayIsNamedAndTheRestIsNotTried() {
        let mac = FakeTrialMac()
        mac.refused = ["U32J59x"]
        let rest = DisplayTrial.Answer.notTried("U32J59x is missing")
        #expect(run(mac) == [.works, .doesNotWork(["U32J59x was not added: macOS refused the resolution"]), rest, rest])
        #expect(mac.requests.contains("add LG Ultra HD") && mac.displays.map(\.id) == [1])
    }

    @Test func aMissingResolutionIsChosen() {
        let mac = FakeTrialMac()
        mac.startsWithoutDoubling = true
        #expect(run(mac) == [.works, .works, .works, .works])
        #expect(mac.requests.contains("resolution of TYPE-C") && !mac.requests.contains("resolution of U32J59x"))
    }

    @Test func aResolutionThatMacOSDoesNotOfferIsADifference() {
        let mac = FakeTrialMac()
        mac.startsWithoutDoubling = true
        mac.offersNoDoubling = true
        mac.remembersPlaces = true
        let answers = run(mac)
        let differences = ["PA32QCV", "TYPE-C", "LG Ultra HD"].map { "\($0): wanted 2x, has 1x" }
        #expect(answers == [.works, .doesNotWork(differences), .works, .works], "The scale says nothing about coming and going")
        #expect(mac.lines.contains("Everything is as it was before."))
        // The displays did move, so the log has the time.
        #expect(mac.lines.count { $0 == "Done after 0.3 s." } == 2 && !mac.lines.contains { $0.hasPrefix("Not every") })
        #expect(mac.lines.contains("macOS did not change the resolution: it offers only 3360 x 1890 at 1x"))
    }

    @Test func positionsThatMacOSRefusesOrChangesAreNamed() {
        let refusing = FakeTrialMac()
        refusing.refusesPositions = true
        guard case .doesNotWork(let reasons) = run(refusing)[1] else { Issue.record("The positions count"); return }
        #expect(reasons.first == "macOS did not change the positions: CGError 1001" && reasons.count > 1)

        let changing = FakeTrialMac()
        changing.movesElsewhere = ["TYPE-C"]
        #expect(run(changing)[1] == .doesNotWork(["TYPE-C: wanted at (0, -1890), is at (0, -1850)"]))
        #expect(changing.lines.contains("  - TYPE-C: wanted at (0, -1890), is at (0, -1850)"))
        #expect(changing.lines.contains("Not every display is in its place after 10 seconds. The last change came after 0.3 s."))
    }

    @Test func aDisplayThatStaysIsNamed() {
        let mac = FakeTrialMac()
        mac.staysListed = true
        #expect(run(mac)[2] == .doesNotWork([
            "macOS still listed LG Ultra HD after 15 seconds", "It was not tried whether the portrait displays can change places",
        ]))
        #expect(mac.lines.contains("macOS still listed one after 15 seconds."))
    }

    @Test func aDisplayThatDoesNotComeBackIsNamed() {
        let mac = FakeTrialMac()
        mac.comesOnlyOnce = ["LG Ultra HD"]
        #expect(run(mac)[2] == .doesNotWork([
            "LG Ultra HD was not added: macOS refused the resolution", "It was not tried whether the portrait displays can change places",
        ]))
    }

    /// The question before names it, so this one must not take it for a known difference.
    @Test func aDisplayThatDisappearsAfterItWasAddedIsMissing() {
        let mac = FakeTrialMac()
        mac.at["Arranging the displays as on the desk."] = { $0.lose("U32J59x") }
        let rest = DisplayTrial.Answer.notTried("U32J59x is missing")
        #expect(run(mac) == [.works, .doesNotWork(["U32J59x: missing"]), rest, rest])
    }

    /// The second question must not say that it works and the third one take the loss for known.
    @Test func aDisplayThatDisappearsBetweenTwoQuestionsCounts() {
        let mac = FakeTrialMac()
        mac.at["  Everything is as wanted."] = { mac in
            mac.at["  Everything is as wanted."] = nil
            mac.lose("GitHub's display")
        }
        // After the LG Ultra HD came back, and after the change of places.
        #expect(run(mac)[1...2] == [.works, .doesNotWork(["GitHub's display: missing", "GitHub's display: missing"])])
    }

    @Test func withoutTheDisplayInTheMiddleNoSideIsMeasured() {
        let mac = FakeTrialMac()
        mac.movesElsewhere = ["PA32QCV"]
        #expect(run(mac)[2] == .notMeasured(["PA32QCV was not in its place before, so the change of places was not measured"]))
    }

    private static let changePlaces = "U32J59x and LG Ultra HD change places."
    private static func notOnItsSide(_ name: String) -> String {
        "\(name) was not on its side of PA32QCV before, so its change of place was not measured"
    }

    @Test func aPortraitDisplayThatDisappearsBeforeTheChangeIsNamed() {
        let mac = FakeTrialMac()
        mac.at[Self.changePlaces] = { $0.lose("U32J59x") }
        #expect(run(mac)[2] == .notMeasured([Self.notOnItsSide("U32J59x")]))
        #expect(mac.lines.contains("  - U32J59x: missing"))
    }

    @Test func aPortraitDisplayThatIsAlreadyInItsNewPlaceIsNotMeasured() {
        let mac = FakeTrialMac()
        mac.at[Self.changePlaces] = { $0.put("U32J59x", at: CGPoint(x: 3360, y: -1890)) }
        #expect(run(mac)[2] == .notMeasured([Self.notOnItsSide("U32J59x")]))
    }

    @Test func aDisplayThatIsGoneBeforeItsRemovalIsNotMeasured() {
        let mac = FakeTrialMac()
        mac.at["Removing LG Ultra HD."] = { $0.lose("LG Ultra HD") }
        #expect(run(mac)[2] == .notMeasured(["LG Ultra HD was already missing, so the removal was not measured"]))
        #expect(!mac.lines.contains { $0.hasPrefix("It was gone after") })
    }

    @Test func aDisplayThatMovesOnlyUpOrDownDidNotChangePlaces() {
        let mac = FakeTrialMac()
        mac.at[Self.changePlaces] = { $0.put("U32J59x", at: CGPoint(x: 3360, y: -1800)) }
        #expect(run(mac)[2] == .notMeasured([Self.notOnItsSide("U32J59x")]))
    }

    @Test func aRemovalWithoutAReadingBeforeIsNotMeasured() {
        let mac = FakeTrialMac()
        mac.staysListed = true
        mac.at["Removing LG Ultra HD."] = { mac in
            mac.cannotList = true
            mac.failsUntil = mac.awake + .seconds(12)
        }
        guard case .notMeasured = run(mac)[2] else { Issue.record("It counts as a failed removal"); return }
    }

    @Test func aDisplayThatComesBackDuringItsRemovalIsNotMeasured() {
        let mac = FakeTrialMac()
        mac.staysListed = true
        mac.at["Removing LG Ultra HD."] = { mac in
            let displays = mac.displays
            mac.lose("LG Ultra HD")
            mac.after { mac.displays = displays }
        }
        #expect(run(mac)[2] == .notMeasured([
            "LG Ultra HD was already missing, so the removal was not measured", "It was not tried whether the portrait displays can change places",
        ]))
    }

    @Test func aSecondDisplayThatDisappearsIsNotHiddenByTheFirst() {
        let mac = FakeTrialMac()
        mac.displays.append(FakeTrialMac.state(2, CGRect(x: 1024, y: 0, width: 1024, height: 768)))
        mac.at["Arranging the displays as on the desk."] = { $0.lose("GitHub's display") }
        mac.at[Self.changePlaces] = { mac in mac.after { mac.lose("GitHub's second display") } }
        #expect(run(mac)[1...2] == [.doesNotWork(["GitHub's display: missing"]), .doesNotWork(["GitHub's display: missing"])])
    }

    @Test func theDisplayThatWasThereBeforeCountsToo() {
        let losing = FakeTrialMac(), moving = FakeTrialMac()
        losing.at["Arranging the displays as on the desk."] = { $0.lose("GitHub's display") }
        #expect(run(losing) == [.works, .doesNotWork(["GitHub's display: missing"]), .works, .works])
        moving.movesElsewhere = ["GitHub's display"]
        #expect(run(moving)[1] == .doesNotWork(["GitHub's display: wanted at (0, 1890), is at (0, 1930)"]))
    }

    @Test func aMacWhoseDisplaysCannotBeListedIsNotChanged() {
        let mac = FakeTrialMac()
        mac.cannotList = true
        #expect(run(mac) == Array(repeating: .notTried("macOS could not list the displays"), count: 4))
        #expect(mac.requests == ["close the test application"] && !mac.lines.contains { $0.hasPrefix("Displays at the start") })
    }

    @Test func aFailedLookIsRepeatedAndNotTakenForMissingDisplays() {
        let short = FakeTrialMac(), long = FakeTrialMac()
        short.cannotList = true
        short.failsUntil = .seconds(2)
        #expect(run(short) == [.works, .works, .works, .works])
        long.at["Arranging the displays as on the desk."] = { $0.cannotList = true }
        let unlisted = "macOS could not list the displays"
        #expect(run(long) == [.works, .notMeasured([unlisted]), .notTried(unlisted), .notTried(unlisted)])

        let first = FakeTrialMac()
        first.at["Adding PA32QCV."] = { $0.cannotList = true }
        #expect(run(first) == [.notMeasured([unlisted])] + Array(repeating: .notTried(unlisted), count: 3))
    }

    /// Otherwise, only the time limit of the workflow would end the run, without results.
    @Test func displaysThatNeverSettleDoNotHoldUpTheTrial() {
        let mac = FakeTrialMac()
        mac.neverSettles = true
        #expect(run(mac) == [.works, .works, .works, .works])
        #expect(mac.awake < .seconds(180) && mac.lines.contains("The displays were still changing after 11 seconds."), "\(mac.lines)")
        #expect(mac.lines.contains("macOS listed it after 0.3 s."))
    }

    // MARK: The window

    @Test func withoutThePermissionTheWindowIsNotMoved() {
        let mac = FakeTrialMac()
        mac.isTrusted = false
        #expect(run(mac)[3] == .doesNotWork(["The permission to control other applications (Accessibility) is missing, so the window was not moved"]))
        #expect(!mac.requests.contains { $0.hasPrefix("move") } && mac.requests.contains("close the test application"))
        #expect(mac.lines.contains("Permission to control other applications: no") && mac.lines.contains("The test window opened at (100, 100)."))
    }

    @Test func eachDisplayGetsItsOwnAnswer() {
        let mac = FakeTrialMac()
        mac.refusesToMove = ["TYPE-C"]
        #expect(run(mac)[3] == .doesNotWork(["TYPE-C: macOS did not move the window: the application did not answer. It is at (100, 100)"]))
        #expect(mac.requests.contains("move to LG Ultra HD"))
    }

    @Test func aWindowThatStaysIsNotTakenForMoved() {
        let mac = FakeTrialMac()
        mac.keepsWindow = true
        guard case .doesNotWork(let reasons) = run(mac)[3] else { Issue.record("It counts as moved"); return }
        #expect(reasons == ["TYPE-C", "U32J59x", "LG Ultra HD"].map { "\($0): the window did not move. It is at (100, 100)" }
            + ["PA32QCV: the window was already there, at (100, 100), so no move was measured"])
    }

    @Test func aFirstMoveThatMacOSIgnoresCounts() {
        let mac = FakeTrialMac()
        mac.keepsWindowOnce = true
        #expect(run(mac)[3] == .doesNotWork(["TYPE-C: the window did not move. It is at (100, 100)"]))
    }

    @Test func aWindowOnTwoDisplaysAtOnceIsNotMeasured() {
        let mac = FakeTrialMac()
        mac.at["The test window opened at (100, 100)."] = { $0.put("GitHub's display", at: CGPoint(x: 0, y: -1890)) }
        #expect(run(mac)[3] == .notMeasured(["TYPE-C: the window is at (200, -1690), but another display is there too"]))
        #expect(mac.lines.contains("4. A real window: not measured"))
    }

    /// It says nothing about moving a window. A display that does not come back is an answer to the question before.
    @Test func aDisplayThatIsMissingIsNoAnswerAboutTheWindow() {
        let before = FakeTrialMac(), meanwhile = FakeTrialMac(), refusing = FakeTrialMac()
        before.comesOnlyOnce = ["LG Ultra HD"]
        #expect(run(before)[3] == .notMeasured(["macOS does not list LG Ultra HD"]))
        meanwhile.at["TYPE-C: the window is there, at (200, -1690)."] = { $0.lose("U32J59x") }
        #expect(run(meanwhile)[3] == .notMeasured(["macOS does not list U32J59x"]))
        refusing.comesOnlyOnce = ["LG Ultra HD"]
        refusing.keepsWindowOnce = true
        #expect(run(refusing)[3] == .doesNotWork(["TYPE-C: the window did not move. It is at (100, 100)", "macOS does not list LG Ultra HD"]))
    }

    @Test func theWindowIsLookedForWhereTheDisplayIsNow() {
        let mac = FakeTrialMac()
        mac.at["The test window opened at (100, 100)."] = { $0.put("TYPE-C", at: CGPoint(x: 0, y: -3000)) }
        #expect(run(mac)[3] == .works)
        #expect(mac.lines.contains("TYPE-C: the window is there, at (200, -2800)."))
    }

    /// The window never gets to the display. The display gets to the window.
    @Test func displaysThatChangeDuringAMoveAreNotTakenForAMove() {
        let changed = "TYPE-C: the displays changed during the move, so it was not measured"
        let relocated = FakeTrialMac(), unread = FakeTrialMac(), back = FakeTrialMac()
        relocated.keepsWindowOnce = true
        relocated.onMove = { mac in
            mac.onMove = { _ in }
            mac.after {
                mac.put("TYPE-C", at: CGPoint(x: 0, y: -3000))
                mac.window?.origin = CGPoint(x: 100, y: -2900)
            }
        }
        #expect(run(relocated)[3] == .notMeasured([changed]))

        // As above, but macOS cannot list the displays meanwhile.
        unread.keepsWindowOnce = true
        unread.onMove = { mac in
            mac.onMove = { _ in }
            mac.window?.origin = CGPoint(x: 100, y: -2900)
            mac.cannotList = true
            mac.failsUntil = mac.awake + .seconds(1)
            mac.after { mac.put("TYPE-C", at: CGPoint(x: 0, y: -3000)) }
        }
        #expect(run(unread)[3] == .notMeasured([changed]))

        back.keepsWindowOnce = true
        back.onMove = { mac in
            mac.onMove = { _ in }
            mac.after { mac.put("TYPE-C", at: CGPoint(x: 0, y: -3000)) }
            mac.after(.seconds(1)) {
                mac.put("TYPE-C", at: CGPoint(x: 0, y: -1890))
                mac.window?.origin = CGPoint(x: 100, y: -1790)
            }
        }
        #expect(run(back)[3] == .notMeasured([changed]))
    }

    /// Both looks show the same, but macOS announced the state in between.
    @Test func aDisplayThatIsGoneForAMomentDuringAMoveIsNotMissed() {
        let mac = FakeTrialMac()
        mac.keepsWindowOnce = true
        mac.onMove = { mac in
            mac.onMove = { _ in }
            mac.after(.milliseconds(100)) { mac.announced = [mac.displays.filter { $0.frame.origin != CGPoint(x: 0, y: -1890) }] }
        }
        #expect(run(mac)[3] == .notMeasured(["TYPE-C: the displays changed during the move, so it was not measured"]))
    }

    @Test(arguments: [true, false])
    func aDisplayThatDisappearsDuringAMoveIsNoAnswerAboutTheWindow(isRefused: Bool) {
        let mac = FakeTrialMac()
        if isRefused { mac.at["The test window opened at (100, 100)."] = { $0.refusesToMove = ["TYPE-C"] } } else { mac.keepsWindowOnce = true }
        mac.onMove = { mac in
            mac.onMove = { _ in }
            mac.lose("TYPE-C")
        }
        #expect(run(mac)[3] == .notMeasured(["macOS does not list TYPE-C"]))
    }

    @Test func aWindowThatDisappearsDuringAMoveIsNotMeasured() {
        let mac = FakeTrialMac()
        mac.onMove = { $0.window = nil }
        let answers = run(mac)
        #expect(answers[3] == .notMeasured(["TYPE-C", "PA32QCV", "U32J59x", "LG Ultra HD"].map { "\($0): macOS does not list the window any more" }))
    }

    @Test(arguments: ["TYPE-C", "U32J59x", "LG Ultra HD"])
    func aWindowThatOpensSomewhereElseIsStillMovedToEachDisplay(name: String) {
        let mac = FakeTrialMac()
        mac.opensOn = name
        #expect(run(mac)[3] == .works)
        #expect(mac.requests.count { $0.hasPrefix("move to") } == 4)
    }

    @Test func aTestApplicationThatDoesNotOpenIsNamed() {
        let missing = FakeTrialMac(), slow = FakeTrialMac(), ending = FakeTrialMac()
        ending.testAppEnds = true
        #expect(run(ending)[3] == .doesNotWork(["The test application ended before its window opened"]))
        missing.hasTestApp = false
        slow.windowOpens = false
        #expect(run(missing)[3] == .doesNotWork(["The test application could not be started"]))
        #expect(run(slow)[3] == .doesNotWork(["The test window did not open within 10 seconds"]))
    }

    // MARK: The workflow

    /// Every answer that the program can give.
    @Test func theGuideNamesEveryAnswer() throws {
        let guide = try text("docs/display-trial.md")
        for answer in [DisplayTrial.Answer.works, .doesNotWork(["a"]), .notMeasured(["a"]), .notTried("a")] {
            let name = answer.text.prefix { $0 != "\n" && $0 != "," }
            #expect(guide.contains("`\(name)`"), "\(name)")
        }
    }

    /// With a mistake in them, the program would use the defaults.
    @Test func theSettingsInTheWorkflowAreValid() throws {
        let line = try #require(try text(".github/workflows/display-trial.yml").firstMatch(of: /OSPARK_SETTINGS: '(.*)'/))
        let settings = try Settings(json: Data(line.output.1.utf8))
        #expect(settings.time(.parkingDisplayAppears) == .seconds(30))
    }
}
