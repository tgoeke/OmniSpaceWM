import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

private let bothRuns = [[], ["--dry-run"]]
private let nothingLost = "No windows out of reach on the visible Spaces. MSG: 1101"
private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
private let notes1009 = "One application did not answer (Notes). ERR: 1009"
private let movedOne = ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]
private let farAway = rect(9000, 0, 800, 600)

/// What is read at the end decides, whatever a window was before.
@Suite struct NewestEvidenceTests {
    /// Runs `change` when macOS is asked for all windows for this time.
    private func atList(_ number: Int, of mac: FakeMac, _ change: @escaping @Sendable (FakeMac) -> Void) {
        mac.duringOffScreenList { if $0.offScreenReads + 1 == number { change($0) } }
    }

    // MARK: The limit of reach

    /// 100 points of it are in reach for one of the two, and 99 for the other.
    private static let atTheLimit: [(x: Double, aside: Double)] = [(4952, 1), (4953, -1)]

    @Test(arguments: atTheLimit, bothRuns) func onePointDecidesNothing(place: (x: Double, aside: Double), arguments: [String]) throws {
        for kind in [AppWindow.Kind.ordinary, .other] {
            let mac = FakeMac()
            mac.change(mac.add(notes, rect(place.x, 200, 800, 600), kind: kind)) { $0.listedAside = CGVector(dx: place.aside, dy: 0) }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [nothingLost] && report.status == 0 && mac.requests.isEmpty, "\(report.text)")
        }
    }

    /// Neither has a number, so nothing can be compared just before a move.
    @Test(arguments: bothRuns) func twoAtTheSamePlaceAtTheLimitStay(arguments: [String]) throws {
        let mac = FakeMac(givesNumbers: false)
        for _ in 0..<2 { mac.change(mac.add(notes, rect(4953, 200, 800, 600))) { $0.listedAside = CGVector(dx: -1, dy: 0) } }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [nothingLost] && mac.requests.isEmpty, "\(report.text)")
    }

    @Test(arguments: atTheLimit) func allWindowsIncludeOneAtTheLimit(place: (x: Double, aside: Double)) throws {
        let mac = FakeMac()
        mac.change(mac.add(notes, rect(place.x, 200, 800, 600))) { $0.listedAside = CGVector(dx: place.aside, dy: 0) }
        #expect(try gather(["--all"], on: mac).lines == movedOne && mainArea.contains(mac.frames[0]))
    }

    // MARK: The last lists

    /// The list of the screen still had it.
    @Test func aMovedWindowLeavesBetweenTheLastTwoLists() throws {
        for isHidden in [false, true] {
            let mac = FakeMac()
            mac.add(notes, lost)
            atList(2, of: mac) {
                $0.change(0) { ($0.isListed, $0.offScreen) = (false, .otherSpace) }
                if isHidden { $0.hide(notes) }
            }
            let report = try gather(on: mac)
            #expect(report.lines == movedOne + (isHidden ? [] : [notChecked]), "\(report.text)")
        }
    }

    /// In reach in the list of the screen. After that, macOS has it somewhere else, and does not say whether it is open.
    @Test(arguments: bothRuns) func aPanelIsRefusedOutOfReach(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, inView, kind: .other, layer: 3)
        atList(2, of: mac) { $0.change(0) { ($0.isListed, $0.offScreen, $0.frame) = (false, .refused, lost) } }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notChecked], "\(report.text)")
    }

    @Test(arguments: bothRuns) func aWindowWithTwoPlacesComesBackFromAnotherSpace(arguments: [String]) throws {
        let mac = FakeMac()
        mac.change(mac.add(notes, elsewhere)) { $0.listedAside = CGVector(dx: 700, dy: 0) }
        mac.afterFirstLook { $0.change(0) { ($0.isListed, $0.offScreen) = (false, .otherSpace) } }
        mac.beforeLastList { if $0.listReads == 2 { $0.change(0) { ($0.isListed, $0.offScreen) = (true, nil) } } }
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1 && mac.requests.isEmpty, "\(report.text)")
    }

    /// macOS lists it out of reach, and its application reports the old place.
    @Test(arguments: bothRuns) func aPanelWithoutANumberComesBackOutOfReach(arguments: [String]) throws {
        let mac = FakeMac(givesNumbers: false)
        mac.add(notes, inView, kind: .other, offScreen: .otherSpace, layer: 3)
        mac.beforeLastList { $0.change(0) { ($0.offScreen, $0.listedAside) = (.outsideEveryDisplay, CGVector(dx: 9000, dy: 0)) } }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notChecked], "\(report.text)")
    }

    // MARK: The kind of a window

    /// macOS does not say whether it is open.
    @Test(arguments: bothRuns) func aRestoredWindowIsNoLongerMinimized(arguments: [String]) throws {
        for isRestored in [true, false] {
            let mac = FakeMac()
            mac.add(notes, lost, kind: .minimized, offScreen: .refused, layer: 3)
            if isRestored { mac.beforeLastList { $0.change(0) { $0.kind = .ordinary } } }
            let report = try gather(arguments, on: mac)
            #expect(report.lines.contains(notChecked) == isRestored && report.status == (isRestored ? 1 : 0), "\(report.text)")
        }
    }

    /// macOS did not list it at the start, and its layer alone says nothing.
    @Test(arguments: bothRuns) func aRestoredWindowThatIsCalledClosedIsNotForgotten(arguments: [String]) throws {
        for givesNumbers in [true, false] {
            let mac = FakeMac(givesNumbers: givesNumbers)
            mac.add(notes, lost, kind: .minimized, layer: 8)
            mac.beforeLastList { $0.change(0) { ($0.kind, $0.isClosedForApplication) = (.ordinary, true) } }
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1 && (givesNumbers || report.lines.contains(notChecked)), "\(report.text)")
        }
    }

    /// Its application is not named, whatever the window was before.
    @Test(arguments: [AppWindow.Kind.fullscreen, .other, .ordinary], bothRuns) func aFullscreenWindowGoesOutOfReach(kind: AppWindow.Kind, arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, kind == .fullscreen ? right.frame : inView, kind: kind)
        mac.beforeLastList { $0.change(0) { ($0.kind, $0.frame) = (.fullscreen, rect(9000, 0, 1692, 3008)) } }
        let report = try gather(arguments, on: mac)
        #expect(report.lines.contains(notChecked) && report.status == 1 && !report.text.contains("Notes"), "\(report.text)")
    }

    // MARK: What only the application knows

    /// macOS still lists it where it was.
    @Test(arguments: [AppWindow.Kind.ordinary, .other], bothRuns) func aPlaceThatOnlyTheApplicationKnowsIsSaid(kind: AppWindow.Kind, arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, inView, kind: kind)
        mac.beforeMoving { $0.change(0) { ($0.frame, $0.listedAside) = (lost, CGVector(dx: inView.minX - lost.minX, dy: inView.minY - lost.minY)) } }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notChecked], "\(report.text)")
    }

    /// It is out of reach, and macOS does not say whether it is open. Just after it closed, macOS no longer has it at the second look.
    @Test(arguments: bothRuns) func aPanelThatIsCalledClosedIsNotForgotten(arguments: [String]) throws {
        for isGone in [false, true] {
            let mac = FakeMac()
            mac.add(notes, inView, kind: .other, layer: 3)
            mac.beforeLastList { mac in
                mac.change(0) { ($0.isClosedForApplication, $0.isListed, $0.offScreen, $0.frame) = (true, false, .refused, lost) }
                if isGone, mac.listReads == 2 { mac.change(0) { $0.offScreen = nil } }
            }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [isGone ? nothingLost : notChecked], "\(report.text)")
        }
    }

    /// The other one leaves its entry free, which then seems to be that of the lost one.
    @Test(arguments: bothRuns) func withoutNumbersALostWindowIsNotTakenForOneOnAnotherSpace(arguments: [String]) throws {
        for lostOne in 0..<2 {
            let mac = FakeMac(applications: [notes], givesNumbers: false)
            for _ in 0..<2 { mac.add(notes, inView) }
            mac.beforeLastList { mac in
                guard mac.listReads == 1 else { return }
                mac.change(lostOne) { ($0.frame.origin, $0.listedAside) = (lost.origin, CGVector(dx: inView.minX - lost.minX, dy: inView.minY - lost.minY)) }
                mac.change(1 - lostOne) { ($0.isListed, $0.offScreen) = (false, .otherSpace) }
            }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [notChecked], "\(report.text)")
        }
    }

    /// Nothing else needs to be said about the other one, which was at the same place.
    @Test(arguments: bothRuns) func withoutNumbersALostDialogIsNamedOnce(arguments: [String]) throws {
        let mac = FakeMac(applications: [notes], givesNumbers: false)
        for _ in 0..<2 { mac.add(notes, lost, kind: .other, layer: 3) }
        mac.beforeLastList { $0.change(1) { $0.isClosed = true } }
        #expect(try gather(arguments, on: mac).lines == ["Could not move one application dialog or panel (Notes). ERR: 1013"])
    }

    // MARK: Between the last two looks

    /// Changes the first window between the last two looks. Another one that closes then is the reason for the second.
    private func changeBetweenTheLooks(of mac: FakeMac, _ change: @escaping @Sendable (FakeMac) -> Void) {
        let other = mac.add(safari, elsewhere)
        mac.beforeLastList { mac in
            if mac.listReads == 1 { mac.change(other) { $0.isClosedForApplication = true } } else if mac.listReads == 2 {
                mac.change(other) { $0.isClosed = true }
                change(mac)
            }
        }
    }

    /// It was good, refused, minimized or on another Space at the first one. Then it is out of reach, or still in reach.
    @Test(arguments: [0, 3], bothRuns) func theNewestListCountsForEveryWindow(layer: Int, arguments: [String]) throws {
        let starts: [(kind: AppWindow.Kind, offScreen: FakeMac.OffScreen?)] = [(.ordinary, nil), (.ordinary, .refused), (.ordinary, .otherSpace), (.minimized, .otherSpace)]
        for (index, start) in starts.enumerated() {
            for (place, isRefused) in [(lost, false), (lost, true), (elsewhere, false), (elsewhere, true)] {
                let mac = FakeMac()
                mac.add(notes, inView, kind: start.kind, offScreen: start.offScreen, layer: layer)
                changeBetweenTheLooks(of: mac) {
                    $0.change(0) { ($0.kind, $0.frame, $0.isListed, $0.offScreen) = (.ordinary, place, !isRefused, isRefused ? .refused : nil) }
                }
                let report = try gather(arguments, on: mac)
                #expect(report.status == (place == lost ? 1 : 0) && mac.listReads == 3 && mac.requests.isEmpty, "\(index), refused \(isRefused): \(report.text)")
            }
        }
    }

    /// Somebody restores it between the looks and drags it, so macOS has its old place for a moment. One answer does not show that it moves.
    @Test(arguments: bothRuns) func aWindowThatIsRestoredAndDraggedIsSaid(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, inView, kind: .minimized)
        changeBetweenTheLooks(of: mac) { $0.change(0) { ($0.kind, $0.frame, $0.listedAside) = (.ordinary, elsewhere, CGVector(dx: 400, dy: 0)) } }
        let report = try gather(arguments, on: mac)
        #expect(report.lines.contains(notChecked) && mac.requests.isEmpty && mac.listReads == 3, "\(report.text)")
    }

    /// Its application was hidden until then. macOS does not say whether the window is open.
    @Test(arguments: bothRuns) func anApplicationThatIsShownBetweenTheLooksIsNotForgotten(arguments: [String]) throws {
        let hidden = app(1, "Notes", hidden: true)
        for (place, isLost) in [(lost, true), (inView, false)] {
            let mac = FakeMac(applications: [hidden, safari])
            mac.add(hidden, place, offScreen: .refused)
            changeBetweenTheLooks(of: mac) { $0.show(hidden) }
            let report = try gather(arguments, on: mac)
            #expect(report.lines.contains(notChecked) == isLost && report.status == (isLost ? 1 : 0), "\(report.text)")
        }
    }

    /// At the first of the last two looks, it was on another Space or minimized, or its application was hidden. macOS may not say after that
    /// whether the window is open.
    @Test(arguments: ["Space", "minimized", "hidden"], [0, 8]) func aDryRunFindsALostWindowThatComesBack(from place: String, layer: Int) throws {
        for isRefused in [false, true] {
            let mac = FakeMac()
            mac.add(notes, lost, layer: layer)
            let other = mac.add(safari, elsewhere)
            mac.beforeLastList { mac in
                if mac.listReads == 1 {
                    if place == "hidden" { mac.hide(notes) }
                    mac.change(0) { ($0.kind, $0.isListed, $0.offScreen) = (place == "minimized" ? .minimized : .ordinary, false, .otherSpace) }
                    mac.change(other) { $0.isClosedForApplication = true }
                } else {
                    mac.show(notes)
                    mac.change(0) { ($0.kind, $0.isListed, $0.offScreen) = (.ordinary, !isRefused, isRefused ? .refused : nil) }
                    mac.change(other) { $0.isClosed = true }
                }
            }
            let report = try gather(["--dry-run"], on: mac)
            let isSaid = report.lines.contains("MSG: 1103") || isRefused && report.lines.contains(notChecked)
            #expect(isSaid && report.status == 1 && mac.listReads == 3, "\(isRefused): \(report.text)")
        }
    }

    /// Another one of its size is on another Space, which is the reason for the second look. Then only the application knows the new place.
    @Test(arguments: bothRuns) func withoutNumbersTheOtherWindowIsReadAgainToo(arguments: [String]) throws {
        for (place, isLost) in [(lost, true), (elsewhere, false)] {
            let mac = FakeMac(applications: [notes], givesNumbers: false)
            mac.add(notes, elsewhere)
            mac.add(notes, inView, offScreen: .otherSpace)
            mac.beforeLastList { mac in
                guard mac.listReads == 2 else { return }
                mac.change(0) { ($0.frame.origin, $0.listedAside) = (place.origin, CGVector(dx: elsewhere.minX - place.minX, dy: elsewhere.minY - place.minY)) }
            }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [isLost ? notChecked : nothingLost] && mac.listReads == 3, "\(report.text)")
        }
    }

    /// Two at the same place. One leaves the Space, and somebody moves the other one between the looks.
    @Test(arguments: [0, 1], bothRuns) func withoutNumbersAWindowThatSomebodyMovesLateIsNoReason(moved: Int, arguments: [String]) throws {
        let mac = FakeMac(applications: [notes], givesNumbers: false)
        for _ in 0..<2 { mac.add(notes, inView) }
        mac.beforeLastList { mac in
            if mac.listReads == 1 {
                mac.change(1 - moved) { ($0.isListed, $0.offScreen) = (false, .otherSpace) }
            } else {
                mac.change(moved) { $0.frame = elsewhere }
            }
        }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [nothingLost] && mac.listReads == 3, "\(report.text)")
    }

    /// Two at the same place. macOS has one of them somewhere else first, and its application a moment later.
    @Test(arguments: [0, 1], bothRuns) func withoutNumbersAWindowThatSomebodyMovesIsNoReason(moved: Int, arguments: [String]) throws {
        let mac = FakeMac(applications: [notes], givesNumbers: false)
        for _ in 0..<2 { mac.add(notes, inView) }
        mac.beforeLastList { mac in
            let isFirst = mac.listReads == 1
            mac.change(moved) {
                $0.frame = isFirst ? inView : elsewhere
                $0.listedAside = isFirst ? CGVector(dx: elsewhere.minX - inView.minX, dy: elsewhere.minY - inView.minY) : .zero
            }
        }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [nothingLost] && mac.listReads == 3, "\(report.text)")
    }

    /// The other one leaves between the looks, and then seems to have the entry of the one with two places.
    @Test(arguments: bothRuns) func withoutNumbersAWindowWithTwoPlacesIsNotForgotten(arguments: [String]) throws {
        for apart in 0..<2 {
            let mac = FakeMac(applications: [notes], givesNumbers: false)
            for _ in 0..<2 { mac.add(notes, inView) }
            mac.beforeLastList { mac in
                if mac.listReads == 1 {
                    mac.change(apart) { ($0.frame, $0.listedAside) = (elsewhere, CGVector(dx: inView.minX - elsewhere.minX, dy: inView.minY - elsewhere.minY)) }
                } else {
                    mac.change(1 - apart) { ($0.isListed, $0.offScreen) = (false, .otherSpace) }
                }
            }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [notChecked], "\(apart): \(report.text)")
        }
    }

    // MARK: Good windows

    /// Another window needs the second look. This one was good at the first one.
    @Test(arguments: bothRuns) func aGoodWindowIsLostInTheSecondList(arguments: [String]) throws {
        for (place, isLost) in [(lost, true), (rect(4953, 200, 900, 700), false)] {
            let mac = FakeMac()
            mac.add(notes, inView)
            mac.add(safari, inView)
            mac.beforeLastList { mac in
                if mac.listReads == 1 {
                    mac.change(1) { ($0.listedAside, $0.movesOn) = (CGVector(dx: -900, dy: 0), CGVector(dx: 1, dy: 0)) }
                } else if mac.listReads == 2 {
                    mac.change(1) { ($0.listedAside, $0.movesOn) = (.zero, .zero) }
                    mac.change(0) { ($0.frame, $0.listedAside) = (place, CGVector(dx: isLost ? 0 : -1, dy: 0)) }
                }
            }
            let report = try gather(arguments, on: mac)
            let named = "One application window (Notes) is now out of reach. Run the command again. ERR: 1014"
            #expect(report.lines == [isLost ? named : nothingLost] && mac.offScreenReads == 3, "\(report.text)")
        }
    }

    /// Somebody uses it after the last list, and before its application is asked.
    @Test(arguments: bothRuns) func aGoodWindowThatIsUsedAfterTheLastListIsNoReason(arguments: [String]) throws {
        let changes: [@Sendable (FakeMac) -> Void] = [
            { $0.change(0) { $0.movesOn = CGVector(dx: 15, dy: 3) } }, { $0.change(0) { $0.frame = elsewhere } }, { $0.change(0) { $0.kind = .minimized } },
            { $0.change(0) { $0.isClosed = true } }, { $0.change(0) { ($0.isListed, $0.offScreen) = (false, .otherSpace) } }, { $0.hide(notes) },
        ]
        for (index, change) in changes.enumerated() {
            let mac = FakeMac()
            mac.add(notes, inView)
            mac.atEachStep { mac, step in if step - 1 == mac.firstOfTheLastListsAt { change(mac) } }
            let report = try gather(arguments, on: mac)
            #expect(report.status == 0 && mac.requests.isEmpty, "\(index): \(report.text)")
        }
    }

    @Test(arguments: bothRuns) func lostWindowsAreNotReadOften(arguments: [String]) throws {
        let mac = FakeMac()
        for index in 0..<200 { mac.add(notes, lost.offsetBy(dx: 0, dy: CGFloat(index))) }
        #expect(try gather(arguments, on: mac).status == (arguments.isEmpty ? 0 : 1))
        #expect(mac.windows.allSatisfy { $0.looksAgain <= 3 })
    }

    // MARK: A dry run

    /// Each change comes just after the last list, so only the application knows it.
    @Test func aDryRunNamesOnlyWindowsThatAreStillLost() throws {
        let changes: [@Sendable (FakeMac) -> Void] = [
            { $0.change(0) { $0.frame = elsewhere } }, { $0.change(0) { $0.isClosed = true } }, { $0.change(0) { $0.kind = .minimized } }, { $0.hide(notes) },
        ]
        for (index, change) in changes.enumerated() {
            let mac = FakeMac()
            mac.add(notes, lost)
            mac.beforeLastList(change)
            let report = try gather(["--dry-run"], on: mac)
            #expect(!report.lines.contains("MSG: 1103") && report.status == 0, "\(index): \(report.text)")
        }
    }

    // MARK: Time

    private var shortLimits: Limits {
        var limits = Limits(Settings())
        (limits.request, limits.reading, limits.moving, limits.whole) = (.milliseconds(200), .milliseconds(600), .milliseconds(1200), .milliseconds(1800))
        (limits.lastLook, limits.extraTime, limits.settle, limits.secondLook) = (.milliseconds(200), .milliseconds(400), .zero, .milliseconds(50))
        return limits
    }

    @Test(arguments: bothRuns) func anApplicationThatStopsAnsweringIsNamed(arguments: [String]) throws {
        let mac = FakeMac()
        defer { mac.thaw() }
        for index in 0..<5 { mac.add(notes, inView.offsetBy(dx: CGFloat(index), dy: 0)) }
        mac.beforeMoving { $0.freeze(notes) }
        let (limits, start) = (shortLimits, ContinuousClock.now)
        let report = try gather(arguments, on: mac, limits: limits)
        #expect(report.lines == [notes1009] && report.status == 1, "\(report.text)")
        #expect(.now - start < limits.whole + limits.extraTime + limits.lastLook + .seconds(1))
        mac.thaw()
        Thread.sleep(forTimeInterval: 0.2)
        // The only question was the one without an answer.
        #expect(mac.looksAgain == 1)
    }

    /// There is no time for all of them. Those that were read after their move need no other answer.
    @Test func withoutTimeForAllWindowsTheMovedOnesCount() throws {
        for (isSilent, line) in [(false, notChecked), (true, notes1009)] {
            let mac = FakeMac()
            defer { mac.thaw() }
            mac.add(notes, lost)
            for index in 0..<30 { mac.add(notes, inView.offsetBy(dx: CGFloat(index), dy: 0)) }
            mac.beforeLastList { mac in
                guard mac.listReads == 1 else { return }
                if isSilent { mac.freeze(notes) } else { mac.slowDown(by: 0.15) }
            }
            let report = try gather(on: mac, limits: shortLimits)
            #expect(report.lines == movedOne + [line], "\(report.text)")
        }
        // Nobody asks for the moved ones in vain.
        let mac = FakeMac()
        defer { mac.thaw() }
        mac.add(notes, lost)
        mac.beforeLastList { if $0.listReads == 1 { $0.freeze(notes) } }
        let report = try gather(on: mac, limits: shortLimits)
        #expect(report.lines == movedOne, "\(report.text)")
    }

    /// It is only busy for a moment, and answers the next question.
    @Test(arguments: [1, 6], bothRuns) func oneLateAnswerIsNoReason(count: Int, arguments: [String]) throws {
        for givesNumbers in [true, false] {
            let mac = FakeMac(givesNumbers: givesNumbers)
            for index in 0..<count { mac.add(notes, rect(CGFloat(100 + 300 * index), 200, 700, 500)) }
            mac.change(0) { $0.missesLook = 1 }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [nothingLost] && mac.windows.map(\.looksAgain) == [2] + Array(repeating: 1, count: count - 1), "\(report.text)")
        }
    }

    /// Nobody knows after one answer whether it stays like that.
    @Test(arguments: bothRuns) func aLateAnswerHidesNoWindowWithTwoPlaces(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.change(0) { $0.missesLook = 1 }
        mac.beforeLastList { $0.change(0) { $0.listedAside = CGVector(dx: -900, dy: 0) } }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notChecked], "\(report.text)")
    }

    @Test(arguments: bothRuns) func twoLateAnswersAreNamed(arguments: [String]) throws {
        let mac = FakeMac(behaviors: [1: .givesNoAnswerWhenReadAgain])
        for index in 0..<3 { mac.add(notes, inView.offsetBy(dx: CGFloat(index), dy: 0)) }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notes1009] && mac.looksAgain == 2, "\(report.text)")
    }

    /// It misses one question and then freezes. There must still be time to ask macOS whether that is because of the permission.
    @Test(arguments: bothRuns) func anApplicationThatFreezesAtTheLastQuestionIsStillChecked(arguments: [String]) throws {
        let mac = FakeMac()
        defer { mac.thaw() }
        mac.add(notes, inView)
        mac.change(0) { $0.missesLook = 1 }
        mac.beforeLastList { if $0.listReads == 2 { $0.freeze(notes) } }
        let report = try gather(arguments, on: mac, limits: shortLimits)
        #expect(report.lines == [notes1009] && mac.looksAgain == 2 && mac.checked == ["Notes"], "\(report.text)")
    }

    /// There is time for only some of them. The good one was not read after the moves, so it comes first.
    @Test func aWindowThatWasNotMovedIsReadBeforeTheMovedOnes() throws {
        let mac = FakeMac()
        defer { mac.thaw() }
        for index in 0..<30 { mac.add(notes, lost.offsetBy(dx: 0, dy: CGFloat(index * 10))) }
        mac.add(notes, inView)
        mac.beforeLastList { if $0.listReads == 1 { $0.slowDown(by: 0.15) } }
        let report = try gather(on: mac, limits: shortLimits)
        #expect(report.lines == ["Moved 30 windows to the main display:", "  Notes: 30", "MSG: 1104"], "\(report.text)")
        #expect(mac.windows[30].looksAgain == 1)
    }

    /// One slow application with many windows, and nothing is asked once the result is known. At half of the usual times, because with
    /// shorter ones a busy Mac can be too late.
    @Test(arguments: [(0.05, true), (0.1, false)]) func aSlowApplicationWithManyWindows(time: Double, areLost: Bool) throws {
        let mac = FakeMac()
        for index in 0..<90 { mac.add(notes, areLost ? lost.offsetBy(dx: 0, dy: CGFloat(index * 10)) : inView.offsetBy(dx: CGFloat(index), dy: 0)) }
        mac.slowDown(by: time / 2)
        var limits = Limits(Settings())
        for limit in [\Limits.request, \.reading, \.moving, \.whole, \.secondLook, \.settle, \.lastLook, \.missionControl] { limits[keyPath: limit] /= 2 }
        let report = try gather(on: mac, limits: limits)
        #expect(report.lines == (areLost ? ["Moved 90 windows to the main display:", "  Notes: 90", "MSG: 1104"] : [nothingLost]), "\(report.text)")
        let count = (mac.looksAgain, mac.requests.count)
        Thread.sleep(forTimeInterval: 0.3)
        #expect((mac.looksAgain, mac.requests.count) == count)
    }

    // MARK: Mission Control

    /// Its window can be back already, so its application is not to be allowed for that.
    @Test func missionControlDuringTheLastLookNamesNoApplicationToAllow() throws {
        let mac = FakeMac(behaviors: [2: .forbidden])
        mac.add(safari, lost)
        mac.add(notes, inView)
        mac.beforeLastList { mac in
            if mac.listReads == 1 {
                mac.change(1) { $0.listedAside = CGVector(dx: -900, dy: 0) }
            } else {
                mac.change(0) { $0.frame = inView }
                mac.set(.open)
            }
        }
        let report = try gather(on: mac, isAtTerminal: true)
        #expect(!report.text.contains("ERR: 1001") && mac.openings == 0 && report.lines.contains(notChecked), "\(report.text)")
    }
}
