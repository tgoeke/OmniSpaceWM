import CoreGraphics
import Foundation
import Testing

@testable import OmniSpaceParkCore

/// Always gives the same numbers for the same `state`.
private struct SameNumbers: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var number = state
        number = (number ^ (number >> 30)) &* 0xBF58_476D_1CE4_E5B9
        number = (number ^ (number >> 27)) &* 0x94D0_49BB_1331_11EB
        return number ^ (number >> 31)
    }
}

extension FakeMac.Window {
    fileprivate var isAway: Bool { kind == .minimized || kind == .fullscreen }
}

private let farAway = rect(9000, 0, 800, 600)
/// Wholly within the menu bar.
private let underTheMenuBar = rect(700, 2, 440, 26)

/// A window that is opened during the run, and what it is then.
private struct Opening: Sendable {
    var (step, window): (Int, Int)
    var isReported: Bool
    var offScreen: FakeMac.OffScreen?

    /// Nobody has it before that.
    func prepare(_ mac: FakeMac) { mac.change(window) { ($0.isReported, $0.isListed, $0.offScreen) = (false, false, nil) } }
    func open(_ mac: FakeMac) { mac.change(window) { ($0.isReported, $0.isListed, $0.offScreen) = (isReported, offScreen == nil, offScreen) } }
}

/// Invented windows, with up to two changes at any step of a run.
@Suite struct RandomRunTests {
    private enum Change: CaseIterable, Sendable {
        case closes, isMinimized, isFullscreen, isMoved, isClosedForApplication, comesApart, isLost, isRestored, isRestoredApart
        case isLostForItsApplication, goesToAnotherSpace, comesBack, isRefused, isOffByOne, isOffByOneForMacOS

        /// Whether its application has the window in reach at another place after it.
        var isMove: Bool { [.isMoved, .isOffByOne, .isOffByOneForMacOS].contains(self) }

        /// Whether it can put a window out of reach, by at least one of its places.
        var isBad: Bool { [.comesApart, .isLost, .isRestoredApart, .isLostForItsApplication].contains(self) }

        func apply(to window: inout FakeMac.Window) {
            switch self {
            case .closes: window.isClosed = true
            case .isMinimized: window.kind = .minimized
            case .isFullscreen: window.kind = .fullscreen
            case .isMoved: window.frame.origin = elsewhere.origin
            case .isClosedForApplication: window.isClosedForApplication = true
            case .comesApart: window.listedAside = CGVector(dx: -900, dy: 0)
            case .isLost: window.frame.origin = lost.origin
            // macOS still lists it where it was.
            case .isLostForItsApplication:
                let listed = window.listed
                window.frame.origin = lost.origin
                window.listedAside = CGVector(dx: listed.minX - lost.minX, dy: listed.minY - lost.minY)
            case .goesToAnotherSpace: (window.isListed, window.offScreen) = (false, .otherSpace)
            case .comesBack: if window.offScreen == .otherSpace { (window.isListed, window.offScreen) = (true, nil) }
            case .isRefused: if window.offScreen != .otherSpace { (window.isListed, window.offScreen) = (false, .refused) }
            // At the limit of reach.
            case .isOffByOne: if window.listedAside == .zero { (window.frame.origin, window.listedAside) = (CGPoint(x: 4953, y: 200), CGVector(dx: -1, dy: 0)) }
            case .isOffByOneForMacOS: if window.listedAside == .zero { (window.frame.origin, window.listedAside) = (CGPoint(x: 4952, y: 200), CGVector(dx: 1, dy: 0)) }
            case .isRestored: if window.isAway { window.kind = .ordinary }
            case .isRestoredApart: if window.isAway { (window.kind, window.listedAside) = (.ordinary, CGVector(dx: -900, dy: 0)) }
            }
        }
    }

    /// Other ones for a longer run by hand: RANDOM_SEEDS=11-500.
    private static let seeds: ClosedRange<Int> = {
        let ends = ProcessInfo.processInfo.environment["RANDOM_SEEDS"]?.split(separator: "-").compactMap { Int($0) } ?? []
        return ends.count == 2 && ends[0] <= ends[1] ? ends[0]...ends[1] : 1...10
    }()

    private typealias Step = (step: Int, window: Int, change: Change)

