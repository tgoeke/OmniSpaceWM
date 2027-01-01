import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

private let bothRuns = [[], ["--dry-run"]]
private let nothingLost = "No windows out of reach on the visible Spaces. MSG: 1101"
private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
private let wouldMoveOne = ["Would move one window to the main display:", "  Notes: 1", "MSG: 1103"]
private let movedOne = ["Moved one window to the main display:", "  Notes: 1", "MSG: 1104"]
private let new = app(77, "New")
private let withDock = [centerWithDock, right]
/// Hidden past the top edge of the right display.
private let hiddenToolbar = rect(3360, -1120, 1692, 41)

/// What one source says about a window counts only together with what the other one says at the same time.
@Suite struct SecondSourceTests {
    // MARK: Toolbars of fullscreen windows

    /// A panel has the shape of a toolbar, but the fullscreen window of its application is on another Space.
    @Test(arguments: [true, false], bothRuns) func aPanelIsNoToolbarOfAWindowOnAnotherSpace(isInView: Bool, arguments: [String]) throws {
        for givesNumbers in [true, false] {
            let mac = FakeMac(givesNumbers: givesNumbers)
            mac.add(notes, right.frame, kind: .fullscreen, offScreen: isInView ? nil : .otherSpace)
            mac.add(notes, hiddenToolbar, kind: .other, offScreen: .outsideEveryDisplay)
            let report = try gather(arguments, on: mac)
            #expect(report.text.contains("ERR: 1013") != isInView && (report.status == 0) == isInView, "\(givesNumbers): \(report.text)")
        }
    }

    /// The same for one under the menu bar that comes into view during the run.
    @Test(arguments: [true, false], bothRuns) func aWindowUnderTheMenuBarIsNoToolbarOfAWindowOnAnotherSpace(isInView: Bool, arguments: [String]) throws {
        let mac = FakeMac(displays: withDock)
        mac.add(notes, right.frame, kind: .fullscreen, offScreen: isInView ? nil : .otherSpace)
        let window = mac.add(notes, rect(3360, -1079, 1692, 87), reported: false, listed: false)
        mac.beforeLastList { $0.change(window) { $0.isListed = true } }
        let report = try gather(arguments, on: mac)
        #expect((report.status == 0) == isInView && report.lines.contains(notChecked) != isInView, "\(report.text)")
    }

    /// An application is opened and restores its fullscreen window. The toolbar can be the first answer.
    @Test(arguments: [true, false], bothRuns) func theToolbarOfANewFullscreenApplicationIsNoReason(isReported: Bool, arguments: [String]) throws {
        for isFirst in [true, false] {
            for givesNumbers in [true, false] {
                let mac = FakeMac(givesNumbers: givesNumbers)
                mac.open(new)
                func addToolbar() { mac.add(new, hiddenToolbar, kind: .other, reported: isReported, offScreen: .outsideEveryDisplay) }
                if isFirst { addToolbar() }
                mac.add(new, right.frame, kind: .fullscreen)
                if !isFirst { addToolbar() }
                let report = try gather(arguments, on: mac)
                #expect(report.lines == [nothingLost], "\(isFirst) \(givesNumbers): \(report.text)")
            }
        }
    }

    /// The other window is not fullscreen, or the lost one does not have the shape of a toolbar.
    @Test(arguments: bothRuns) func aLostWindowOfANewApplicationIsNoToolbar(arguments: [String]) throws {
        for (kind, place) in [(AppWindow.Kind.ordinary, hiddenToolbar), (.fullscreen, hiddenToolbar.offsetBy(dx: 0, dy: -100)), (.fullscreen, lost)] {
            for windowKind in [AppWindow.Kind.ordinary, .other] {
                let mac = FakeMac()
                mac.open(new)
                mac.add(new, right.frame, kind: kind)
                mac.add(new, place, kind: windowKind, offScreen: .outsideEveryDisplay)
                let report = try gather(arguments, on: mac)
                #expect(report.lines == [notChecked], "\(kind) \(place): \(report.text)")
            }
        }
        let mac = FakeMac()
        mac.open(new)
        mac.add(new, right.frame, kind: .fullscreen)
        mac.add(new, hiddenToolbar, offScreen: .outsideEveryDisplay)
        #expect(try gather(arguments, on: mac).lines == [notChecked])
    }

