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
}