    /// Whether the run could know all of its changes: they came before the list that decided, and that showed something new, or its
    /// application was asked after them.
    private func isJudged(_ window: FakeMac.Window, _ own: [Step], _ opening: Opening?, on mac: FakeMac) -> Bool {
        if let opening {
            guard opening.step <= mac.lastListAt else { return false }
            // Its application is asked at most once, after the last list. What only it knows is not found.
            if window.lookedAt == 0 { return own.allSatisfy { $0.step <= mac.lastListAt } }
        }
        // Its application is wrong if it calls it closed, and the window is still there.
        if own.allSatisfy({ $0.change == .isClosedForApplication }) { return true }
        let isSeen = mac.hasChangedInTheLastList(window.id)
        guard own.allSatisfy({ $0.step <= mac.lastListAt && (isSeen || $0.step < window.lookedAt) }) else { return false }
        // Somebody moves it between the last two looks, so it can be seen.
        return window.listedAside == .zero || !own.contains { $0.change.isMove && $0.step > mac.firstOfTheLastListsAt }
    }

    /// Whether the report has to say something because of it.
    private func isMissed(_ window: FakeMac.Window, _ openings: [Opening], on mac: FakeMac) -> Bool {
        let opening = openings.first { $0.window == window.id }
        guard !window.isClosed, window.kind != .minimized, window.offScreen != .otherSpace else { return false }
        // At the limit, one of its places in reach is enough.
        if abs(window.listedAside.dx) == 1, mac.displays.reach(window.frame) || mac.displays.reach(window.listed) { return false }
        let isOrdinary = window.kind != .other
        // Before the first step, it was there like any other one.
        if let opening, opening.step > 1, window.lookedAt == 0 {
            // Like the helpers that many applications have on other layers.
            guard window.layer == 0 else { return false }
            // Without numbers, it cannot be told from one of its size that its application reports, but that is not in the last list.
            let isMixedUp = !(mac.givesNumbers && mac.windows.allSatisfy(\.givesNumber)) && mac.windows.contains { other in
                let isListed = other.isListed && other.kind != .minimized && !openings.contains { $0.window == other.id && $0.step >= mac.lastListAt - 1 }
                return other.id != window.id && !isListed && other.pid == window.pid && other.frame.size == window.frame.size
            }
            if isMixedUp { return false }
            let isBar = window.isReported && !window.isClosedForApplication && !isOrdinary
            return mac.displays.lose(window.listed, isOrdinary: !isBar)
        }
        // Only macOS says where it is. One that was there before its application was read, and that it never reported, belongs under the Dock.
        guard window.isReported, !window.isClosedForApplication else {
            let isSeen = window.layer == 0 && window.frame.width >= WindowList.smallest.width || window.lastKind != nil
            return isSeen && mac.displays.lose(window.listed, isOrdinary: window.lastKind.map { $0 != .other } ?? false)
        }
        if mac.displays.lose(window.frame, isOrdinary: isOrdinary) { return true }
        // Without numbers, another window of the same size can be at its place: one that is not reported, or a fullscreen one.
        let isHidden = !(mac.givesNumbers && window.givesNumber) && mac.windows.contains {
            $0.id != window.id && (!$0.isReported || $0.kind == .fullscreen) && $0.pid == window.pid && $0.frame.size == window.frame.size
        }
        return window.listedAside != .zero && window.kind != .fullscreen && !isHidden
    }

    /// Whether nothing is wrong with a window in view. Somebody who moves it twice can take it back to where it was before its move.
    private func isRight(_ window: FakeMac.Window, _ own: [Step], on mac: FakeMac) -> Bool {
        window.kind != .minimized && window.offScreen != .otherSpace && window.listedAside == .zero && mac.displays.reach(window.frame) && own.count { $0.change == .isMoved } < 2
    }

    /// How many windows of the application the report calls out of reach or invisible at the end.
    private func mentions(of application: Application, in report: Report) -> Int {
        var (errors, misplaced, block) = (0, 0, 0)
        for line in report.lines {
            let number = line.split(separator: " ").compactMap { Int($0) }.first ?? 1
            if line.hasPrefix("  \(application.name): ") { block = Int(line.split(separator: " ").last ?? "") ?? 0 }
            if line.contains("MSG: 1105") {
                if line.contains("(\(application.name)) may be") { misplaced += number }
            } else if line.hasSuffix("MSG: 1103") || line.contains("ERR: ") {
                errors += block + (line.contains("(\(application.name)") || line.contains(", \(application.name)") ? number : 0)
            }
            if line.contains("MSG: ") || line.contains("ERR: ") { block = 0 }
        }
        return max(errors, misplaced)
    }