    // MARK: Two sizes

    /// Both agree where it is, but it is in reach only with the size that its application reports.
    @Test(arguments: bothRuns) func aWindowThatIsLostOnlyWithTheSizeOfMacOSIsSaid(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, rect(-650, 300, 950, 600))
        mac.change(0) { $0.listedSize = CGSize(width: 400, height: 600) }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [notChecked] && mac.requests.isEmpty, "\(report.text)")
    }

    /// The other way round, it is moved.
    @Test func aWindowThatIsLostWithTheSizeOfItsApplicationIsMoved() throws {
        for (arguments, lines) in [([], movedOne), (["--dry-run"], wouldMoveOne), (["--all"], movedOne), (["--all", "--dry-run"], wouldMoveOne)] {
            let mac = FakeMac()
            mac.add(notes, rect(-650, 300, 700, 600))
            mac.change(0) { $0.listedSize = CGSize(width: 950, height: 600) }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == lines && mac.requests.isEmpty == arguments.contains("--dry-run"), "\(arguments): \(report.text)")
        }
    }

    /// Its two places were apart at the first look. They agree before its move, but the sizes do not.
    @Test func aWindowWhoseSizesStillDifferIsMoved() throws {
        let mac = FakeMac()
        mac.add(notes, rect(-650, 300, 700, 600))
        mac.change(0) { ($0.listedSize, $0.listedAside) = (CGSize(width: 950, height: 600), CGVector(dx: 300, dy: 0)) }
        mac.afterSecondLook { $0.change(0) { $0.listedAside = .zero } }
        let report = try gather(on: mac)
        #expect(mac.requests.count == 1 && report.text.contains("MSG: 1104"), "\(report.text)")
    }

    // MARK: Transparent windows

    /// The run moves one that its application calls ordinary, so a dry run names it.
    @Test func aDryRunNamesATransparentWindow() throws {
        for (place, all) in [(lost, []), (lost, ["--all"]), (inView, ["--all"])] {
            for (arguments, lines) in [(all, movedOne), (all + ["--dry-run"], wouldMoveOne)] {
                let mac = FakeMac()
                mac.add(notes, place, alpha: 0)
                let report = try gather(arguments, on: mac)
                #expect(report.lines == lines, "\(place) \(arguments): \(report.text)")
            }
        }
    }

    /// But not if it has gone since.
    @Test func aDryRunNamesNoTransparentWindowThatHasGone() throws {
        let changes: [@Sendable (FakeMac) -> Void] = [
            { $0.change(0) { $0.isClosed = true } }, { $0.change(0) { $0.kind = .minimized } }, { $0.change(0) { $0.kind = .other } }, { $0.hide(notes) },
        ]
        for change in changes {
            let mac = FakeMac()
            mac.add(notes, lost, alpha: 0)
            mac.beforeLastList(change)
            let report = try gather(["--dry-run"], on: mac)
            #expect(!report.text.contains("MSG: 1103"), "\(report.text)")
        }
    }

    /// The same number of points decides as for two places. Two sizes that are both in reach say nothing.
    @Test(arguments: bothRuns) func twoSizesThatDecideNothingAreNoReason(arguments: [String]) throws {
        for (frame, listedWidth) in [(rect(-650, 300, 754, 600), 746.0), (rect(-650, 300, 746, 600), 754), (rect(500, 300, 900, 600), 400)] {
            let mac = FakeMac()
            mac.add(notes, frame)
            mac.change(0) { $0.listedSize = CGSize(width: listedWidth, height: 600) }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [nothingLost] && mac.requests.isEmpty, "\(frame): \(report.text)")
        }
    }

    /// Somebody makes it wider, and macOS knows that a moment later.
    @Test(arguments: bothRuns) func aWindowThatIsResizedIsNoReason(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, rect(-650, 300, 950, 600))
        mac.beforeLastList { mac in
            let isFirst = mac.listReads == 1
            mac.change(0) { $0.listedSize = isFirst ? CGSize(width: 400, height: 600) : nil }
        }
        let report = try gather(arguments, on: mac)
        #expect(report.lines == [nothingLost] && mac.listReads == 3, "\(report.text)")
    }

    /// With `--all`, it is moved, and a dry run says so.
    @Test func aWindowWithTwoSizesIsMovedWithAll() throws {
        for arguments in [["--all"], ["--all", "--dry-run"]] {
            let mac = FakeMac()
            mac.add(notes, rect(-650, 300, 950, 600))
            mac.change(0) { $0.listedSize = CGSize(width: 400, height: 600) }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == (arguments.count == 1 ? movedOne : wouldMoveOne), "\(report.text)")
        }
    }

    // MARK: Another Space

    /// A dry run names what the run would move, also if macOS did not have it in view from the start.
    @Test(arguments: [inView, lost]) func aDryRunNamesAWindowThatWasOnAnotherSpace(place: CGRect) throws {
        for givesNumbers in [true, false] {
            for (arguments, lines) in [(["--all"], movedOne), (["--all", "--dry-run"], wouldMoveOne)] {
                let mac = FakeMac(givesNumbers: givesNumbers)
                mac.add(notes, place, offScreen: .otherSpace)
                let report = try gather(arguments, on: mac)
                #expect(report.lines == lines, "\(givesNumbers) \(arguments): \(report.text)")
            }
        }
    }

    /// Its application gives no answer at the end, but the run would move it before that.
    @Test func aDryRunNamesAWindowOnAnotherSpaceWithoutAnAnswer() throws {
        let mac = FakeMac()
        mac.add(notes, inView, offScreen: .otherSpace)
        mac.change(0) { $0.answersOnlyLooks = 0 }
        let report = try gather(["--all", "--dry-run"], on: mac)
        #expect(report.text.contains("MSG: 1103") && report.text.contains("ERR: 1009"), "\(report.text)")
    }

    /// macOS refuses to say whether the lost window of another application is open. That changes nothing for this one.
    @Test func aDryRunNamesAWindowOnAnotherSpaceBesideARefusedOne() throws {
        for (place, all, isReported) in [(lost, [], false), (inView, ["--all"], true)] {
            let mac = FakeMac()
            mac.add(notes, place, offScreen: .otherSpace)
            mac.add(safari, lost, reported: isReported, offScreen: .refused)
            let report = try gather(all + ["--dry-run"], on: mac)
            #expect(report.lines.contains("  Notes: 1") && report.text.contains("MSG: 1103") && report.lines.contains(notChecked), "\(report.text)")
        }
    }

    /// Without a number, no entry of macOS belongs to it if its place is another one. The run moves it all the same.
    @Test(arguments: [5.0, -900], [[], ["--all"]]) func aDryRunNamesAWindowWithoutANumberWithAnotherPlace(aside: Double, all: [String]) throws {
        for (arguments, text) in [(all, "MSG: 1104"), (all + ["--dry-run"], "MSG: 1103")] {
            let mac = FakeMac(givesNumbers: false)
            mac.add(notes, lost)
            mac.change(0) { $0.listedAside = CGVector(dx: aside, dy: 0) }
            let report = try gather(arguments, on: mac)
            // Within reach, macOS could have any window there.
            #expect(report.text.contains(text) && report.text.contains("ERR: 1015") == (aside == -900 && arguments.contains("--dry-run")), "\(report.text)")
        }
    }

    /// One that leaves during the run is not named, and no more is one that closes or is minimized.
    @Test func aDryRunNamesNoWindowThatHasGone() throws {
        let changes: [(offScreen: FakeMac.OffScreen?, change: @Sendable (inout FakeMac.Window) -> Void)] = [
            (nil, { ($0.isListed, $0.offScreen) = (false, .otherSpace) }), (.otherSpace, { $0.isClosed = true }), (.otherSpace, { $0.kind = .minimized }),
        ]
        for (offScreen, change) in changes {
            let mac = FakeMac()
            mac.add(notes, inView, offScreen: offScreen)
            mac.beforeLastList { $0.change(0, change) }
            let report = try gather(["--all", "--dry-run"], on: mac)
            #expect(report.text.contains("MSG: 1102"), "\(report.text)")
        }
    }

    /// macOS lists it beyond every display, so it is moved. Its application puts it back in reach, and somebody goes to another Space.
    @Test(arguments: [true, false]) func aWindowThatIsPutBackAndLeavesIsNotMovedAgain(hasLeft: Bool) throws {
        let mac = FakeMac()
        mac.add(notes, inView, offScreen: .outsideEveryDisplay)
        mac.change(0) { ($0.listedAside, $0.staysAside) = (CGVector(dx: 6000, dy: 0), true) }
        mac.afterFirstMove { $0.change(0) { ($0.frame, $0.offScreen) = (inView, hasLeft ? .otherSpace : .outsideEveryDisplay) } }
        let report = try gather(on: mac)
        // The other one is still beyond every display.
        #expect(mac.requests.count == (hasLeft ? 1 : 2), "\(report.text)")
        #expect(report.status == 1, "\(report.text)")
    }

    /// The same if macOS does not say whether it is still on this Space.
    @Test func aWindowThatIsPutBackIsNotMovedAgainWithoutAnAnswer() throws {
        let mac = FakeMac()
        mac.add(notes, inView, offScreen: .outsideEveryDisplay)
        mac.change(0) { ($0.listedAside, $0.staysAside) = (CGVector(dx: 6000, dy: 0), true) }
        mac.afterFirstMove {
            $0.change(0) { $0.frame = inView }
            $0.loseLists()
        }
        let report = try gather(on: mac)
        #expect(mac.requests.count == 1 && report.lines.contains(notChecked), "\(report.text)")
    }

    // MARK: Slow answers

    /// Each answer comes within the time of one request, but not all of them within that of the last list.
    @Test(arguments: bothRuns) func aNewApplicationThatAnswersSlowlyIsHeard(arguments: [String]) throws {
        for (kind, line) in [(AppWindow.Kind.other, nothingLost), (.ordinary, notChecked)] {
            let mac = FakeMac(displays: withDock)
            mac.open(new)
            mac.add(new, behindTheDock, kind: kind)
            mac.slowDown(by: 0.28) { $0 == new.pid }
            #expect(try gather(arguments, on: mac).lines == [line])
        }
    }

    /// It goes on answering, but the run ends in time.
    @Test func aSlowNewApplicationDoesNotHoldUpTheEnd() throws {
        let mac = FakeMac(displays: withDock)
        mac.open(new)
        for _ in 0..<50 { mac.add(new, behindTheDock, kind: .other) }
        mac.slowDown(by: 0.05) { $0 == new.pid }
        var limits = Limits(Settings())
        (limits.settle, limits.secondLook, limits.request, limits.whole) = (.zero, .zero, .milliseconds(300), .seconds(2))
        let start = ContinuousClock.now
        let report = try gather(on: mac, limits: limits)
        #expect(report.lines == [notChecked] && .now - start < limits.whole, "\(report.text)")
        let count = mac.windowsRead
        #expect(count > 10)
        Thread.sleep(forTimeInterval: 0.3)
        #expect(mac.windowsRead <= count + 1)
    }
}
