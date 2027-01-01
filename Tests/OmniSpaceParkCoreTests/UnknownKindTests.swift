import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

private let bothRuns = [[], ["--dry-run"]]
private let nothingLost = "No windows out of reach on the visible Spaces. MSG: 1101"
private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
private let notReported = "Could not move one application window (Notes). Quit and reopen the application. ERR: 1011"
private let new = app(77, "New")
private let withDock = [centerWithDock, right]
/// Wholly within the 30 points of the menu bar.
private let underTheMenuBar = rect(700, 2, 440, 26)
private let wellInView = rect(500, 300, 440, 100)

/// Partly behind the Dock, or under the menu bar, only an ordinary window is lost. So its kind must be known before nothing is said.
@Suite struct UnknownKindTests {
    // MARK: Without a number

    /// Its application has it well in view.
    @Test(arguments: bothRuns) func anEntryOfTheSizeOfAWindowWithoutANumberIsSaid(arguments: [String]) throws {
        for places in [[behindTheDock], [behindTheDock, rect(300, 300, 800, 600)]] {
            let mac = FakeMac(displays: withDock, applications: [notes])
            for place in places { mac.add(notes, place) }
            mac.change(0) { ($0.givesNumber, $0.frame, $0.listedAside) = (false, wellInView, CGVector(dx: 0, dy: behindTheDock.minY - wellInView.minY)) }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [notChecked] && mac.requests.isEmpty, "\(report.text)")
        }
    }

    /// It closes during the run, as its application says, but macOS still has it.
    @Test(arguments: [nil, FakeMac.OffScreen.refused], bothRuns) func whatAClosedWindowWithoutANumberLeavesIsSaid(offScreen: FakeMac.OffScreen?, arguments: [String]) throws {
        let mac = FakeMac(displays: withDock, applications: [notes], givesNumbers: false)
        mac.add(notes, wellInView)
        mac.beforeLastList { $0.change(0) { ($0.frame, $0.isClosedForApplication, $0.isListed, $0.offScreen) = (behindTheDock, true, offScreen == nil, offScreen) } }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notChecked], "\(report.text)")
    }

    /// It opens exactly where a bar without a number is, or was there from the start. Each of the two can be in front.
    @Test(arguments: [(true, true), (true, false), (false, true), (false, false)], bothRuns) func aWindowAtThePlaceOfABarWithoutANumberIsSaid(
        _ order: (isInFront: Bool, isThere: Bool), arguments: [String]
    ) throws {
        let mac = FakeMac(displays: withDock, applications: [notes], givesNumbers: false)
        for isBar in order.isInFront ? [false, true] : [true, false] {
            let window = mac.add(notes, behindTheDock, kind: isBar ? .other : .ordinary, reported: isBar, listed: isBar || order.isThere)
            if !isBar { mac.beforeLastList { $0.change(window) { $0.isListed = true } } }
        }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notChecked], "\(report.text)")
    }

    /// The same if its application reports it. Then only the entry of the bar is left over.
    @Test(arguments: [0, 8], bothRuns) func aReportedWindowAtThePlaceOfABarIsSaid(layer: Int, arguments: [String]) throws {
        let mac = FakeMac(displays: withDock, applications: [notes])
        let window = mac.add(notes, behindTheDock, reported: false, listed: false)
        mac.change(mac.add(notes, behindTheDock, kind: .other, layer: layer)) { $0.givesNumber = false }
        mac.beforeLastList { $0.change(window) { ($0.isListed, $0.isReported) = (true, true) } }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notChecked], "\(report.text)")
    }

    // MARK: What was there before

    /// It was there before its application was read, which does not report it. Otherwise every run would have a message.
    @Test(arguments: bothRuns) func aHelperThatWasThereIsNoReason(arguments: [String]) throws {
        for (place, givesNumbers) in [(behindTheDock, true), (behindTheDock, false), (underTheMenuBar, true), (underTheMenuBar, false)] {
            let mac = FakeMac(displays: withDock, applications: [notes], givesNumbers: givesNumbers)
            mac.add(notes, place, reported: false)
            mac.add(notes, rect(300, 300, 800, 600))
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [nothingLost] && mac.asked == ["Notes"], "\(report.text)")
        }
    }

    /// macOS is too slow at the start to say what was there.
    @Test(arguments: bothRuns) func aHelperIsNoReasonIfMacOSAnswersLate(arguments: [String]) throws {
        for place in [behindTheDock, underTheMenuBar] {
            let mac = FakeMac(displays: withDock, applications: [notes])
            mac.add(notes, place, reported: false)
            mac.add(notes, rect(300, 300, 800, 600))
            mac.atEachStep { _, step in if step == 1 { Thread.sleep(forTimeInterval: 0.3) } }
            var limits = Limits(Settings())
            (limits.request, limits.settle, limits.secondLook) = (.milliseconds(150), .zero, .zero)
            let report = try gather(arguments, on: mac, limits: limits)
            #expect(report.lines == [nothingLost], "\(report.text)")
        }
    }

    /// Its application has just started, and does not report it at first. Then it goes behind the Dock.
    @Test(arguments: bothRuns) func aWindowThatWasInReachAtTheStartIsNoHelper(arguments: [String]) throws {
        for (kind, isSaid) in [(AppWindow.Kind.ordinary, true), (.other, false)] {
            let mac = FakeMac(displays: withDock, applications: [notes])
            mac.add(notes, wellInView, kind: kind, reported: false)
            mac.beforeLastList { $0.change(0) { ($0.frame, $0.isReported) = (behindTheDock, true) } }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [isSaid ? notChecked : nothingLost], "\(kind): \(report.text)")
        }
    }

    // MARK: Toolbars of fullscreen windows

    /// It comes into view when the pointer is at the top edge. Its application does not report it, and can be slow.
    @Test(arguments: [41.0, 87, 115], bothRuns) func aToolbarThatIsShownIsNoReason(height: Double, arguments: [String]) throws {
        for step in 1...16 {
            for isSlow in step == 8 ? [false, true] : [false] {
                let mac = FakeMac(displays: withDock)
                mac.add(notes, right.frame, kind: .fullscreen)
                let bar = mac.add(notes, rect(3360, -1079 - height, 1692, height), reported: false, offScreen: .outsideEveryDisplay)
                if isSlow { for _ in 0..<20 { mac.add(notes, wellInView, kind: .minimized) } }
                mac.atEachStep { mac, now in
                    guard now == step else { return }
                    mac.change(bar) { ($0.frame.origin.y, $0.isListed, $0.offScreen) = (-1079, true, nil) }
                    if isSlow { mac.slowDown(by: 0.03) }
                }
                let report = try gather(arguments, on: mac)
                #expect(report.status == 0, "\(step): \(report.text)")
            }
        }
    }

    /// Somebody goes to the Space of a fullscreen window. Its application did not report it before that.
    @Test(arguments: bothRuns) func aToolbarOnAnotherSpaceIsNoReason(arguments: [String]) throws {
        let mac = FakeMac(displays: withDock)
        mac.add(notes, wellInView)
        let fullscreen = mac.add(notes, right.frame, kind: .fullscreen, reported: false, listed: false)
        let bar = mac.add(notes, rect(3360, -1079, 1692, 87), reported: false, listed: false)
        mac.beforeLastList { mac in
            mac.change(fullscreen) { ($0.isListed, $0.isReported) = (true, true) }
            mac.change(bar) { $0.isListed = true }
        }
        let report = try gather(arguments, on: mac)
        #expect(report.status == 0, "\(report.text)")
    }

    /// The same if a window becomes fullscreen, at any time.
    @Test(arguments: bothRuns) func aToolbarOfANewFullscreenWindowIsNoReason(arguments: [String]) throws {
        for step in 1...16 {
            let mac = FakeMac(displays: withDock)
            mac.add(notes, wellInView)
            let bar = mac.add(notes, rect(3360, -1079, 1692, 87), reported: false, listed: false)
            mac.atEachStep { mac, now in
                guard now == step else { return }
                mac.change(0) { ($0.kind, $0.frame) = (.fullscreen, right.frame) }
                mac.change(bar) { $0.isListed = true }
            }
            let report = try gather(arguments, on: mac)
            #expect(report.status == 0, "\(step): \(report.text)")
        }
    }

    /// As wide as the fullscreen window, and at its top edge. Any other one can be lost.
    @Test(arguments: [underTheMenuBar.offsetBy(dx: 3000, dy: -1079), rect(3360, 1888, 1692, 41)]) func anotherWindowIsNoToolbar(place: CGRect) throws {
        let side = Display(vendor: 2, product: 2, isMain: false, frame: right.frame, usable: rect(3360, -1049, 1692, 2900))
        let mac = FakeMac(displays: [centerWithDock, side])
        mac.add(notes, right.frame, kind: .fullscreen)
        let window = mac.add(notes, place, reported: false, listed: false)
        mac.beforeLastList { $0.change(window) { $0.isListed = true } }
        #expect(try gather(on: mac).text.contains("ERR: 1015"))
    }

    /// A small one can be fullscreen for its application.
    @Test func aFullscreenWindowIsNotItsOwnToolbar() {
        #expect(!underTheMenuBar.isBarInView(of: underTheMenuBar) && underTheMenuBar.isBarInView(of: underTheMenuBar.union(wellInView.offsetBy(dx: 200, dy: 0))))
    }

    /// It opens after its application was read, and before the first list.
    @Test(arguments: [behindTheDock, underTheMenuBar], bothRuns) func aWindowThatOpensBeforeTheFirstListIsSaid(place: CGRect, arguments: [String]) throws {
        for (isReported, kind, isSaid) in [(true, AppWindow.Kind.ordinary, true), (false, .ordinary, true), (true, .other, false)] {
            let mac = FakeMac(displays: withDock, applications: [notes])
            let window = mac.add(notes, place, kind: kind, reported: false, listed: false)
            mac.atEachStep { mac, _ in
                if mac.asked == ["Notes"], mac.listReads == 0 { mac.change(window) { ($0.isListed, $0.isReported) = (true, isReported) } }
            }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [isSaid ? notChecked : nothingLost], "\(isReported) \(kind): \(report.text)")
        }
    }

    /// Its application is too slow to give the number of every window.
    @Test func aHelperOfASlowApplicationIsNoReason() throws {
        let mac = FakeMac(displays: withDock, applications: [notes], numberTakes: 0.2)
        mac.add(notes, behindTheDock, reported: false)
        for index in 0..<8 { mac.add(notes, rect(CGFloat(300 + 20 * index), 300, 800, 600)) }
        var limits = Limits(Settings())
        (limits.reading, limits.extraTime) = (.milliseconds(500), .zero)
        let report = try gather(on: mac, limits: limits)
        #expect(report.lines == [nothingLost], "\(report.text)")
    }

    /// Its application quits after the last list, and can say nothing about it any more.
    @Test func aWindowOfAnApplicationThatHasQuitIsGone() throws {
        let mac = FakeMac(displays: withDock)
        mac.add(notes, wellInView)
        let bar = mac.add(notes, behindTheDock, kind: .other, reported: false, listed: false)
        mac.beforeLastList { $0.change(bar) { ($0.isListed, $0.isReported) = (true, true) } }
        mac.atEachStep { mac, _ in if mac.windows[0].looksAgain == 1 { mac.quit(notes) } }
        let report = try gather(on: mac)
        #expect(report.lines == [nothingLost], "\(report.text)")
    }

    /// The same for a new application that gives no answer.
    @Test(arguments: [true, false]) func aNewApplicationThatHasQuitIsNotSaid(hasQuit: Bool) throws {
        let mac = FakeMac(displays: withDock, behaviors: [new.pid: .frozen])
        mac.open(new)
        mac.add(new, behindTheDock)
        mac.atEachStep { mac, _ in if hasQuit, mac.asked.contains(new.name) { mac.quit(new) } }
        let report = try gather(on: mac)
        #expect(report.lines == [hasQuit ? nothingLost : notChecked], "\(report.text)")
    }

    // MARK: The last known kind

    /// Its application calls it closed before its move, but macOS lists it until the end.
    @Test(arguments: [nil, FakeMac.OffScreen.refused], bothRuns) func aWindowWhoseReferenceIsInvalidKeepsItsKind(offScreen: FakeMac.OffScreen?, arguments: [String]) throws {
        for (kind, isSaid) in [(AppWindow.Kind.ordinary, true), (.other, false)] {
            let mac = FakeMac(displays: withDock)
            mac.add(notes, behindTheDock, kind: kind)
            mac.beforeMoving { $0.change(0) { ($0.isClosedForApplication, $0.isListed, $0.offScreen) = (true, offScreen == nil, offScreen) } }
            let report = try gather(arguments, on: mac)
            #expect(mac.requests.isEmpty)
            // macOS does not say whether it is open. Nor does anybody else, so that is said for a bar too.
            #expect(offScreen == nil ? report.lines == [isSaid ? notReported : nothingLost] : report.lines == [notChecked], "\(kind): \(report.text)")
        }
    }

    /// The same between the last two looks, for a window that was in reach until then.
    @Test(arguments: bothRuns) func aWindowThatIsClosedOnlyForItsApplicationIsSaid(arguments: [String]) throws {
        let mac = FakeMac(displays: withDock)
        mac.add(notes, wellInView)
        let other = mac.add(safari, elsewhere)
        mac.beforeLastList { mac in
            let isFirst = mac.listReads == 1
            mac.change(other) { ($0.listedAside, $0.movesOn) = isFirst ? (CGVector(dx: 40, dy: 0), CGVector(dx: 1, dy: 0)) : (.zero, .zero) }
            if !isFirst { mac.change(0) { ($0.frame, $0.isClosedForApplication) = (behindTheDock, true) } }
        }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notChecked], "\(report.text)")
    }

    /// A bar without a number is at the same place. It cannot have the entry of the window, whose number is known.
    @Test(arguments: bothRuns) func aBarWithoutANumberDoesNotHideAClosedWindow(arguments: [String]) throws {
        let mac = FakeMac(displays: withDock)
        mac.add(notes, behindTheDock)
        mac.change(mac.add(notes, behindTheDock, kind: .other, layer: 3)) { $0.givesNumber = false }
        mac.beforeMoving { $0.change(0) { $0.isClosedForApplication = true } }
        let report = try gather(arguments, on: mac)
        #expect(mac.requests.isEmpty)
        #expect(report.status != 0, "\(report.text)")
    }

    // MARK: Under the menu bar

    @Test(arguments: [true, false], bothRuns) func aShortWindowUnderTheMenuBarIsSaid(isNew: Bool, arguments: [String]) throws {
        for (kind, isSaid) in [(AppWindow.Kind.ordinary, true), (.other, false)] {
            let mac = FakeMac(displays: withDock)
            if isNew { mac.open(new) } else { mac.add(notes, wellInView) }
            let window = mac.add(isNew ? new : notes, underTheMenuBar, kind: kind, reported: isNew, listed: isNew)
            mac.beforeLastList { $0.change(window) { ($0.isListed, $0.isReported) = (true, true) } }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [isSaid ? notChecked : nothingLost], "\(kind): \(report.text)")
        }
    }

    /// As wide as one of the displays, and not always as its own one.
    @Test func aMenuBarHasTheWidthOfADisplay() {
        for frame in [rect(0, 0, 3360, 30), rect(0, 0, 1692, 30), rect(3360, -1079, 1692, 30), rect(3360, -1079, 1692, 24)] {
            #expect(withDock.areMenuBar(frame))
        }
        for frame in [underTheMenuBar, rect(0, 0, 440, 26), rect(1668, 0, 1692, 30), rect(0, 0, 3360, 40), rect(0, 1860, 3360, 30)] {
            #expect(!withDock.areMenuBar(frame), "\(frame)")
        }
    }

    // MARK: Asking a new application

    /// A bar behind the Dock is the first answer. The other windows say nothing about it, and would take all of the time.
    @Test(arguments: [true, false]) func theQuestionEndsWithTheLastCandidate(isNew: Bool) throws {
        let mac = FakeMac(displays: withDock, applications: [notes])
        if isNew { mac.open(new) }
        let owner = isNew ? new : notes
        let bars = [behindTheDock, behindTheDock.offsetBy(dx: 600, dy: 0)].map { mac.add(owner, $0, kind: .other, reported: isNew, listed: isNew) }
        for index in 0..<20 { mac.add(owner, rect(300, CGFloat(100 + 20 * index), 800, 600)) }
        mac.beforeLastList { mac in
            for bar in bars { mac.change(bar) { ($0.isListed, $0.isReported) = (true, true) } }
            mac.slowDown(by: 0.03) { $0 == new.pid }
        }
        let report = try gather(on: mac)
        #expect(report.lines == [nothingLost], "\(report.text)")
        #expect(mac.windowsRead == (isNew ? 2 : 20 + 2), "\(mac.windowsRead)")
    }

    /// A helper that it does not report belongs there, as at the start. Not if it can be a window without a number, or if it is past
    /// an edge.
    @Test(arguments: bothRuns) func aHelperOfANewApplicationIsNoReason(arguments: [String]) throws {
        for (place, size, givesNumbers, isSaid) in [
            (behindTheDock, CGSize(width: 800, height: 600), true, false), (underTheMenuBar, CGSize(width: 800, height: 600), false, false),
            (behindTheDock, behindTheDock.size, true, false), (behindTheDock, behindTheDock.size, false, true), (lost, lost.size, true, true),
        ] {
            let mac = FakeMac(displays: withDock, givesNumbers: givesNumbers)
            mac.open(new)
            mac.add(new, CGRect(origin: wellInView.origin, size: size))
            mac.add(new, place, reported: false)
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [isSaid ? notChecked : nothingLost], "\(place) \(size) \(givesNumbers): \(report.text)")
        }
    }

    /// It has the size of another window, which is asked first.
    @Test func aWindowOfTheSameSizeDoesNotEndTheQuestion() throws {
        for (kind, isSaid) in [(AppWindow.Kind.ordinary, true), (.other, false)] {
            let mac = FakeMac(displays: withDock)
            mac.open(new)
            mac.add(new, wellInView)
            mac.add(new, behindTheDock, kind: kind)
            let report = try gather(on: mac)
            #expect(report.lines == [isSaid ? notChecked : nothingLost], "\(report.text)")
        }
    }
}
