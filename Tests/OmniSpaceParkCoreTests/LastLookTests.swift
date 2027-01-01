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
    // MARK: Windows without a number

    /// macOS lists it out of reach, on the layer of a panel.
    @Test(arguments: [AppWindow.Kind.ordinary, .other], bothRuns) func saysIfAPanelWithoutANumberIsOutOfReach(kind: AppWindow.Kind, arguments: [String]) throws {
        for hasOther in [false, true] {
            let mac = FakeMac(givesNumbers: false)
            mac.change(mac.add(notes, inView, kind: kind, offScreen: .outsideEveryDisplay, layer: 3)) { $0.listedAside = farAside }
            // That one is at the place that the application reports.
            if hasOther { mac.add(notes, inView, reported: false) }
            let report = try gather(arguments, on: mac)
            #expect(report.lines.last == notChecked && mac.requests.isEmpty && (hasOther || report.lines.count == 1), "\(report.text)")
        }
    }

    @Test(arguments: bothRuns) func saysIfOnePlaceOfAFullscreenWindowWithoutANumberIsOutOfReach(arguments: [String]) throws {
        for (reported, aside, status) in [(6000.0, -6000.0, Int32(1)), (0, 6000, 1), (0, -20, 0)] {
            let mac = FakeMac(applications: [notes], givesNumbers: false)
            mac.change(mac.add(notes, right.frame.offsetBy(dx: reported, dy: 0), kind: .fullscreen)) { $0.listedAside = CGVector(dx: aside, dy: 0) }
            let report = try gather(arguments, on: mac)
            #expect(report.status == status && report.lines.contains(notChecked) == (status == 1), "\(report.text)")
        }
    }

    /// A toolbar that hides past the edge at one of its two places.
    @Test(arguments: bothRuns) func isSilentAboutTheBarOfAFullscreenWindowWithoutANumber(arguments: [String]) throws {
        let mac = FakeMac(applications: [notes], givesNumbers: false)
        mac.add(notes, right.frame, kind: .fullscreen)
        let bar = rect(right.frame.minX, right.frame.minY, right.frame.width, 41)
        mac.change(mac.add(notes, bar, kind: .other, layer: 3)) { $0.listedAside = CGVector(dx: 0, dy: -41) }
        #expect(try gather(arguments, on: mac).status == 0)
    }

    /// Two at one place, so neither has a number.
    @Test(arguments: bothRuns) func saysIfAWindowWithoutANumberComesApart(arguments: [String]) throws {
        for frame in [inView, rect(3500, 100, 38, 300)] {
            let mac = FakeMac(applications: [notes], givesNumbers: false)
            for _ in 0..<2 { mac.add(notes, frame) }
            mac.beforeLastList { $0.change(0) { $0.listedAside = CGVector(dx: -900, dy: 0) } }
            #expect(try gather(arguments, on: mac).lines == [notChecked])
        }
    }

    @Test(arguments: bothRuns) func aWindowWithoutANumberThatSomebodyMovedIsNoReason(arguments: [String]) throws {
        let mac = FakeMac(applications: [notes], givesNumbers: false)
        for _ in 0..<2 { mac.add(notes, inView) }
        // The first one in the list has the place of the first one that is reported.
        mac.beforeMoving { $0.change(1) { $0.frame = elsewhere } }
        #expect(try gather(arguments, on: mac).lines == [nothingLost])
    }

    /// Nobody can say which of the two it is. So this comes at every run, although nothing may be lost.
    @Test(arguments: [0, 3], bothRuns) func saysIfAnotherWindowOfTheSizeOfOneWithoutANumberIsNotReported(layer: Int, arguments: [String]) throws {
        for givesNumbers in [true, false] {
            let mac = FakeMac(givesNumbers: givesNumbers)
            mac.add(notes, inView)
            mac.add(notes, elsewhere, reported: false, layer: layer)
            for _ in 0..<2 { #expect(try gather(arguments, on: mac).lines == [givesNumbers ? nothingLost : notChecked]) }
        }
    }

    /// macOS does not say whether the window is open that can be this one.
    @Test(arguments: [AppWindow.Kind.ordinary, .other], bothRuns) func saysIfMacOSRefusesForAWindowWithoutANumber(kind: AppWindow.Kind, arguments: [String]) throws {
        for layer in [3, 8] {
            let mac = FakeMac(givesNumbers: false)
            mac.change(mac.add(notes, inView, kind: kind, offScreen: .refused, layer: layer)) { $0.listedAside = farAside }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [notChecked] && mac.requests.isEmpty, "\(report.text)")
        }
    }

    /// Each of them gets another window of the list.
    @Test(arguments: bothRuns) func twoWindowsWithoutANumberThatSomebodyMovedAreNoReason(arguments: [String]) throws {
        let mac = FakeMac(applications: [notes], givesNumbers: false)
        for _ in 0..<2 { mac.add(notes, inView) }
        mac.beforeLastList { mac in
            mac.change(0) { $0.frame = elsewhere }
            mac.change(1) { $0.frame = elsewhere.offsetBy(dx: 300, dy: 0) }
        }
        #expect(try gather(arguments, on: mac).lines == [nothingLost])
    }

    /// The other window of its size was no reason before, so it is none once this one has closed.
    @Test(arguments: bothRuns) func aWindowWithAGuessedNumberThatClosesIsNoReason(arguments: [String]) throws {
        let mac = FakeMac(applications: [notes], givesNumbers: false)
        mac.add(notes, inView)
        mac.add(notes, elsewhere, reported: false)
        mac.beforeLastList { $0.change(0) { $0.listedAside = CGVector(dx: -900, dy: 0) } }
        // Just after the last list.
        mac.atEachStep { mac, step in if step - 1 == mac.firstOfTheLastListsAt { mac.change(0) { $0.isClosed = true } } }
        #expect(try gather(arguments, on: mac).lines == [nothingLost])
    }

    /// Its application says that it moves. That says nothing about the one in the list, which can be another one.
    @Test(arguments: [AppWindow.Kind.ordinary, .other], bothRuns) func saysIfAMovingWindowWithoutANumberIsOutOfReach(kind: AppWindow.Kind, arguments: [String]) throws {
        let mac = FakeMac(givesNumbers: false)
        mac.change(mac.add(notes, inView, kind: kind, offScreen: .outsideEveryDisplay, layer: 3)) {
            ($0.listedAside, $0.movesOn) = (farAside, CGVector(dx: 1, dy: 0))
        }
        #expect(try gather(arguments, on: mac).lines == [notChecked])
    }

    /// macOS listed it at the place of a window on another Space. After its move, it is on that Space too.
    @Test func saysIfAMovedWindowWithoutANumberIsMissing() throws {
        let mac = FakeMac(applications: [notes], givesNumbers: false)
        mac.add(notes, inView, offScreen: .otherSpace)
        let frame = CGRect(origin: lost.origin, size: inView.size)
        mac.change(mac.add(notes, frame)) { $0.listedAside = CGVector(dx: inView.minX - frame.minX, dy: inView.minY - frame.minY) }
        mac.afterFirstMove { $0.change(1) { ($0.isListed, $0.offScreen) = (false, .otherSpace) } }
        let report = try gather(on: mac)
        #expect(report.lines == ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104", notChecked], "\(report.text)")
    }

    /// Another window is at its place, so its number can be that of the panel.
    @Test(arguments: bothRuns) func saysIfAPanelWithoutANumberIsNoLongerReported(arguments: [String]) throws {
        let mac = FakeMac(givesNumbers: false)
        mac.change(mac.add(notes, inView, offScreen: .outsideEveryDisplay, layer: 3)) { $0.listedAside = farAside }
        mac.add(notes, inView, reported: false)
        mac.beforeLastList { $0.change(0) { $0.isClosedForApplication = true } }
        let report = try gather(arguments, on: mac)
        #expect(report.lines.first?.hasSuffix("ERR: 1011") == true && report.status == 1, "\(report.text)")
    }

    /// The other window of its size belongs to no window in view.
    @Test(arguments: bothRuns) func aMinimizedWindowWithoutANumberIsNoReason(arguments: [String]) throws {
        let mac = FakeMac(applications: [notes], givesNumbers: false)
        mac.add(notes, inView, kind: .minimized)
        mac.add(notes, elsewhere, reported: false)
        #expect(try gather(arguments, on: mac).status == 0)
    }

    // MARK: Small windows

    /// Its application calls it ordinary, so its size does not matter.
    @Test(arguments: [rect(3500, 100, 38, 300), rect(3500, 100, 300, 15)], [0, 3]) func comparesASmallOrdinaryWindow(frame: CGRect, layer: Int) throws {
        for (aside, offScreen) in [(farAside, .outsideEveryDisplay), (CGVector(dx: -900, dy: 0), nil)] as [(CGVector, FakeMac.OffScreen?)] {
            let mac = FakeMac()
            mac.change(mac.add(notes, frame, offScreen: offScreen, layer: layer)) { $0.listedAside = aside }
            #expect(try gather(["--dry-run"], on: mac).lines.contains("MSG: 1103"))
            #expect(try gather(on: mac).lines.first == "Moved one window to the main display:")
        }
        let unknown = FakeMac(givesNumbers: false)
        unknown.change(unknown.add(notes, frame, offScreen: .outsideEveryDisplay, layer: layer)) { $0.listedAside = farAside }
        #expect(try gather(on: unknown).lines == [notChecked])
        let refused = FakeMac()
        refused.change(refused.add(notes, frame, offScreen: .refused, layer: layer)) { $0.listedAside = farAside }
        #expect(try gather(on: refused).lines == [notChecked])
    }

    @Test func isSilentAboutOtherSmallWindows() throws {
        let mac = FakeMac()
        mac.add(notes, rect(9000, 0, 38, 300), reported: false, offScreen: .outsideEveryDisplay)
        mac.add(notes, rect(9000, 0, 1, 1), kind: .other, offScreen: .outsideEveryDisplay)
        mac.add(notes, rect(3500, 100, 38, 300))
        #expect(try gather(on: mac).lines == [nothingLost])
    }

    // MARK: The last list

    /// The list of those on the screen still had it in reach.
    @Test(arguments: [AppWindow.Kind.ordinary, .other], bothRuns) func theNewerOfTwoListsCounts(kind: AppWindow.Kind, arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, inView, kind: kind)
        let reads = Shared(0)
        mac.duringOffScreenList { mac in
            let read = reads.value.withLock { $0 += 1; return $0 }
            if read == 2 { mac.change(0) { $0.frame = lost } }
        }
        let report = try gather(arguments, on: mac)
        #expect(report.lines.count == 1 && report.lines[0].hasSuffix(kind == .other ? "ERR: 1013" : "ERR: 1014"), "\(report.text)")
    }

    /// Both places were the same at first, and both are in reach.
    @Test(arguments: bothRuns) func saysIfAnOrdinaryWindowComesApart(arguments: [String]) throws {
        for givesNumbers in [true, false] {
            let mac = FakeMac(givesNumbers: givesNumbers)
            mac.add(notes, inView)
            mac.beforeLastList { $0.change(0) { $0.listedAside = CGVector(dx: -900, dy: 0) } }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [notChecked] && mac.requests.isEmpty, "\(report.text)")
        }
    }

    /// Somebody moved it, drags it, or closed it.
    @Test(arguments: bothRuns) func isSilentAboutAGoodWindowThatMoved(arguments: [String]) throws {
        let changes: [@Sendable (inout FakeMac.Window) -> Void] = [
            { $0.frame = elsewhere }, { ($0.listedAside, $0.movesOn) = (CGVector(dx: 40, dy: 0), CGVector(dx: 1, dy: 0)) }, { $0.isClosed = true },
        ]
        for change in changes {
            for givesNumbers in [true, false] {
                let mac = FakeMac(givesNumbers: givesNumbers)
                mac.add(notes, inView)
                mac.beforeLastList { if $0.listReads == 1 { $0.change(0, change) } }
                #expect(try gather(arguments, on: mac).lines == [nothingLost])
            }
        }
    }

    /// It was minimized or fullscreen at the first look.
    @Test(arguments: [AppWindow.Kind.minimized, .fullscreen], bothRuns) func saysIfAWindowThatIsOrdinaryAgainIsApart(kind: AppWindow.Kind, arguments: [String]) throws {
        let cases: [(frame: CGRect, aside: CGVector, movesOn: CGVector, isGood: Bool)] = [
            (inView, .zero, .zero, true), (elsewhere, .zero, .zero, true), (inView, CGVector(dx: -900, dy: 0), .zero, false),
            (CGRect(origin: lost.origin, size: inView.size), CGVector(dx: -2000, dy: 0), .zero, false),
            // Somebody drags it.
            (inView, CGVector(dx: 40, dy: 0), CGVector(dx: 1, dy: 0), true),
        ]
        for (index, (frame, aside, movesOn, isGood)) in cases.enumerated() {
            // Without a number, nobody knows which one is dragged.
            for givesNumbers in movesOn == .zero ? [true, false] : [true] {
                let mac = FakeMac(givesNumbers: givesNumbers)
                mac.add(notes, kind == .fullscreen ? right.frame : inView, kind: kind)
                mac.beforeLastList {
                    if $0.listReads == 1 { $0.change(0) { ($0.kind, $0.frame, $0.listedAside, $0.movesOn) = (.ordinary, frame, aside, movesOn) } }
                }
                let report = try gather(arguments, on: mac)
                #expect(report.lines.contains(notChecked) == !isGood && report.status == (isGood ? 0 : 1) && mac.requests.isEmpty, "\(index), \(givesNumbers): \(report.text)")
            }
        }
    }

    /// As in a change of its size. Both places are in reach.
    @Test(arguments: bothRuns) func isSilentAboutAFullscreenWindowThatStaysFullscreen(arguments: [String]) throws {
        for (givesNumbers, movesOn) in [(true, CGVector.zero), (true, CGVector(dx: 1, dy: 0)), (false, .zero)] {
            let mac = FakeMac(givesNumbers: givesNumbers)
            // Another one is where its application reports both.
            for _ in 0..<2 { mac.add(notes, right.frame, kind: .fullscreen) }
            mac.beforeLastList { $0.change(0) { ($0.listedAside, $0.movesOn) = (CGVector(dx: 0, dy: 40), movesOn) } }
            #expect(try gather(arguments, on: mac).status == 0)
        }
    }

    /// It moves, as in a change of its size, but only one of its places is in reach.
    @Test(arguments: bothRuns) func saysIfAMovingFullscreenWindowIsOutOfReachForItsApplication(arguments: [String]) throws {
        let mac = FakeMac()
        mac.change(mac.add(notes, right.frame.offsetBy(dx: 6000, dy: 0), kind: .fullscreen)) {
            ($0.listedAside, $0.movesOn) = (CGVector(dx: -6000, dy: 0), CGVector(dx: 1, dy: 0))
        }
        #expect(try gather(arguments, on: mac).lines.contains(notChecked))
    }

    /// Its application reports it out of reach only after it was read, and macOS still lists it where it was. The next run moves it.
    @Test func saysIfOnlyTheApplicationKnowsThatAWindowMoved() throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.beforeMoving { $0.change(0) { ($0.frame, $0.listedAside) = (lost, CGVector(dx: inView.minX - lost.minX, dy: inView.minY - lost.minY)) } }
        #expect(try gather(on: mac).lines == [notChecked] && mac.requests.isEmpty)
        #expect(try gather(on: mac).lines.first == "Moved one window to the main display:" && mac.lostOnes.isEmpty)
    }

    /// An ordinary run asks once more for each window, and waits for nothing.
    @Test(arguments: bothRuns) func goodWindowsAreReadOnceMore(arguments: [String]) throws {
        let mac = FakeMac()
        for index in 0..<20 { mac.add(index % 2 == 0 ? notes : safari, inView.offsetBy(dx: CGFloat(index), dy: 0)) }
        var limits = Limits(Settings())
        (limits.secondLook, limits.settle) = (.seconds(3), .seconds(3))
        let start = ContinuousClock.now
        #expect(try gather(arguments, on: mac, limits: limits).lines == [nothingLost])
        #expect(mac.windows.allSatisfy { $0.looksAgain == 1 } && mac.listReads == 2 && .now - start < .seconds(3))
    }

    // MARK: Applications that were hidden at the start

    /// macOS says at no look whether the window is open. It is no reason as long as the application is hidden.
    @Test(arguments: [true, false], bothRuns) func saysIfMacOSRefusesForAWindowOfAnApplicationThatIsShownAgain(givesNumbers: Bool, arguments: [String]) throws {
        let hidden = app(1, "Notes", hidden: true)
        let cases: [(frame: CGRect, aside: CGVector, isReported: Bool)] = [
            (lost, .zero, true), (lost, .zero, false), (inView, farAside, true), (inView, .zero, true),
        ]
        for (frame, aside, isReported) in cases {
            for isShown in [true, false] {
                let mac = FakeMac(applications: [hidden, safari], givesNumbers: givesNumbers)
                mac.change(mac.add(hidden, frame, reported: isReported, offScreen: .refused)) { $0.listedAside = aside }
                if isShown { mac.beforeLastList { $0.show(hidden) } }
                let isGood = !isShown || frame == inView && aside == .zero
                let report = try gather(arguments, on: mac)
                #expect(report.lines.contains(notChecked) == !isGood && report.status == (isGood ? 0 : 1), "\(frame) \(aside) \(isShown): \(report.text)")
            }
        }
    }

    @Test(arguments: [true, false], bothRuns) func saysIfAWindowOfAnApplicationThatIsShownAgainIsApart(givesNumbers: Bool, arguments: [String]) throws {
        let hidden = app(1, "Notes", hidden: true)
        for aside in [-900.0, 0] {
            let mac = FakeMac(applications: [hidden, safari], givesNumbers: givesNumbers)
            mac.change(mac.add(hidden, inView)) { $0.listedAside = CGVector(dx: aside, dy: 0) }
            mac.beforeLastList { $0.show(hidden) }
            let report = try gather(arguments, on: mac)
            #expect(report.lines.contains(notChecked) == (aside != 0) && report.status == (aside == 0 ? 0 : 1), "\(aside): \(report.text)")
        }
    }

    // MARK: Applications that were opened during the run

    /// macOS says at no look whether the window is open.
    @Test(arguments: bothRuns) func saysIfMacOSRefusesForAWindowOfANewApplication(arguments: [String]) throws {
        let new = app(77, "New")
        for isApplication in [true, false] {
            let mac = FakeMac()
            if isApplication { mac.open(new) }
            mac.add(new, farAway, reported: false, offScreen: .refused)
            #expect(try gather(arguments, on: mac).lines == [isApplication ? notChecked : nothingLost])
        }
    }

    /// macOS does not say in time what kind of program it is. The run must still end before the watchdog.
    @Test func aMissingAnswerAboutANewApplicationHoldsUpNothing() throws {
        let mac = FakeMac()
        defer { mac.thaw() }
        mac.add(notes, lost)
        mac.add(app(77, "New"), lost, reported: false)
        mac.hangWhenAskedForAnApplication()
        // Otherwise a fault would never end.
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: 12)
            mac.thaw()
        }
        let (limits, start) = (Limits(Settings()), ContinuousClock.now)
        let report = try gather(on: mac, limits: limits)
        #expect(.now - start < limits.watchdog)
        #expect(report.lines == ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104", notChecked], "\(report.text)")
    }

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
