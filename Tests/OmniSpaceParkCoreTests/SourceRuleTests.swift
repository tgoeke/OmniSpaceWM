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

    /// Nothing is said only if each source has it exactly at the top of the fullscreen window, as that source has the window, and if macOS has that
    /// window in view. Otherwise something is always said, because it can be a lost panel.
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
                    // If its application does not report the bar, what that says about the window counts only if it is almost the same. A new one is
                    // not even asked for that.
                    let isToolbar = isInView && (isReported
                        ? reported == reportedBar && listed == listedBar
                        : listed == listedBar || !isNew && listed.display == reported.display && reported == listedBar)
                    #expect((report.status == 0) == isToolbar, "\(reported) \(listed), \(reportedBar) \(listedBar), \(isInView) \(isReported): \(report.text)")
                }
            }
        }
    }

    /// Where one source has a bar. All but the last two are on the display of `Place.first`.
    private enum BarPlace: CaseIterable {
        case hidden, shown, lower, acrossTheBottom, beside, onAnotherDisplay

        var frame: CGRect {
            switch self {
            case .hidden: rect(3360, -1120, 1692, 41)
            case .shown: rect(3360, -1079, 1692, 41)
            case .lower: rect(3360, 300, 1692, 41)
            case .acrossTheBottom: rect(3360, 1908, 1692, 41)
            case .beside: rect(6744, 300, 1692, 41)
            case .onAnotherDisplay: rect(5052, -1120, 1692, 41)
            }
        }
    }

    private struct Bar { var place: BarPlace, frame: CGRect }

    /// How far off a place, width or height can be.
    private static let deviations = [0.0, 2, -2, 3, -3, 10, -10, 12, -12, 18, -18, 20, -20, 21, -21]

    /// Every pair of places, with one value that is off in one of the sources or in both.
    private static func bars(_ deviations: [Double]) -> [(reported: Bar, listed: Bar)] {
        let changes = deviations.flatMap { off in off == 0 ? [CGRect.zero] : [(off, 0, 0, 0), (0, off, 0, 0), (0, 0, off, 0), (0, 0, 0, off)].map(rect) }
        func bar(_ place: BarPlace, _ change: CGRect) -> Bar {
            let (frame, size) = (place.frame, change.size)
            return Bar(place: place, frame: rect(
                frame.minX + change.origin.x, frame.minY + change.origin.y, frame.width + size.width, frame.height + size.height))
        }
        return BarPlace.allCases.flatMap { first in BarPlace.allCases.flatMap { second in changes.flatMap { change in
            [(change, .zero), (.zero, change), (change, change)].map { (bar(first, $0), bar(second, $1)) }
        } } }
    }

    /// The wanted result for one source: whether the bar is at the top edge of the fullscreen window, and whether it is hidden there.
    private func isAtTheTop(_ bar: Bar, of window: Place) -> (Bool, isHidden: Bool) {
        let (frame, parent) = (bar.frame, window.fullscreen)
        guard window == .second ? bar.place == .onAnotherDisplay : [.hidden, .shown].contains(bar.place), abs(frame.width - parent.width) <= 2
        else { return (false, false) }
        let (left, right, top, bottom) = (frame.minX - parent.minX, frame.maxX - parent.maxX, frame.minY + 1079, frame.maxY + 1079)
        if top < 0 { return (abs(left) <= 2 && bottom >= -1, true) }
        return (left >= -1 && right <= 1, false)
    }

    private func isToolbar(_ bar: (reported: Bar, listed: Bar), of window: (reported: Place, listed: Place)) -> Bool {
        let (reported, listed) = (isAtTheTop(bar.reported, of: window.reported), isAtTheTop(bar.listed, of: window.listed))
        return reported.0 && listed.0 && (reported.isHidden || listed.isHidden)
    }

    /// Version 0.1.4 looked only at the entry of macOS. Whatever passes as a toolbar now has to pass there too.
    private func wasSilent(_ bar: CGRect, of window: CGRect, on displays: [Display]) -> Bool {
        !displays.lose(bar, isOrdinary: false) || displays.contains {
            window.isInside($0.frame) && bar.minY < $0.frame.minY && bar.maxY >= $0.frame.minY - 1
                && abs(bar.minX - window.minX) <= 2 && abs(bar.width - window.width) <= 2
        }
    }

    private static let windows = Place.allCases.flatMap { first in Place.allCases.map { (reported: first, listed: $0) } }

    @Test func theToolbarRuleIsNoMoreLenientThanBefore() {
        let displays = [center, right, twin]
        for window in Self.windows {
            for bar in Self.bars(Self.deviations) {
                let isHidden = displays.hide(
                    TwoPlaces(reported: bar.reported.frame, listed: bar.listed.frame),
                    of: TwoPlaces(reported: window.reported.fullscreen, listed: window.listed.fullscreen))
                #expect(isHidden == isToolbar(bar, of: window), "\(window) \(bar)")
                #expect(!isHidden || wasSilent(bar.listed.frame, of: window.listed.fullscreen, on: displays), "\(window) \(bar)")
            }
        }
    }

    /// The same for whole runs, with a panel that its application reports. What a new application has out of reach counts only if macOS has it there too.
    @Test(arguments: [true, false], [true, false]) func aLostPanelIsNoToolbar(givesNumbers: Bool, isNew: Bool) throws {
        let displays = [center, right, twin]
        for window in Self.windows {
            for bar in Self.bars([0, 3, 12, -18, 21]) {
                let (reported, listed) = (bar.reported.frame, bar.listed.frame)
                let (isReportedLost, isListedLost) = (displays.lose(reported, isOrdinary: false), displays.lose(listed, isOrdinary: false))
                let isToolbar = isToolbar(bar, of: window)
                guard isToolbar || isReportedLost && isListedLost else { continue }
                // Without numbers, an entry at the place of a toolbar can be a toolbar that a new application does not report.
                if !givesNumbers, isNew || isToolbar && window.reported != window.listed { continue }
                // While such an application opens, the window has to be where it says.
                if isToolbar, isNew, window.reported.display != window.listed.display { continue }
                let mac = FakeMac(displays: displays, givesNumbers: givesNumbers)
                if isNew { mac.open(new) }
                let owner = isNew ? new : notes
                place(mac.add(owner, right.frame, kind: .fullscreen), reported: window.reported.fullscreen, listed: window.listed.fullscreen, on: mac)
                let isOnScreen = displays.contains { $0.frame.intersects(listed) }
                place(mac.add(owner, right.frame, kind: .other, offScreen: isOnScreen ? nil : .outsideEveryDisplay), reported: reported, listed: listed, on: mac)
                let report = try gather(on: mac)
                // Without a number, one that is further apart has no entry of its own.
                if isToolbar, !givesNumbers, TwoPlaces(reported: reported, listed: listed).areApart { continue }
                #expect((report.status == 0) == isToolbar, "\(window) \(bar): \(report.text)")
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

    /// Without its number, a fullscreen window that is a few points aside is only a guess. That hides no panel that the application reports.
    @Test(arguments: [true, false], [[], ["--all"], ["--dry-run"]]) func aGuessedFullscreenWindowHidesNoReportedPanel(panelGivesNumber: Bool, arguments: [String]) throws {
        for (reported, listed, isGuess) in [
            (Place.firstNarrower, Place.first, true), (.first, .firstNarrower, true), (.first, .first, false), (.firstNarrower, .firstNarrower, false),
        ] {
            let mac = FakeMac()
            let window = mac.add(notes, right.frame, kind: .fullscreen)
            place(window, reported: reported.fullscreen, listed: listed.fullscreen, on: mac)
            let panel = mac.add(notes, right.frame, kind: .other, offScreen: .outsideEveryDisplay)
            place(panel, reported: reported.toolbar, listed: listed.toolbar, on: mac)
            mac.change(window) { $0.givesNumber = false }
            mac.change(panel) { $0.givesNumber = panelGivesNumber }
            let report = try gather(arguments, on: mac)
            #expect(report.text.contains("ERR: 1013") == isGuess && (report.status == 0) == !isGuess, "\(reported) \(listed): \(report.text)")
        }
    }

    /// Another bar of the same size in the fullscreen window, and no numbers. Every place is the same for both sources.
    @Test(arguments: [true, false], bothRuns) func anExactToolbarIsNoEntryOfAnotherBar(isReported: Bool, arguments: [String]) throws {
        let above = Display(
            vendor: 4, product: 4, isMain: false, frame: center.frame.offsetBy(dx: 0, dy: -center.frame.height),
            usable: center.usable.offsetBy(dx: 0, dy: -center.frame.height))
        for (displays, isNew) in [([center, above], false), ([center, above], true), ([center], false), ([center], true)] {
            // The last one is a point past the edge. Then it can be the other bar, unless that is reported.
            for bar in [rect(0, 300, 3360, 41), rect(0, 1849, 3360, 41)] + (isReported ? [rect(0, 1850, 3360, 41)] : []) {
                let mac = FakeMac(displays: displays, givesNumbers: false)
                if isNew { mac.open(new) }
                let owner = isNew ? new : notes
                mac.add(owner, center.frame, kind: .fullscreen)
                mac.add(owner, bar, kind: .other)
                mac.add(owner, rect(0, -41, 3360, 41), kind: .other, reported: isReported, offScreen: displays.count > 1 ? nil : .outsideEveryDisplay)
                let report = try gather(arguments, on: mac)
                #expect(report.status == 0, "\(displays.count) \(isNew) \(bar): \(report.text)")
            }
        }
    }

    /// The same, but the other bar is out of reach for one of the sources.
    @Test(arguments: [true, false], bothRuns) func anExactToolbarHidesNoOtherBar(isNew: Bool, arguments: [String]) throws {
        for (reported, listed) in [(rect(0, 1850, 3360, 41), rect(0, 1870, 3360, 41)), (rect(0, 1870, 3360, 41), rect(0, 1870, 3360, 41)),
            // Its application has both at the same place, so the one entry there explains only one.
            (rect(0, -41, 3360, 41), rect(30, -41, 3360, 41)), (rect(0, -41, 3360, 41), rect(0, -41, 3390, 41))] {
            let mac = FakeMac(displays: [center], givesNumbers: false)
            if isNew { mac.open(new) }
            let owner = isNew ? new : notes
            mac.add(owner, center.frame, kind: .fullscreen)
            place(mac.add(owner, reported, kind: .other), reported: reported, listed: listed, on: mac)
            mac.add(owner, rect(0, -41, 3360, 41), kind: .other, offScreen: .outsideEveryDisplay)
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1, "\(reported) \(listed): \(report.text)")
        }
    }

    // MARK: When two sizes matter

    /// The window reaches over the left edge, where 100 points must be in view. Each place counts with the size of the one source and with that of
    /// the other. A difference of up to 10 points in a position or a width decides nothing, and the height never does here.
    @Test func twoSizesMatterOnlyIfTheyDecide() throws {
        for (reportedEdge, listedEdge) in [(-600.0, -600.0), (-604, -600), (-600, -604)] {
            for (reportedWidth, listedWidth) in [690, 698, 702, 710, 760].flatMap({ first in [690.0, 698, 702, 710, 760].map { (Double(first), $0) } }) {
                for (height, arguments) in [(600.0, []), (580, []), (600, ["--dry-run"]), (580, ["--dry-run"])] {
                    let mac = FakeMac()
                    let window = mac.add(notes, inView)
                    place(window, reported: rect(reportedEdge, 300, reportedWidth, 600), listed: rect(listedEdge, 300, listedWidth, height), on: mac)
                    let report = try gather(arguments, on: mac)
                    let (reported, listed) = (reportedEdge + reportedWidth >= 100, listedEdge + listedWidth >= 100)
                    let (edge, isClose) = (max(reportedEdge, listedEdge), abs(reportedWidth - listedWidth) <= 10)
                    func isInReach(_ width: Double) -> Bool { edge + (isClose ? max(reportedWidth, listedWidth) : width) >= 100 }
                    let isMoved = !reported && (!listed || !isInReach(reportedWidth))
                    let isSaid = reported && !listed && !isInReach(listedWidth)
                    let code = isMoved ? arguments.isEmpty ? "MSG: 1104" : "MSG: 1103" : isSaid ? "ERR: 1015" : "MSG: 1101"
                    let text = "\(reportedEdge) \(reportedWidth), \(listedEdge) \(listedWidth) \(height) \(arguments): \(report.text)"
                    #expect(report.text.contains(code) && mac.requests.isEmpty == (!isMoved || !arguments.isEmpty), "\(text)")
                    #expect(isMoved || isSaid || report.lines == [nothingLost], "\(text)")
                }
            }
        }
    }

    /// The same for the height, at the top of the display, where the menu bar leaves 100 points less.
    @Test(arguments: [700.0, 760]) func aCloseHeightDecidesNothing(listedWidth: Double) throws {
        for (reportedHeight, listedHeight) in [690, 698, 702, 710, 760].flatMap({ first in [690.0, 698, 702, 710, 760].map { (Double(first), $0) } }) {
            let mac = FakeMac()
            let window = mac.add(notes, inView)
            place(window, reported: rect(300, -570, 700, reportedHeight), listed: rect(300, -570, listedWidth, listedHeight), on: mac)
            let report = try gather(on: mac)
            let (reported, listed) = (reportedHeight >= 700, listedHeight >= 700)
            let code = reported == listed ? reported ? "1101" : "1104" : abs(reportedHeight - listedHeight) <= 10 ? "1101" : reported ? "1015" : "1104"
            #expect(report.text.contains(code) && mac.requests.isEmpty == (code != "1104"), "\(reportedHeight) \(listedHeight): \(report.text)")
        }
    }

    /// One whose two places were apart at first is compared again just before its move.
    @Test func anotherHeightMovesNoWindowInReach() throws {
        let mac = FakeMac()
        mac.add(notes, rect(4953, 200, 749, 600))
        mac.change(0) { ($0.listedSize, $0.listedAside) = (CGSize(width: 749, height: 580), CGVector(dx: -300, dy: 0)) }
        mac.afterSecondLook { $0.change(0) { $0.listedAside = CGVector(dx: -3, dy: 0) } }
        let report = try gather(on: mac)
        #expect(mac.requests.isEmpty && !report.text.contains("MSG: 1104"), "\(report.text)")
    }

    // MARK: When an entry belongs to a window without a number

    /// The same as with a number, as long as the two places and sizes are at most 10 points apart: at the limit of reach, it stays where it is.
    /// Further apart, nobody knows whose entry it is, so it is moved if its application has it out of reach, and otherwise there is a message.
    @Test(arguments: [true, false], [[], ["--all"]]) func aFewPointsDecideNothingWithoutANumber(givesNumber: Bool, all: [String]) throws {
        for (reported, listed) in [-11.0, -10, -4, -2, -1, 0, 1, 2, 4, 10, 11].flatMap({ aside in [4953.0, 4952, 5000].map { ($0, $0 + aside) } }) {
            for (width, arguments) in [(800.0, all), (805, all), (800, all + ["--dry-run"]), (805, all + ["--dry-run"])] {
                let mac = FakeMac(givesNumbers: givesNumber)
                place(mac.add(notes, inView), reported: rect(reported, 200, 800, 600), listed: rect(listed, 200, width, 600), on: mac)
                let report = try gather(arguments, on: mac)
                // 100 points must be in reach.
                let (isReportedLost, isListedLost) = (reported > 4952, listed > 4952)
                let isApart = abs(listed - reported) > 10
                let isToMove = !all.isEmpty || isReportedLost && isListedLost || isApart && (isReportedLost || givesNumber)
                let text = "\(reported) \(listed) \(width) \(arguments): \(report.text)"
                #expect(report.text.contains(arguments.contains("--dry-run") ? "MSG: 1103" : "MSG: 1104") == isToMove, "\(text)")
                #expect(mac.requests.isEmpty == (!isToMove || arguments.contains("--dry-run")), "\(text)")
                if !isToMove, !isApart { #expect(report.lines == [nothingLost], "\(text)") }
                if !isToMove, isApart, isListedLost { #expect(report.status == 1, "\(text)") }
            }
        }
    }

    /// If another entry can be its own, nobody knows whether it is in reach. The dry run names what the run moves.
    @Test(arguments: [800.0, 804], [-4.0, 4]) func twoEntriesSettleNothingWithoutANumber(width: Double, other: Double) throws {
        for (arguments, code) in [([], "MSG: 1104"), (["--dry-run"], "MSG: 1103")] {
            let mac = FakeMac(givesNumbers: false)
            place(mac.add(notes, inView), reported: rect(4953, 200, 800, 600), listed: rect(4949, 200, width, 600), on: mac)
            mac.add(notes, rect(4953 + other, 203, width, 600), reported: false)
            let report = try gather(arguments, on: mac)
            #expect(report.text.contains(code) && mac.requests.isEmpty == !arguments.isEmpty, "\(report.text)")
        }
    }

    // MARK: When a dry run drops a window

    private enum Start: CaseIterable { case inView, onAnotherSpace }
    private enum Change: CaseIterable {
        case none, leaves, comesBack, closes, isMinimized, isHidden, isHiddenEarly, isFullscreen, isDialog, isPutBack

        func apply(to mac: FakeMac) {
            switch self {
            case .none: break
            case .leaves: mac.change(0) { ($0.isListed, $0.offScreen) = (false, .otherSpace) }
            case .comesBack: mac.change(0) { ($0.isListed, $0.offScreen) = (true, nil) }
            case .closes: mac.change(0) { $0.isClosed = true }
            case .isMinimized: mac.change(0) { $0.kind = .minimized }
            case .isHidden, .isHiddenEarly: mac.hide(notes)
            case .isFullscreen: mac.change(0) { $0.kind = .fullscreen }
            case .isDialog: mac.change(0) { $0.kind = .other }
            case .isPutBack: mac.change(0) { $0.frame = elsewhere }
            }
        }
    }

    /// It names what this run would have moved: a window that is still to be moved. One that macOS had in view has to be there still. Whether its
    /// application gives numbers changes nothing.
    @Test(arguments: [true, false], [[], ["--all"]]) func aDryRunDropsAWindowThatNeedsNoMoveAnyMore(givesNumbers: Bool, all: [String]) throws {
        for start in Start.allCases {
            for change in Change.allCases {
                for hasOther in [false, true] {
                    let mac = FakeMac(givesNumbers: givesNumbers)
                    mac.add(notes, all.isEmpty ? lost : inView, offScreen: start == .inView ? nil : .otherSpace)
                    // Another one of its size, which its application does not report.
                    if hasOther { mac.add(notes, CGRect(origin: CGPoint(x: 300, y: 900), size: mac.frames[0].size), reported: false) }
                    if change == .isHiddenEarly {
                        mac.atEachStep { mac, _ in if mac.asked.contains("Notes") { change.apply(to: mac) } }
                    } else {
                        mac.beforeLastList(change.apply)
                    }
                    let report = try gather(all + ["--dry-run"], on: mac)
                    let isStillToMove = change == .none || change == .comesBack || change == .leaves && start == .onAnotherSpace
                    #expect(report.text.contains("MSG: 1103") == isStillToMove, "\(start) \(change) \(hasOther): \(report.text)")
                    #expect(mac.requests.isEmpty)
                }
            }
        }
    }

    // MARK: When an entry of a new application is a helper

    /// One that no window without a number can have: each ordinary one has an entry of its own. Otherwise it can be that one, and is lost.
    @Test(arguments: bothRuns) func anEntryIsNoHelperIfItCanBeAWindowWithoutANumber(arguments: [String]) throws {
        let wider = rect(500, 1790, 480, 100)
        let cases: [(windows: [(AppWindow.Kind, CGRect, CGRect?)], isSaid: Bool)] = [
            // The same place, and another size.
            ([(.ordinary, behindTheDock, wider)], true), ([(.ordinary, wider, behindTheDock)], true), ([(.ordinary, behindTheDock, behindTheDock)], true),
            // Two sizes, of which only one is in reach.
            ([(.ordinary, rect(500, 1690, 440, 200), rect(500, 1690, 440, 110))], false), ([(.ordinary, rect(500, 5, 440, 160), rect(500, 5, 440, 115))], true),
            // A bar of its application, and one that it does not report.
            ([(.other, behindTheDock, wider)], false), ([(.ordinary, elsewhere, elsewhere), (.other, wider, behindTheDock)], false),
            // Another size and another place.
            ([(.ordinary, elsewhere, behindTheDock)], true), ([(.ordinary, elsewhere, elsewhere), (.ordinary, inView, behindTheDock)], true),
            // Two entries at its place. It can have only one of them.
            ([(.ordinary, elsewhere, elsewhere), (.ordinary, behindTheDock, wider), (.other, rect(500, 1790, 300, 100), nil)], true),
        ]
        for (index, (windows, isSaid)) in cases.enumerated() {
            let mac = FakeMac(displays: withDock, givesNumbers: false)
            mac.open(new)
            for (kind, reported, listed) in windows {
                let window = mac.add(new, reported, kind: kind, reported: listed != nil)
                place(window, reported: reported, listed: listed ?? reported, on: mac)
            }
            let report = try gather(arguments, on: mac)
            #expect(report.lines == [isSaid ? notChecked : nothingLost], "\(index): \(report.text)")
        }
    }

    // MARK: Slow answers

    /// Each answer about a new application comes within the time of one request: first whether it may be controlled, then the list, and then each
    /// element of it. Not each is a window.
    @Test(arguments: [0, 2], [0, 0.56]) func eachAnswerOfANewApplicationCounts(others: Int, mayControlTakes: Double) throws {
        let mac = FakeMac(displays: withDock, mayControlTakes: mayControlTakes)
        mac.open(new)
        for _ in 0..<others { mac.change(mac.add(new, elsewhere, kind: .other, listed: false)) { $0.isNoWindow = true } }
        mac.add(new, behindTheDock, kind: .other)
        mac.slowDown(by: 0.56) { $0 == new.pid }
        let report = try gather(on: mac)
        #expect(report.lines == [nothingLost], "\(report.text)")
    }

    /// The same for one that was open at the start.
    @Test func eachAnswerOfAnApplicationCounts() throws {
        let mac = FakeMac()
        for _ in 0..<6 { mac.change(mac.add(notes, elsewhere, kind: .other, listed: false)) { $0.isNoWindow = true } }
        mac.add(notes, elsewhere)
        mac.slowDown(by: 0.1)
        var limits = Limits(Settings())
        (limits.request, limits.reading, limits.settle, limits.secondLook) = (.milliseconds(250), .milliseconds(400), .zero, .zero)
        let report = try gather(on: mac, limits: limits)
        #expect(report.lines == [nothingLost], "\(report.text)")
    }

    // MARK: Corrections after a move

    /// macOS lists it beyond every display, so it is moved. Its application puts it back where it was, which is almost where it should go, but it is
    /// too wide there. If it has left for another Space meanwhile, it is left alone.
    @Test(arguments: [true, false]) func aWindowThatHasLeftIsNotResized(hasLeft: Bool) throws {
        for origin in [CGPoint(x: 1, y: 30), CGPoint(x: 300, y: 300)] {
            let wide = CGRect(origin: origin, size: CGSize(width: 3500, height: 700))
            let mac = FakeMac()
            mac.add(notes, wide, offScreen: .outsideEveryDisplay)
            mac.change(0) { ($0.listedAside, $0.staysAside) = (CGVector(dx: 6000, dy: 0), true) }
            mac.afterFirstMove { $0.change(0) { ($0.frame, $0.offScreen) = (wide, hasLeft ? .otherSpace : .outsideEveryDisplay) } }
            let report = try gather(on: mac)
            #expect((mac.requests.count == 1) == hasLeft && report.status == 1, "\(origin): \(mac.requests) \(report.text)")
        }
    }

    /// One that is where it should go gets its size, also if its two places agree now.
    @Test func aWindowAtItsPlaceIsStillResized() throws {
        let mac = FakeMac()
        mac.add(notes, rect(300, 300, 3500, 700))
        mac.change(0) { $0.listedAside = CGVector(dx: 900, dy: 0) }
        let report = try gather(on: mac)
        #expect(mac.requests.contains { if case .size = $0 { true } else { false } } && report.text.contains("MSG: 1104"), "\(mac.requests) \(report.text)")
    }

    // MARK: Many windows

    /// No window is compared with all the others for each step. With numbers, that took two minutes here. More windows would take too long on a busy Mac.
    @Test(arguments: [true, false]) func manyWindowsTakeNoLongTime(givesNumbers: Bool) throws {
        let mac = FakeMac(applications: [notes], givesNumbers: givesNumbers)
        for index in 0..<1000 { mac.add(notes, rect(CGFloat(100 + index % 60 * 20), CGFloat(100 + index / 60 * 10), 700, 500)) }
        let start = ContinuousClock.now
        #expect(try gather(on: mac).lines == [nothingLost])
        #expect(ContinuousClock.now - start < .seconds(100))
    }
}
