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
/// As large as the right display, and beside it.
private let twin = Display(vendor: 3, product: 3, isMain: false, frame: right.frame.offsetBy(dx: 1692, dy: 0), usable: right.usable.offsetBy(dx: 1692, dy: 0))

/// All combinations of what decides, for each rule that compares what an application and macOS say about a window.
@Suite struct SourceRuleTests {
    /// Where an application and macOS have a window.
    private func place(_ window: Int, reported: CGRect, listed: CGRect, on mac: FakeMac) {
        mac.change(window) {
            ($0.frame, $0.listedSize) = (reported, listed.size)
            $0.listedAside = CGVector(dx: listed.minX - reported.minX, dy: listed.minY - reported.minY)
        }
    }

    // MARK: When a bar is the toolbar of a fullscreen window

    private enum Place: CaseIterable {
        case first, second, firstNarrower

        var fullscreen: CGRect {
            switch self {
            case .first: right.frame
            case .second: twin.frame
            case .firstNarrower: rect(3360, -1079, 1688, 3008)
            }
        }
        /// Hidden past the top edge.
        var toolbar: CGRect { rect(fullscreen.minX, -1120, fullscreen.width, 41) }
        var display: Int { self == .second ? 2 : 1 }
    }

    /// Nothing is said only if both sources have it at the top of the fullscreen window, one of them exactly and the other one but for a few points,
    /// and if macOS has that window in view. Otherwise something is always said, because it can be a lost panel.
    @Test(arguments: [true, false], bothRuns) func aBarIsAToolbarOnlyIfBothSourcesAllowIt(isNew: Bool, arguments: [String]) throws {
        for (reported, listed) in Place.allCases.flatMap({ first in Place.allCases.map { (first, $0) } }) {
            for (reportedBar, listedBar) in Place.allCases.flatMap({ first in Place.allCases.map { (first, $0) } }) {
                for (isInView, isReported) in [(true, true), (true, false), (false, true), (false, false)] {
                    let mac = FakeMac(displays: [center, right, twin])
                    if isNew { mac.open(new) }
                    let owner = isNew ? new : notes
                    let window = mac.add(owner, right.frame, kind: .fullscreen, offScreen: isInView ? nil : .otherSpace)
                    place(window, reported: reported.fullscreen, listed: listed.fullscreen, on: mac)
                    let bar = mac.add(owner, right.frame, kind: .other, reported: isReported, offScreen: .outsideEveryDisplay)
                    place(bar, reported: reportedBar.toolbar, listed: listedBar.toolbar, on: mac)
                    let report = try gather(arguments, on: mac)
                    // If its application does not report the bar, what that says about the window counts only if it is almost the same.
                    let isToolbar = isInView && listed.display == listedBar.display && (isReported
                        ? reported.display == reportedBar.display && (listed == listedBar || reported == reportedBar)
                        : listed == listedBar || listed.display == reported.display && reported == listedBar)
                    #expect((report.status == 0) == isToolbar, "\(reported) \(listed), \(reportedBar) \(listedBar), \(isInView) \(isReported): \(report.text)")
                }
            }
        }
    }

    /// Without numbers, the fullscreen window has to be where its application says. Another entry of its size changes nothing.
    @Test(arguments: [true, false], bothRuns) func aFullscreenWindowWithoutANumberNeedsAnEntryAtItsPlace(isNew: Bool, arguments: [String]) throws {
        for (isInView, hasOther, isReported) in [
            (true, true, true), (true, false, true), (false, true, true), (false, false, true), (true, true, false), (false, true, false),
        ] {
            let mac = FakeMac(displays: [center, right, twin], givesNumbers: false)
            if isNew { mac.open(new) }
            let owner = isNew ? new : notes
            mac.add(owner, right.frame, kind: .fullscreen, offScreen: isInView ? nil : .otherSpace)
            if hasOther { mac.add(owner, twin.frame, reported: false) }
            mac.add(owner, Place.first.toolbar, kind: .other, reported: isReported, offScreen: .outsideEveryDisplay)
            let report = try gather(arguments, on: mac)
            #expect((report.status == 0) == isInView, "\(isInView) \(hasOther) \(isReported): \(report.text)")
        }
    }

    /// The same few points.
    @Test(arguments: [true, false], bothRuns) func aFullscreenWindowWithoutANumberCanDifferByAFewPoints(isNew: Bool, arguments: [String]) throws {
        let mac = FakeMac(givesNumbers: false)
        if isNew { mac.open(new) }
        let window = mac.add(isNew ? new : notes, right.frame, kind: .fullscreen)
        place(window, reported: Place.firstNarrower.fullscreen, listed: right.frame, on: mac)
        mac.add(isNew ? new : notes, Place.first.toolbar, kind: .other, reported: false, offScreen: .outsideEveryDisplay)
        let report = try gather(arguments, on: mac)
        #expect(report.status == 0, "\(report.text)")
    }

    // MARK: Many windows

    /// The time grows with their number, and not with its square. That would take minutes with numbers. It is a few seconds, also on a busy Mac.
    @Test(arguments: [true, false]) func manyWindowsTakeNoLongTime(givesNumbers: Bool) throws {
        let mac = FakeMac(applications: [notes], givesNumbers: givesNumbers)
        for index in 0..<3000 { mac.add(notes, rect(CGFloat(100 + index % 60 * 20), CGFloat(100 + index / 60 * 10), 700, 500)) }
        let start = ContinuousClock.now
        #expect(try gather(on: mac).lines == [nothingLost])
        #expect(ContinuousClock.now - start < .seconds(100))
    }
}
