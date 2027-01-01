import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

private let bothRuns = [[], ["--dry-run"]]
private let nothingLost = "No windows out of reach on the visible Spaces. MSG: 1101"
private let notChecked = "Some windows could not be checked. Run the command again. ERR: 1015"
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
}