    /// Nothing that is out of reach may be missed in silence, and nothing that is in reach may be moved. A window that was changed itself
    /// is judged for the first only if the run could know that.
    @Test(arguments: seeds) func missesNothingInSilenceAndMovesNoGoodWindow(seed: Int) throws {
        var random = SameNumbers(state: UInt64(seed))
        for run in 1...2000 {
            // If each window has its own application, the report must name that, or say that something was not checked. Otherwise the
            // message about one window could hide that another one was missed.
            let owners = (1...4).map { app($0, "App\($0)") }
            let areAlone = Bool.random(using: &random)
            let applications = areAlone ? owners : [notes, safari]
            // Some put a window back after its move.
            var behaviors: [Int32: FakeMac.Behavior] = [:]
            for owner in applications where Int.random(in: 0..<5, using: &random) == 0 {
                behaviors[owner.pid] = [.movesBackAtOnce, .movesBack, .movesBackLater, .ignoresMoves].randomElement(using: &random)
            }
            let mac = FakeMac(
                displays: Bool.random(using: &random) ? desk : [centerWithDock, right], applications: applications, behaviors: behaviors,
                givesNumbers: Int.random(in: 0..<3, using: &random) > 0)
            var (text, good) = ("seed \(seed), run \(run)", Set<Int>())
            text += (mac.givesNumbers ? "" : ", without numbers") + (mac.displays == desk ? "" : ", with a Dock") + (behaviors.isEmpty ? "" : ", \(behaviors)")
            var openings: [Opening] = []
            let count = Int.random(in: 1...4, using: &random)
            for index in 0..<count {
                let kind = [AppWindow.Kind.ordinary, .ordinary, .other, .fullscreen, .minimized].randomElement(using: &random) ?? .ordinary
                let place = Int.random(in: 0..<6, using: &random)
                let isReported = Int.random(in: 0..<4, using: &random) > 0
                let layer = isReported && kind != .fullscreen ? [0, 0, 3, 8].randomElement(using: &random) ?? 0 : 0
                let owner = areAlone ? owners[index] : Bool.random(using: &random) ? notes : safari
                var frame = [inView, lost, lost, farAway, behindTheDock, underTheMenuBar][place]
                let isOpened = kind != .minimized && Int.random(in: 0..<4, using: &random) == 0
                // Only the size of an ordinary one does not matter.
                let isSmall = !isOpened && isReported && kind == .ordinary && Int.random(in: 0..<4, using: &random) == 0
                if isSmall { frame.size = CGSize(width: 38, height: 300) }
                let isApart = isReported && [.ordinary, .other].contains(kind) && Int.random(in: 0..<3, using: &random) == 0
                // macOS can list it beyond every display, although its application has it in reach.
                let isFarApart = isApart && place == 0 && Bool.random(using: &random)
                let isOffScreen = place == 3 || isFarApart
                let id = mac.add(owner, frame, kind: kind, reported: isReported, offScreen: isOffScreen ? .outsideEveryDisplay : nil, layer: layer)
                if isApart { mac.change(id) { $0.listedAside = CGVector(dx: isFarApart ? 6000 : -900, dy: 0) } }
                let hasNumber = Int.random(in: 0..<6, using: &random) > 0
                if !hasNumber { mac.change(id) { $0.givesNumber = false } }
                if isOpened {
                    let step = Int.random(in: 1...30, using: &random)
                    openings.append(Opening(step: step, window: id, isReported: isReported, offScreen: isOffScreen ? .outsideEveryDisplay : nil))
                }
                if place == 0, !isApart { good.insert(id) }
                text += ", \(owner.name) \(kind) at \(frame.minX)\(isApart ? " and \(isFarApart ? "far away" : "elsewhere")" : "")"
                    + "\(isSmall ? " small" : "") layer \(layer) \(isReported ? "" : "not ")reported"
                    + (hasNumber ? "" : " without a number") + (isOpened ? " opened at step \(openings.last?.step ?? 0)" : "")
            }
            var changes: [Step] = []
            for _ in 0..<Int.random(in: 0...2, using: &random) {
                let change = Change.allCases.randomElement(using: &random) ?? .closes
                let next = (step: Int.random(in: 1...30, using: &random), window: Int.random(in: 0..<count, using: &random), change: change)
                changes.append(next)
                if change.isBad { good.remove(next.window) }
                text += ", \(next.window) \(change) at step \(next.step)"
            }
            // At the limit, only macOS has it in reach. If it does not say where the window is, the place of the application has to do.
            for next in changes where next.change == .isOffByOne {
                let others = changes.filter { $0.window == next.window }.map(\.change)
                if others.contains(.isRefused) || others.contains(.goesToAnotherSpace) { good.remove(next.window) }
            }
            for opening in openings { opening.prepare(mac) }
            mac.atEachStep { [changes, openings] mac, step in
                for opening in openings where opening.step == step { opening.open(mac) }
                for change in changes where change.step == step && !openings.contains(where: { $0.window == change.window && $0.step > step }) {
                    mac.change(change.window, change.change.apply)
                }
            }
            let arguments = Bool.random(using: &random) ? [] : ["--dry-run"]
            let report = try gather(arguments, on: mac)
            let windows = mac.windows
            func opening(_ window: FakeMac.Window) -> Opening? { openings.first { $0.window == window.id } }
            let judged = windows.filter { window in isJudged(window, changes.filter { $0.window == window.id }, opening(window), on: mac) }
            let missed = judged.filter { isMissed($0, openings, on: mac) }
            if !missed.isEmpty { #expect(report.status != 0, "\(text) \(arguments): \(report.text)") }
            // Each one counts, because the message about one window could hide that another one was missed. Without numbers, two can be mixed up.
            for (pid, missed) in Dictionary(grouping: missed, by: \.pid) where !report.text.contains("ERR: 1015") && !report.text.contains("ERR: 1009") {
                guard let owner = mac.applications.first(where: { $0.pid == pid }) else { continue }
                #expect(mentions(of: owner, in: report) >= (mac.givesNumbers && missed.allSatisfy(\.givesNumber) ? missed.count : 1), "\(missed.map(\.id)) missing, \(text) \(arguments): \(report.text)")
            }
            // And nothing is said about a window that is right, or right again, unless something was not settled.
            for window in judged where areAlone && behaviors[window.pid] == nil && !report.text.contains("ERR: 1015") && isRight(window, changes.filter({ $0.window == window.id }), on: mac) {
                #expect(mentions(of: owners[window.id], in: report) == 0, "\(window.id) is right, \(text) \(arguments): \(report.text)")
            }
            // All were right from the start, and somebody only used them meanwhile. Without numbers, two can be mixed up then.
            let isUsed = changes.allSatisfy { [.closes, .isMinimized, .isMoved, .isRestored, .goesToAnotherSpace, .comesBack].contains($0.change) }
            if good.count == count, isUsed, mac.givesNumbers && windows.allSatisfy(\.givesNumber) || changes.isEmpty {
                #expect(report.status == 0, "\(text) \(arguments): \(report.text)")
            }
            for request in mac.requests {
                if case .position(let id, _) = request { #expect(!good.contains(id), "\(text) \(arguments): \(report.text)") }
            }
            for (window, readAt) in mac.needlessMoves {
                let isKnown = (changes.filter { $0.window == window }.map(\.step) + openings.filter { $0.window == window }.map(\.step)).allSatisfy { $0 < readAt }
                #expect(!isKnown, "\(window) was moved, \(text) \(arguments): \(report.text)")
            }
        }
    }

    /// One window, and another one that somebody drags at the first of the last two looks. That is no reason for a message, so each one
    /// is about the first window, which can change at any step, also between the two looks.
    @Test(arguments: seeds) func judgesAWindowAlone(seed: Int) throws {
        var random = SameNumbers(state: UInt64(seed) &+ 2_000_000)
        for run in 1...2000 {
            let mac = FakeMac(displays: [centerWithDock, right], givesNumbers: Int.random(in: 0..<4, using: &random) > 0)
            let kind = [AppWindow.Kind.ordinary, .ordinary, .other, .fullscreen, .minimized].randomElement(using: &random) ?? .ordinary
            let place = [inView, inView, lost, farAway, behindTheDock, underTheMenuBar].randomElement(using: &random) ?? inView
            let layer = kind == .fullscreen ? 0 : [0, 3, 8].randomElement(using: &random) ?? 0
            let isApart = place == inView && Int.random(in: 0..<4, using: &random) == 0
            let isOnAnotherSpace = Int.random(in: 0..<4, using: &random) == 0
            mac.add(notes, place, kind: kind, offScreen: isOnAnotherSpace ? .otherSpace : place == farAway ? .outsideEveryDisplay : nil, layer: layer)
            if isApart { mac.change(0) { $0.listedAside = CGVector(dx: -900, dy: 0) } }
            let dragged = mac.add(safari, elsewhere)
            // Until it was looked at once.
            mac.beforeLastList {
                $0.change(dragged) { ($0.listedAside, $0.movesOn) = $0.looksAgain == 0 ? (CGVector(dx: 40, dy: 0), CGVector(dx: 1, dy: 0)) : (.zero, .zero) }
            }
            var text = "seed \(seed), run \(run)\(mac.givesNumbers ? "" : ", without numbers"), \(kind) at \(place.minX)\(isApart ? " and elsewhere" : ""), \(place.minY)"
                + "\(isOnAnotherSpace ? " on another Space" : "") layer \(layer)"
            var changes: [Step] = []
            for _ in 0..<Int.random(in: 1...2, using: &random) {
                let next = (step: Int.random(in: 1...40, using: &random), window: 0, change: Change.allCases.randomElement(using: &random) ?? .closes)
                changes.append(next)
                text += ", \(next.change) at step \(next.step)"
            }
            let isOpened = kind != .minimized && !isOnAnotherSpace && Int.random(in: 0..<4, using: &random) == 0
            let step = Int.random(in: 1...40, using: &random)
            let opening = isOpened
                ? Opening(step: step, window: 0, isReported: .random(using: &random), offScreen: place == farAway ? .outsideEveryDisplay : nil) : nil
            if let opening { text += ", opened at step \(opening.step)\(opening.isReported ? "" : " and not reported")" }
            opening?.prepare(mac)
            mac.atEachStep { [changes] mac, step in
                if step == opening?.step { opening?.open(mac) }
                for change in changes where change.step == step && step >= opening?.step ?? 0 { mac.change(0, change.change.apply) }
            }
            let arguments = Bool.random(using: &random) ? [] : ["--dry-run"]
            let report = try gather(arguments, on: mac)
            guard let window = mac.windows.first, isJudged(window, changes, opening, on: mac) else { continue }
            text += " \(arguments), lists at \(mac.firstOfTheLastListsAt) and \(mac.lastListAt), read at \(window.lookedAt): \(report.text)"
            if isMissed(window, opening.map { [$0] } ?? [], on: mac) { #expect(report.status != 0, "\(text)") }
            if isRight(window, changes, on: mac), !report.text.contains("ERR: 1015") { #expect(mentions(of: notes, in: report) == 0, "\(text)") }
        }
    }

    /// Only windows in reach, with bars that belong behind the Dock or under the menu bar, and what people do with them during a run. None
    /// may be moved. Only one that comes back between the last two looks, and that somebody moves just when it is read for the first time,
    /// can seem to have two places.
    @Test(arguments: seeds) func movesNoGoodWindowThatIsUsed(seed: Int) throws {
        var random = SameNumbers(state: UInt64(seed) &+ 1_000_000)
        for run in 1...2000 {
            let mac = FakeMac(displays: [centerWithDock, right], givesNumbers: Int.random(in: 0..<4, using: &random) > 0)
            var text = "seed \(seed), run \(run)\(mac.givesNumbers ? "" : ", without numbers")"
            let count = Int.random(in: 1...4, using: &random)
            for index in 0..<count {
                let kind = [AppWindow.Kind.ordinary, .ordinary, .other, .minimized, .fullscreen].randomElement(using: &random) ?? .ordinary
                let frame = kind == .fullscreen ? right.frame : rect(CGFloat(100 + 300 * index), 200, 700, 500)
                let layer = kind == .other ? [0, 3, 8].randomElement(using: &random) ?? 0 : 0
                mac.add(Bool.random(using: &random) ? notes : safari, frame, kind: kind, layer: layer)
                text += ", \(kind)"
            }
            // An application can report such a bar or not. It can open one that it reports during the run.
            var (opening, hasUnreportedBar): (Opening?, Bool) = (nil, false)
            for _ in 0..<Int.random(in: 0...2, using: &random) {
                let (place, isReported) = ([behindTheDock, underTheMenuBar].randomElement(using: &random) ?? behindTheDock, Bool.random(using: &random))
                let bar = mac.add(Bool.random(using: &random) ? notes : safari, place, kind: .other, reported: isReported)
                if isReported, Bool.random(using: &random) { opening = Opening(step: Int.random(in: 1...30, using: &random), window: bar, isReported: true) }
                if !isReported { hasUnreportedBar = true }
                text += ", a bar at \(place.minY) \(isReported ? "" : "not ")reported\(opening?.window == bar ? " opened at step \(opening?.step ?? 0)" : "")"
            }
            // Every fullscreen window has a toolbar past the top edge. Each can be shown at any time.
            let toolbar = right.frame.origin
            let height: CGFloat = [41, 87, 115].randomElement(using: &random) ?? 41
            var toolbars: [Int: Int] = [:]
            for window in mac.windows where window.kind == .fullscreen {
                let place = rect(toolbar.x, toolbar.y - height, right.frame.width, height)
                toolbars[window.id] = mac.add(window.pid == notes.pid ? notes : safari, place, reported: false, offScreen: .outsideEveryDisplay)
            }
            opening?.prepare(mac)
            var changes: [(step: Int, window: Int, name: String, change: @Sendable (FakeMac) -> Void)] = []
            for _ in 0..<Int.random(in: 1...3, using: &random) {
                let (step, window) = (Int.random(in: 1...30, using: &random), Int.random(in: 0..<count, using: &random))
                let owner = mac.windows[window].pid == notes.pid ? notes : safari
                let uses: [(name: String, change: @Sendable (FakeMac) -> Void)] = [
                    ("closes", { $0.change(window) { $0.isClosed = true } }), ("is minimized", { $0.change(window) { $0.kind = .minimized } }),
                    ("is restored", { $0.change(window) { if $0.kind == .minimized { $0.kind = .ordinary } } }),
                    ("is moved", { $0.change(window) { $0.frame.origin = CGPoint(x: 900, y: 700) } }),
                    ("goes to another Space", { $0.change(window) { ($0.isListed, $0.offScreen) = (false, .otherSpace) } }),
                    ("comes back", { $0.change(window) { if $0.offScreen == .otherSpace { ($0.isListed, $0.offScreen) = (true, nil) } } }),
                    ("is fullscreen", { $0.change(window) { ($0.kind, $0.frame) = (.fullscreen, right.frame) } }),
                    ("is hidden", { $0.hide(owner) }), ("is shown", { $0.show(owner) }), ("quits", { $0.quit(owner) }),
                ]
                let showsToolbar = ("shows its toolbar", { @Sendable [toolbars] (mac: FakeMac) in
                    if let bar = toolbars[window] { mac.change(bar) { ($0.frame.origin, $0.isListed, $0.offScreen) = (toolbar, true, nil) } }
                })
                guard let use = (uses + (toolbars[window] == nil ? [] : [showsToolbar, showsToolbar])).randomElement(using: &random) else { continue }
                changes.append((step, window, use.name, use.change))
                text += ", \(window) \(use.name) at step \(step)"
            }
            mac.atEachStep { [changes, opening, toolbars] mac, step in
                if step == opening?.step { opening?.open(mac) }
                for change in changes where change.step == step { change.change(mac) }
                for (window, bar) in toolbars {
                    let window = mac.windows[window]
                    let hasBar = window.kind == .fullscreen && window.frame == right.frame && window.isListed && !window.isClosed
                        && (try? mac.isHidden(window.pid == notes.pid ? notes : safari)) == false
                    if !hasBar { mac.change(bar) { ($0.isListed, $0.offScreen) = (false, .otherSpace) } }
                }
            }
            let arguments = Bool.random(using: &random) ? [] : ["--dry-run"]
            let report = try gather(arguments, on: mac)
            let isReadWhileItMoves = changes.contains { back in
                ["is restored", "comes back", "is shown"].contains(back.name) && back.step > mac.firstOfTheLastListsAt
                    && changes.contains { ["is moved", "is fullscreen"].contains($0.name) && $0.window == back.window && $0.step >= mac.lastListAt }
            }
            // Nobody knows such a bar that comes into view during the run. And without numbers, a window that leaves can be any other one.
            let isBarShown = hasUnreportedBar && changes.contains { $0.name == "is hidden" } && changes.contains { $0.name == "is shown" }
            let windows = mac.windows
            // The bar is in the last list, but its window is no longer fullscreen when it is read a moment later. With a number, a closed or
            // minimized window causes a second look.
            let hasLeftItsToolbar = changes.contains { change in
                toolbars.keys.contains { windows[$0].pid == windows[change.window].pid } && change.step > mac.firstOfTheLastListsAt && (!mac.givesNumbers || ["is moved", "is restored"].contains(change.name))
            }
            let isSilent = report.status == 0 || hasLeftItsToolbar || (isReadWhileItMoves || isBarShown || !mac.givesNumbers && !changes.isEmpty) && report.text.hasPrefix("Some windows could not be checked.")
            #expect(mac.requests.isEmpty && isSilent, "\(text) \(arguments): \(report.text)")
        }
    }
}
