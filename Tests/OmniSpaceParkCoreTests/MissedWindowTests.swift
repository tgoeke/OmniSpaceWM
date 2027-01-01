import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

private let bothRuns = [[], ["--dry-run"]]
private let nothingLost = "No windows out of reach on the visible Spaces. MSG: 1101"
private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
private let lostDialog = "Could not move one application dialog or panel (Notes). ERR: 1013"
private let farAway = rect(9000, 0, 800, 600)

/// A window that is out of reach must never end in 1101.
@Suite struct MissedWindowTests {
    // MARK: Other layers

    /// 3 is the layer of a floating panel, and 8 that of a modal dialog.
    @Test(arguments: [3, 8], bothRuns) func namesALostDialogOnItsLayer(layer: Int, arguments: [String]) throws {
        for (place, offScreen) in [(lost, nil), (farAway, .outsideEveryDisplay)] as [(CGRect, FakeMac.OffScreen?)] {
            let mac = FakeMac()
            mac.add(notes, place, kind: .other, offScreen: offScreen, layer: layer)
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [lostDialog] && report.status == 1 && mac.requests.isEmpty, "\(report.text)")
        }
    }

    @Test(arguments: [3, 8, 25], bothRuns) func isSilentAboutOtherLayersWithoutAReason(layer: Int, arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, inView, kind: .other, layer: layer)
        mac.add(notes, lost, reported: false, layer: layer)
        mac.add(notes, farAway, reported: false, offScreen: .outsideEveryDisplay, layer: layer)
        mac.add(notes, farAway, reported: false, offScreen: .refused, layer: layer)
        mac.add(notes, lost, kind: .other, layer: layer, alpha: 0)
        // Such as the menu of a menu bar application.
        mac.add(notes, lost, kind: .other, layer: 25)
        #expect(try gather(arguments, on: mac).lines == [nothingLost])
    }

    /// An ordinary window can stay above all others.
    @Test(arguments: [3, 8, 25]) func movesAnOrdinaryWindowOnAnyLayer(layer: Int) throws {
        let mac = FakeMac()
        mac.add(notes, lost, layer: layer)
        mac.add(safari, inView, layer: layer)
        let report = try gather(on: mac)
        #expect(report.lines == ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"], "\(report.text)")
        #expect(mac.frames == [rect(0, 30, 800, 600), inView])
    }

    @Test func comparesTheTwoPlacesOnAnyLayer() throws {
        for givesNumbers in [true, false] {
            let mac = FakeMac(givesNumbers: givesNumbers)
            mac.change(mac.add(notes, inView, layer: 3)) { $0.listedAside = CGVector(dx: -900, dy: 0) }
            let report = try gather(["--dry-run"], on: mac)
            #expect(report.status == 1 && report.lines.contains(givesNumbers ? "MSG: 1103" : notChecked), "\(report.text)")
        }
    }

    @Test(arguments: [3, 8, 25]) func namesAWindowOnAnotherLayerThatWasLostDuringTheRun(layer: Int) throws {
        let mac = FakeMac()
        mac.add(safari, lost)
        mac.add(notes, inView, layer: layer)
        mac.afterFirstMove { $0.change(1) { $0.frame = lost } }
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.text.contains("(Notes) is now out of reach."), "\(report.text)")
    }

    /// macOS says at no look whether it is open.
    @Test(arguments: [0, 3, 8], bothRuns) func saysIfMacOSRefusesForAReportedWindow(layer: Int, arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, farAway, kind: .other, offScreen: .refused, layer: layer)
        #expect(try gather(arguments, on: mac).lines == [notChecked])
        // In reach, or minimized.
        let good = FakeMac()
        good.add(notes, inView, kind: .other, offScreen: .refused, layer: layer)
        good.add(notes, lost, kind: .minimized, offScreen: .refused, layer: 3)
        #expect(try gather(arguments, on: good).status == 0)
        // Apart.
        good.change(0) { $0.listedAside = CGVector(dx: -900, dy: 0) }
        #expect(try gather(arguments, on: good).lines.contains(notChecked))
    }

    /// Another window was just closing, so macOS is asked twice. It answers for the dialog only the first time.
    @Test func oneAnswerForAWindowIsEnough() throws {
        let mac = FakeMac()
        mac.add(notes, farAway, kind: .other, offScreen: .openButRefusedAtLook(3), layer: 3)
        mac.add(notes, farAway, reported: false, offScreen: .refusedAtLook(2))
        #expect(try gather(["--dry-run"], on: mac).lines == [lostDialog])
    }

    /// A menu bar application that does not answer is named only if something of it is out of reach.
    @Test(arguments: [3, 8]) func namesASilentHelperWithALostDialog(layer: Int) throws {
        let helper = app(4, "Helper", background: true)
        for (frame, isNamed) in [(lost, true), (inView, false)] {
            let mac = FakeMac(applications: [notes, helper], behaviors: [4: .frozen])
            mac.add(helper, frame, kind: .other, layer: layer)
            let report = try gather(on: mac)
            #expect(report.text.contains("did not answer (Helper). ERR: 1009") == isNamed && (report.status == 1) == isNamed, "\(report.text)")
        }
        let later = FakeMac(applications: [safari, helper], behaviors: [4: .frozen])
        later.add(safari, lost)
        later.add(helper, inView, kind: .other, layer: layer)
        later.afterFirstMove { $0.change(1) { $0.frame = lost } }
        #expect(try gather(on: later).text.contains("did not answer (Helper). ERR: 1009"))
    }

    // MARK: Between two lists

    /// It goes from beyond every display to the edge, where macOS lists it as on the screen, or back. Nobody notices what happens after the
    /// last list.
    @Test(arguments: [AppWindow.Kind.ordinary, .other, .fullscreen], bothRuns)
    func aWindowThatCrossesTheEdgeIsNotMissed(kind: AppWindow.Kind, arguments: [String]) throws {
        for isOnScreenFirst in [false, true] {
            var missed: [Int] = []
            var last = 0
            try atEachStep {
                let mac = FakeMac(applications: [notes])
                mac.add(notes, isOnScreenFirst ? lost : farAway, kind: kind, offScreen: isOnScreenFirst ? nil : .outsideEveryDisplay)
                return mac
            } change: {
                $0.change(0) {
                    ($0.isListed, $0.offScreen, $0.frame) = isOnScreenFirst ? (false, .outsideEveryDisplay, farAway) : (true, nil, lost)
                }
            } check: { mac, step in
                let report = try gather(arguments, on: mac)
                last = mac.steps
                if report.status == 0, mac.lostOnes == [0] { missed.append(step) }
            }
            #expect(missed.allSatisfy { $0 > last - 3 }, "\(missed) of \(last)")
        }
    }

    // MARK: Closed, but still listed

    /// The one that is reported gets the number of the other one, because its application gives none. It is gone at any later step.
    @Test(arguments: bothRuns) func aGuessedNumberHidesNoOtherWindow(arguments: [String]) throws {
        let changes: [@Sendable (inout FakeMac.Window) -> Void] = [{ $0.isClosed = true }, { $0.kind = .minimized }, { $0.kind = .fullscreen }]
        for change in changes {
            try atEachStep {
                let mac = FakeMac(applications: [notes], givesNumbers: false)
                mac.add(notes, lost, listed: false)
                mac.add(notes, lost, reported: false)
                return mac
            } change: { $0.change(0, change) } check: { mac, step in
                let report = try gather(arguments, on: mac)
                #expect(report.status == 1, "step \(step): \(report.text)")
            }
        }
    }

    /// The application is wrong, so its window is still there.
    @Test(arguments: bothRuns, [true, false]) func aWindowThatOnlyItsApplicationCallsClosedIsNamed(arguments: [String], givesNumbers: Bool) throws {
        for kind in [AppWindow.Kind.ordinary, .other] {
            try atEachStep {
                let mac = FakeMac(applications: [notes], givesNumbers: givesNumbers)
                mac.add(notes, lost, kind: kind)
                return mac
            } change: { $0.change(0) { $0.isClosedForApplication = true } } check: { mac, step in
                let report = try gather(arguments, on: mac)
                let isBack = mac.frames[0] != lost
                #expect(report.status == 1 || isBack, "step \(step): \(report.text)")
            }
        }
    }

    /// The list after that question is lost too, so nobody knows whether the window or another one is still there. Unless macOS gave all
    /// windows after it was minimized.
    @Test(arguments: bothRuns, [true, false]) func withoutAListAClosedWindowIsNotCalledGone(arguments: [String], givesNumbers: Bool) throws {
        let reads = Shared(0)
        try atEachStep {
            let mac = FakeMac(applications: [notes], givesNumbers: givesNumbers)
            mac.add(notes, lost)
            return mac
        } change: { mac in
            mac.change(0) { if givesNumbers { $0.isClosedForApplication = true } else { $0.kind = .minimized } }
            mac.loseLists()
            reads.value.withLock { $0 = mac.offScreenReads }
        } check: { mac, step in
            let report = try gather(arguments, on: mac)
            let isKnown = !givesNumbers && reads.value.withLock { $0 } == 1 && mac.offScreenReads == 2
            #expect(report.status == 1 || mac.frames[0] != lost || isKnown, "step \(step): \(report.text)")
        }
    }

    /// Without numbers, the reported one is first taken for the other one at its place, which then closes.
    @Test(arguments: [3, 8], bothRuns) func theLayerOfAWindowIsNotForgotten(layer: Int, arguments: [String]) throws {
        try atEachStep {
            let mac = FakeMac(applications: [notes], givesNumbers: false)
            mac.add(notes, lost, reported: false)
            mac.add(notes, lost, layer: layer)
            mac.beforeMoving { $0.change(1) { $0.isClosedForApplication = true } }
            return mac
        } change: { $0.change(0) { $0.isClosed = true } } check: { mac, step in
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1 || mac.frames[1] != lost, "step \(step): \(report.text)")
        }
    }

    /// macOS lists it a little longer than its application.
    @Test func aWindowThatIsJustClosingIsNotNamed() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.beforeMoving { mac in
            mac.change(0) { $0.isClosedForApplication = true }
            Thread.detachNewThread {
                Thread.sleep(forTimeInterval: 0.1)
                mac.change(0) { $0.isClosed = true }
            }
        }
        var limits = Limits(Settings())
        limits.settle = .zero
        #expect(try gather(on: mac, limits: limits).lines == [nothingLost])
    }

    // MARK: Fullscreen

    /// Nobody can see it there, and it is not moved.
    @Test(arguments: bothRuns) func saysIfAFullscreenWindowIsOutOfReach(arguments: [String]) throws {
        let mac = FakeMac(displays: desk + [parking])
        mac.add(notes, parking.frame, kind: .fullscreen)
        let report = try gather(arguments, on: mac)
        #expect(report.lines.contains(notChecked) && report.status == 1 && mac.requests.isEmpty, "\(report.text)")
        let good = FakeMac(applications: [notes, app(3, "Mail", hidden: true)])
        good.add(notes, right.frame, kind: .fullscreen)
        // A bar that its application calls fullscreen too.
        good.add(notes, rect(right.frame.minX, right.frame.minY - 41, right.frame.width, 41), kind: .fullscreen)
        good.add(app(3, "Mail"), lost, kind: .fullscreen)
        #expect(try gather(arguments, on: good).status == 0)
    }

    /// Only after the last question does nobody notice. `isInView`: it was in reach before.
    @Test(arguments: bothRuns, [false, true]) func aWindowThatBecomesFullscreenOutOfReachIsNotMissed(arguments: [String], isInView: Bool) throws {
        for place in [lost, parking.frame] where !isInView || place == parking.frame {
            var missed: [Int] = []
            var last = 0
            try atEachStep {
                let mac = FakeMac(displays: desk + [parking], applications: [notes])
                mac.add(notes, isInView ? inView : place)
                return mac
            } change: { $0.change(0) { ($0.kind, $0.frame) = (.fullscreen, place) } } check: { mac, step in
                let report = try gather(arguments, on: mac)
                last = mac.steps
                if report.status == 0, mac.lostOnes == [0] { missed.append(step) }
                // It is fullscreen, so its application is not named.
                if isInView { #expect(!report.text.contains("ERR: 1014"), "step \(step): \(report.text)") }
            }
            #expect(missed.allSatisfy { $0 > last - 3 }, "\(place): \(missed) of \(last)")
        }
    }

    /// Only one of its two places is out of reach.
    @Test(arguments: bothRuns) func saysIfOnePlaceOfAFullscreenWindowIsOutOfReach(arguments: [String]) throws {
        for (reported, aside, status) in [(6000.0, -6000.0, Int32(1)), (0, 6000, 1), (0, -20, 0)] {
            let mac = FakeMac(applications: [notes])
            mac.change(mac.add(notes, right.frame.offsetBy(dx: reported, dy: 0), kind: .fullscreen)) { $0.listedAside = CGVector(dx: aside, dy: 0) }
            let report = try gather(arguments, on: mac)
            #expect(report.status == status && report.lines.contains(notChecked) == (status == 1) && mac.requests.isEmpty, "\(report.text)")
        }
    }

    // MARK: Dialogs with two places

    @Test(arguments: [(inView, -900.0), (lost, -2000.0)], bothRuns) func namesADialogWithTwoPlaces(place: (CGRect, Double), arguments: [String]) throws {
        let mac = FakeMac()
        mac.change(mac.add(notes, place.0, kind: .other, layer: 3)) { $0.listedAside = CGVector(dx: place.1, dy: 0) }
        let report = try gather(arguments, on: mac)
        #expect(report.lines.count == 1 && report.lines[0].hasSuffix("ERR: 1021") && mac.requests.isEmpty, "\(report.text)")
    }

    /// Then nobody can say which window of the list it is.
    @Test(arguments: [(inView, -900.0), (lost, -2000.0)], bothRuns)
    func saysThatADialogWithoutANumberWasNotCompared(place: (CGRect, Double), arguments: [String]) throws {
        let mac = FakeMac(givesNumbers: false)
        mac.change(mac.add(notes, place.0, kind: .other, layer: 3)) { $0.listedAside = CGVector(dx: place.1, dy: 0) }
        #expect(try gather(arguments, on: mac).lines == [notChecked])
    }

    /// Its places agreed at first. So that can be a view of macOS.
    @Test func onlySaysThatADialogWasNotCheckedIfItWasRightAtFirst() throws {
        let mac = FakeMac()
        mac.add(notes, inView, kind: .other)
        mac.beforeLastList { $0.change(0) { $0.listedAside = CGVector(dx: -900, dy: 0) } }
        #expect(try gather(on: mac).lines == [notChecked])
    }

    @Test func aViewOfMacOSNamesNoDialog() throws {
        let mac = FakeMac()
        for application in [notes, safari, notes] { mac.add(application, inView, kind: .other) }
        for window in 0..<3 { mac.change(window) { $0.listedAside = CGVector(dx: -900, dy: 0) } }
        #expect(try gather(on: mac).lines == [notChecked])
    }

    /// It went back, is being dragged, or belongs to a hidden application.
    @Test(arguments: bothRuns) func isSilentAboutAGoodDialog(arguments: [String]) throws {
        let mail = app(3, "Mail", hidden: true)
        let mac = FakeMac(applications: [notes, safari, mail])
        for application in [notes, safari, mail] {
            mac.change(mac.add(application, inView, kind: .other)) { $0.listedAside = CGVector(dx: -900, dy: 0) }
        }
        mac.beforeMoving { $0.change(0) { $0.listedAside = .zero } }
        mac.change(1) { $0.movesOn = CGVector(dx: 1, dy: 0) }
        #expect(try gather(arguments, on: mac).lines == [nothingLost])
    }

    /// Its application was hidden at the start, and is in view at the first list or only at the last one.
    @Test(arguments: [AppWindow.Kind.ordinary, .other], bothRuns)
    func saysIfAWindowThatWasHiddenHasTwoPlaces(kind: AppWindow.Kind, arguments: [String]) throws {
        let mail = app(3, "Mail", hidden: true)
        for (isLate, aside, isNamed) in [(false, -900.0, true), (true, -900, true), (true, 0, false)] {
            let mac = FakeMac(applications: [notes, mail])
            mac.change(mac.add(mail, inView, kind: kind)) { $0.listedAside = CGVector(dx: aside, dy: 0) }
            if isLate { mac.beforeMoving { $0.show(mail) } } else { mac.show(mail) }
            let report = try gather(arguments, on: mac)
            #expect(report.lines.contains(notChecked) == isNamed && (report.status == 1) == isNamed && mac.requests.isEmpty, "\(report.text)")
        }
    }

    /// It is no news that it is out of reach.
    @Test(arguments: [0, 3], bothRuns) func aWindowThatWasHiddenAndLostIsNotCalledNew(layer: Int, arguments: [String]) throws {
        let mail = app(3, "Mail", hidden: true)
        let mac = FakeMac(applications: [notes, mail])
        mac.add(mail, lost, layer: layer)
        mac.show(mail)
        let report = try gather(arguments, on: mac)
        #expect(report.lines.contains(notChecked) && !report.text.contains("ERR: 1014"), "\(report.text)")
    }

    // MARK: Moved, and then missing

    @Test(arguments: [true, false], [CGVector.zero, CGVector(dx: -2000, dy: 0)])
    func saysIfAMovedWindowIsNoLongerInView(givesNumbers: Bool, aside: CGVector) throws {
        let moved = ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]
        let wasApart = givesNumbers && aside != .zero ? ["One application window (Notes) may have been invisible. MSG: 1105"] : []
        let mayBeApart = wasApart.isEmpty ? [] : ["One application window (Notes) may be invisible. MSG: 1105"]
        let cases: [(change: @Sendable (FakeMac) -> Void, end: [String])] = [
            ({ $0.change(0) { ($0.isListed, $0.offScreen) = (false, .otherSpace) } }, mayBeApart + [notChecked]),
            ({ $0.hide(notes) }, wasApart),
        ]
        for (change, end) in cases {
            let mac = FakeMac(givesNumbers: givesNumbers)
            mac.change(mac.add(notes, lost)) { $0.listedAside = aside }
            mac.beforeLastList { if !$0.requests.isEmpty { change($0) } }
            #expect(try gather(on: mac).lines == moved + end)
        }
    }

    /// It closed after the move, or was on another Space from the start.
    @Test func isSilentAboutAMovedWindowThatIsMissingForAReason() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.beforeLastList { if !$0.requests.isEmpty { $0.change(0) { $0.isClosed = true } } }
        #expect(try gather(on: mac).status == 0)
        for givesNumbers in [true, false] {
            let elsewhere = FakeMac(givesNumbers: givesNumbers)
            elsewhere.add(notes, lost, offScreen: .otherSpace)
            #expect(try gather(on: elsewhere).status == 0)
        }
    }

    /// Its application says just before the move that it is in reach.
    @Test func comparesTheTwoPlacesOfAWindowThatWasSkipped() throws {
        for (aside, end) in [(CGVector.zero, nothingLost), (CGVector(dx: -900, dy: 0), "ERR: 1021")] {
            let mac = FakeMac()
            mac.add(notes, lost)
            mac.afterSecondLook { $0.change(0) { ($0.frame, $0.listedAside) = (inView, aside) } }
            let report = try gather(on: mac)
            #expect(report.lines.count == 1 && report.lines[0].hasSuffix(end) && mac.requests.isEmpty, "\(report.text)")
        }
    }

    /// As wide as the fullscreen window below it.
    @Test(arguments: bothRuns) func aTallDialogIsNoBar(arguments: [String]) throws {
        for (height, isBar) in [(600.0, false), (200, true), (52, true)] {
            let mac = FakeMac()
            mac.add(notes, right.frame, kind: .fullscreen)
            let bar = rect(right.frame.minX, right.frame.minY - height, right.frame.width, height)
            mac.add(notes, bar, kind: .other, offScreen: .outsideEveryDisplay, layer: 3)
            let report = try gather(arguments, on: mac)
            #expect(report.text.contains("ERR: 1013") == !isBar && report.status == (isBar ? 0 : 1), "\(height): \(report.text)")
        }
    }

    // MARK: Old places in a dry run

    private static let changes: [(name: String, isLost: Bool, change: @Sendable (inout FakeMac.Window) -> Void)] = [
        ("back", false, { ($0.frame, $0.listedAside) = (elsewhere, .zero) }), ("closed", false, { $0.isClosed = true }),
        ("minimized", false, { $0.kind = .minimized }), ("shifted", true, { $0.frame.origin.x += 3 }),
    ]

    /// Only an answer that comes after the last question can be too late. `isApart`: found only by its two places.
    @Test(arguments: 0..<4, [false, true]) func aDryRunNamesNoOldPlace(index: Int, isApart: Bool) throws {
        let (name, isLost, change) = Self.changes[index]
        for (arguments, opens) in [(["--dry-run"], false), (["--dry-run"], true), (["--dry-run", "--all"], false)] {
            var named: [Int] = []
            var last = 0
            try atEachStep {
                let mac = FakeMac(applications: [notes])
                mac.change(mac.add(notes, isApart ? elsewhere : lost)) { if isApart { $0.listedAside = CGVector(dx: 700, dy: 0) } }
                return mac
            } change: {
                $0.change(0, change)
                if opens { $0.set(.open) }
            } check: { mac, step in
                let report = try gather(arguments, on: mac)
                last = mac.steps
                if report.lines.contains("MSG: 1103") { named.append(step) }
                // It is still lost, or macOS cannot say whether its two places agree now.
                if isLost || named.last == step && opens && isApart { #expect(report.status > 0, "\(name) at \(step): \(report.text)") }
                #expect(mac.requests.isEmpty)
            }
            if !isLost, !arguments.contains("--all"), !(name == "back" && isApart && opens) {
                #expect(named.allSatisfy { $0 > last - 3 }, "\(name), opens: \(opens), \(named) of \(last)")
            }
        }
    }

    /// What is counted follows the last answer, for every window of the application.
    @Test func aDryRunCountsWhatItFindsAtTheEnd() throws {
        let cases: [(change: @Sendable (inout FakeMac.Window) -> Void, arguments: [String], lines: [String])] = [
            ({ $0.frame = elsewhere }, [], [nothingLost]),
            ({ $0.isClosed = true }, [], [nothingLost]),
            ({ $0.kind = .minimized }, [], ["No windows out of reach on the visible Spaces. [Skipped: 2 minimized, 0 fullscreen, 0 hidden] MSG: 1101"]),
            // Not lost any more, but on another display.
            ({ $0.frame = inView }, ["--all"], ["Would move 2 windows to the main display:", "  Notes: 2", "MSG: 1103"]),
        ]
        for (change, arguments, lines) in cases {
            let mac = FakeMac(applications: [notes])
            for _ in 0..<2 { mac.add(notes, lost) }
            mac.beforeMoving { mac in for window in 0..<2 { mac.change(window, change) } }
            let report = try gather(["--dry-run"] + arguments, on: mac)
            #expect(report.lines == lines && report.status == 0, "\(report.text)")
        }
    }

    /// Without numbers, it must not be taken for the other one at its place.
    @Test func aDryRunTakesNoOtherWindowForOneThatClosed() throws {
        let mac = FakeMac(applications: [notes], givesNumbers: false)
        mac.add(notes, lost)
        mac.add(notes, lost, reported: false)
        mac.beforeMoving { $0.change(0) { $0.isClosed = true } }
        #expect(try gather(["--dry-run"], on: mac).lines == ["Could not move one application window (Notes). Quit and reopen the application. ERR: 1011"])
    }

    /// It is lost at another place, or its two places are apart in another way.
    @Test func aDryRunComparesAChangedWindowAgain() throws {
        let nowLost = "One application window (Notes) is now out of reach. Run the command again. ERR: 1014"
        for (frame, aside, line) in [(lost.offsetBy(dx: 0, dy: 300), CGVector.zero, nowLost), (inView, CGVector(dx: -900, dy: 0), notChecked)] {
            let mac = FakeMac()
            mac.change(mac.add(notes, elsewhere)) { $0.listedAside = CGVector(dx: 700, dy: 0) }
            mac.beforeLastList { if $0.listReads == 2 { $0.change(0) { ($0.frame, $0.listedAside) = (frame, aside) } } }
            let report = try gather(["--dry-run"], on: mac)
            #expect(report.status == 1 && !report.lines.contains("MSG: 1103") && report.lines.last == line, "\(report.text)")
        }
    }

    @Test func aDryRunNamesAnApplicationThatStopsAnswering() throws {
        let cases: [(stop: @Sendable (FakeMac) -> Void, code: String)] = [
            ({ $0.freeze(notes) }, "ERR: 1009"), ({ $0.forbid(notes) }, "ERR: 1001"),
        ]
        for (stop, code) in cases {
            let mac = FakeMac(applications: [notes])
            defer { mac.thaw() }
            mac.add(notes, lost)
            mac.beforeMoving(stop)
            var limits = Limits(Settings())
            (limits.whole, limits.request, limits.settle) = (.seconds(2), .milliseconds(200), .zero)
            let report = try gather(["--dry-run"], on: mac, limits: limits)
            #expect(report.status == 1 && report.lines.contains("MSG: 1103") && report.text.contains(code), "\(report.text)")
        }
        let mac = FakeMac(applications: [notes])
        mac.add(notes, lost)
        mac.beforeMoving { $0.quit(notes) }
        #expect(try gather(["--dry-run"], on: mac).lines == [nothingLost])
    }

    // MARK: Other programs

    @Test(arguments: bothRuns) func saysNothingAboutABackgroundProgram(arguments: [String]) throws {
        for (place, offScreen) in [(lost, nil), (farAway, .outsideEveryDisplay)] as [(CGRect, FakeMac.OffScreen?)] {
            let mac = FakeMac()
            mac.add(app(77, "Agent"), place, reported: false, offScreen: offScreen)
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [nothingLost] && report.status == 0)
        }
    }

    /// It is not among the applications that were asked for their windows.
    @Test(arguments: bothRuns) func saysIfAWindowOfANewApplicationIsOutOfReach(arguments: [String]) throws {
        let new = app(77, "New")
        for (place, offScreen) in [(lost, nil), (farAway, .outsideEveryDisplay)] as [(CGRect, FakeMac.OffScreen?)] {
            let mac = FakeMac()
            mac.open(new)
            mac.add(new, place, reported: false, offScreen: offScreen)
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [notChecked] && report.status == 1)
        }
        // In reach, under the menu bar, on another layer, transparent, or on another Space.
        let good = FakeMac()
        good.open(new)
        good.add(new, inView, reported: false)
        good.add(new, rect(500, 0, 400, 25), reported: false)
        good.add(new, lost, reported: false, layer: 25)
        good.add(new, lost, reported: false, alpha: 0)
        good.add(new, lost, reported: false, offScreen: .otherSpace)
        #expect(try gather(arguments, on: good).lines == [nothingLost])
    }

    /// Its application was opened during the run.
    @Test func saysIfANewApplicationHasALostWindow() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.afterFirstMove {
            $0.open(app(77, "New"))
            $0.add(app(77, "New"), lost, reported: false)
        }
        #expect(try gather(on: mac).lines == ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104", notChecked])
    }

    /// Calls `check` with a new Mac for each step at which the change can come.
    private func atEachStep(
        _ make: () -> FakeMac, change: @escaping @Sendable (FakeMac) -> Void, check: (FakeMac, Int) throws -> Void
    ) throws {
        for step in 1...60 {
            let mac = make()
            mac.atEachStep { mac, now in if now == step { change(mac) } }
            try check(mac, step)
            if mac.steps < step { return }
        }
        Issue.record("The run has more steps than were tried")
    }
}
