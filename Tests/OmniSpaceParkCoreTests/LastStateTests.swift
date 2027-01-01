import CoreGraphics
import Testing

@testable import OmniSpaceParkCore

/// The two tables that decide at the end, without a Mac.
@Suite struct LastStateTests {
    private static let far = rect(9000, 0, 800, 600)
    private static let aside = inView.offsetBy(dx: -900, dy: 0)
    /// 99 points of it are in reach, and 100 at the second one.
    private static let limit = (out: rect(4953, 200, 800, 600), in: rect(4952, 200, 800, 600))

    private static func window(_ frame: CGRect, _ kind: AppWindow.Kind = .ordinary) -> AppWindow { AppWindow(id: 0, kind: kind, frame: frame) }

    private func listed(_ frame: CGRect, layer: Int = 0) -> ListedWindow {
        ListedWindow(number: 1000, pid: 1, layer: layer, alpha: 1, frame: frame)
    }

    private func state(_ window: AppWindow?, _ entry: Entry, lastKind: AppWindow.Kind = .ordinary, isHidden: Bool = false, isBar: Bool = false) -> LastState {
        LastState(window, lastKind: window?.kind ?? lastKind, entry, inHiddenApplication: isHidden, on: desk) { _ in isBar }
    }

    private func places(_ reported: CGRect, _ listed: CGRect) -> TwoPlaces { TwoPlaces(reported: reported, listed: listed) }

    // MARK: LastState

    @Test func aClosedWindow() {
        #expect(state(nil, .listed(listed(inView))) == .closedButListed)
        #expect(state(nil, .doubtful(listed(Self.far))) == .closedButDoubtful)
        for entry in [Entry.doubtful(listed(inView)), .notInView, .notKnown] { #expect(state(nil, entry) == .away) }
        // Behind the Dock, what it was before decides.
        for (kind, isLost) in [(AppWindow.Kind.ordinary, true), (.minimized, true), (.other, false)] {
            let state = LastState(
                nil, lastKind: kind, .doubtful(listed(behindTheDock)), inHiddenApplication: false, on: [centerWithDock]) { _ in false }
            #expect(state == (isLost ? .closedButDoubtful : .away))
        }
    }

    @Test func aMinimizedOrHiddenWindow() {
        for (window, isHidden) in [(Self.window(inView, .minimized), false), (Self.window(inView), true)] {
            #expect(state(window, .listed(listed(inView)), isHidden: isHidden) == .onlyListed(isLost: false))
            #expect(state(window, .listed(listed(Self.far)), isHidden: isHidden) == .onlyListed(isLost: true))
            for entry in [Entry.doubtful(listed(Self.far)), .notInView, .notKnown] { #expect(state(window, entry, isHidden: isHidden) == .away) }
        }
    }

    @Test(arguments: [AppWindow.Kind.ordinary, .other, .fullscreen]) func whatMacOSSays(kind: AppWindow.Kind) {
        let window = Self.window(inView, kind)
        #expect(state(window, .notInView) == .notInView)
        #expect(state(window, .notKnown) == .onlyReported(isSuspicious: false))
        #expect(state(window, .doubtful(listed(inView))) == .onlyReported(isSuspicious: false))
        #expect(state(window, .doubtful(listed(Self.aside))) == .onlyReported(isSuspicious: true))
        #expect(state(Self.window(Self.far, kind), .doubtful(listed(Self.far))) == .onlyReported(isSuspicious: true))
    }

    @Test func whatNobodyCanSee() {
        #expect(state(Self.window(Self.far, .other), .listed(listed(Self.far, layer: 25))) == .away)
        #expect(state(Self.window(Self.far, .other), .listed(listed(Self.far)), isBar: true) == .away)
        // An ordinary window is never a bar.
        #expect(state(Self.window(Self.far), .listed(listed(Self.far)), isBar: true) == .lost(places(Self.far, Self.far)))
    }

    @Test(arguments: [AppWindow.Kind.ordinary, .other]) func theTwoPlacesOfAWindow(kind: AppWindow.Kind) {
        #expect(state(Self.window(inView, kind), .listed(listed(inView))) == .good(inView))
        #expect(state(Self.window(lost, kind), .listed(listed(Self.far))) == .lost(places(lost, Self.far)))
        #expect(state(Self.window(inView, kind), .listed(listed(Self.aside))) == .split(places(inView, Self.aside), isLost: false))
        #expect(state(Self.window(inView, kind), .listed(listed(Self.far))) == .split(places(inView, Self.far), isLost: true))
        #expect(state(Self.window(Self.far, kind), .listed(listed(inView))) == .split(places(Self.far, inView), isLost: true))
        // One point decides nothing.
        #expect(state(Self.window(Self.limit.out, kind), .listed(listed(Self.limit.in))) == .good(Self.limit.in))
        #expect(state(Self.window(Self.limit.in, kind), .listed(listed(Self.limit.out))) == .good(Self.limit.out))
    }

    @Test func theTwoPlacesOfAFullscreenWindow() {
        let frame = right.frame
        #expect(state(Self.window(frame, .fullscreen), .listed(listed(frame.offsetBy(dx: 0, dy: 40)))) == .good(frame.offsetBy(dx: 0, dy: 40)))
        #expect(state(Self.window(frame, .fullscreen), .listed(listed(Self.far))) == .split(places(frame, Self.far), isLost: true))
        #expect(state(Self.window(Self.far, .fullscreen), .listed(listed(Self.far))) == .lost(places(Self.far, Self.far)))
    }

    @Test func onlySomeNeedASecondLook() {
        let places = places(inView, Self.aside)
        for state in [LastState.split(places, isLost: false), .onlyListed(isLost: false), .closedButListed, .closedButDoubtful] { #expect(state.isOpen) }
        for state in [LastState.good(inView), .lost(places), .away, .notInView, .onlyReported(isSuspicious: true), .notRead] { #expect(!state.isOpen) }
    }

    // MARK: Verdict

    private func verdict(
        _ state: LastState, _ past: Past = Past(), kind: AppWindow.Kind = .ordinary, window: AppWindow? = nil, isSteady: Bool = true, isUncertain: Bool = false,
        isHiddenNow: Bool = false, isDryRun: Bool = false
    ) -> Verdict {
        Verdict(state, window ?? Self.window(inView, kind), past, isSteady: isSteady, isUncertain: isUncertain, isHiddenNow: isHiddenNow, isDryRun: isDryRun)
    }

    private func expect(
        _ verdict: Verdict, _ outcome: Outcome?, isIncomplete: Bool = false, _ misplaced: Verdict.Misplaced? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(verdict.outcome == outcome && verdict.isIncomplete == isIncomplete && verdict.misplaced == misplaced, "\(verdict)", sourceLocation: sourceLocation)
    }

    private let moved = Past(outcome: .moved, landed: (lost, inView), wasBroughtBack: true, wasLost: true)
    private let misplaced = Past(wasLost: true, isMisplaced: true, wasDoubted: true)

    @Test func aGoodWindow() {
        expect(verdict(.good(inView)), nil)
        expect(verdict(.good(inView), moved), .moved)
        // Its application took it back.
        expect(verdict(.good(elsewhere), Past(outcome: .moved, landed: (elsewhere, inView), wasBroughtBack: true)), .stuck)
        // It did not move at first, and somebody brought it back since.
        expect(verdict(.good(elsewhere), Past(outcome: .stuck, landed: (lost, lost), wasLost: true)), nil)
        // It is in reach and stays where it was.
        expect(verdict(.good(inView), Past(outcome: .stuck, landed: (inView, inView), wasBroughtBack: true)), .stuck)
        // It has the right size only now, or no longer. At another place, somebody can have changed it.
        let (asked, large) = (rect(0, 30, 3360, 600), rect(0, 30, 4000, 600))
        for (outcome, frame, expected) in [
            (Outcome.misfit, asked, Outcome.moved), (.moved, large, .misfit), (.misfit, large, .misfit), (.stuck, asked, .moved),
            (.moved, large.offsetBy(dx: 300, dy: 0), .moved), (.moved, rect(0, 30, 800, 500), .moved), (.misfit, rect(0, 30, 800, 500), .misfit),
            (.misfit, asked.offsetBy(dx: 0, dy: 300), .moved), (.stuck, asked.offsetBy(dx: 0, dy: 300), .stuck), (.stuck, rect(0, 30, 800, 500), .misfit),
        ] {
            var past = Past(outcome: outcome, landed: (lost, asked), wasBroughtBack: true, wasLost: true)
            past.target = (asked, mainArea)
            expect(verdict(.good(frame), past, window: Self.window(frame)), expected)
            // Only one of the two places shows it.
            if outcome != .stuck { expect(verdict(.good(asked), past, window: Self.window(large)), outcome) }
        }
        // Somebody took it elsewhere since, but it still did not go where it was sent.
        expect(verdict(.good(elsewhere), Past(outcome: .stuck, landed: (inView, inView), wasBroughtBack: true)), .stuck)
        expect(verdict(.good(inView), misplaced), nil, .before)
        expect(verdict(.good(inView), misplaced, isDryRun: true), nil, .now)
    }

    @Test func aLostWindow() {
        let state = LastState.lost(places(lost, lost))
        expect(verdict(state, kind: .other), .dialog)
        expect(verdict(state, kind: .fullscreen), nil, isIncomplete: true)
        expect(verdict(state), .nowLost)
        expect(verdict(state, Past(wasLost: true)), nil, isIncomplete: true)
        expect(verdict(state, moved), .nowLost)
        expect(verdict(state, Past(outcome: .stuck, landed: (lost, lost), wasLost: true)), .stuck)
        expect(verdict(state, Past(outcome: .toMove, wasLost: true), isDryRun: true), .toMove)
        var past = misplaced
        (past.outcome, past.landed) = (.stuck, (lost, lost))
        expect(verdict(.lost(places(lost, Self.far)), past), .wrongPosition)
        // It is fullscreen now, so none of that helps.
        expect(verdict(.lost(places(lost, Self.far)), past, kind: .fullscreen), .stuck, isIncomplete: true, .before)
        expect(verdict(.split(places(right.frame, Self.far), isLost: true), past, kind: .fullscreen), .stuck, isIncomplete: true, .before)
        expect(verdict(.split(places(right.frame, Self.far), isLost: true), misplaced, kind: .fullscreen, isDryRun: true), nil, isIncomplete: true)
    }

    @Test func aWindowThatIsApartTwice() {
        let state = LastState.split(places(inView, Self.aside), isLost: false)
        expect(verdict(state), nil, isIncomplete: true)
        expect(verdict(state, moved), .wrongPosition)
        expect(verdict(state, misplaced), .wrongPosition)
        expect(verdict(state, Past(wasDoubted: true)), .wrongPosition)
        expect(verdict(state, Past(wasDoubted: true), isDryRun: true), nil, isIncomplete: true)
        expect(verdict(state, Past(wasDialogApart: true), kind: .other, isDryRun: true), .wrongPosition)
        expect(verdict(state, misplaced, isUncertain: true), nil, isIncomplete: true, .now)
        // The report names it in the list of the windows to move.
        var past = misplaced
        past.outcome = .toMove
        expect(verdict(state, past, isDryRun: true), .toMove, .now)
        expect(verdict(state, Past(outcome: .toMove, wasDoubted: true, wasAmongMany: true), isDryRun: true), .toMove, .now)
    }

    @Test func aWindowThatIsMovingWhileItIsApart() {
        let state = LastState.split(places(inView, Self.aside), isLost: false)
        expect(verdict(state, isSteady: false), nil)
        expect(verdict(.split(places(inView, lost), isLost: true), isSteady: false), nil, isIncomplete: true)
        expect(verdict(state, moved, isSteady: false), .moved, isIncomplete: true)
        expect(verdict(state, misplaced, isSteady: false), nil, isIncomplete: true)
        var past = misplaced
        past.wasInMotion = true
        expect(verdict(state, past, isSteady: false), nil)
    }

    @Test func aWindowThatIsNotInView() {
        expect(verdict(.away, moved), .moved)
        expect(verdict(.closedButListed), nil)
        expect(verdict(.closedButDoubtful), nil, isIncomplete: true)
        expect(verdict(.onlyListed(isLost: false)), nil)
        expect(verdict(.onlyListed(isLost: true)), .nowLost)
        expect(verdict(.notInView), nil)
        expect(verdict(.notInView, moved), .moved, isIncomplete: true)
        expect(verdict(.notInView, moved, isHiddenNow: true), .moved)
        var past = moved
        past.wasInView = false
        expect(verdict(.notInView, past), .moved)
    }

    @Test func aWindowWithoutTwoAnswers() {
        expect(verdict(.onlyReported(isSuspicious: false)), nil)
        expect(verdict(.onlyReported(isSuspicious: true)), nil, isIncomplete: true)
        expect(verdict(.onlyReported(isSuspicious: false), moved), .moved, isIncomplete: true)
        expect(verdict(.onlyReported(isSuspicious: false), misplaced), nil, isIncomplete: true, .now)
        // The report says that its application did not answer.
        expect(verdict(.notRead), nil)
        expect(verdict(.notRead, misplaced), nil, isIncomplete: true, .now)
    }

    // MARK: Matches

    /// Two at the same place, and one entry somewhere else: nobody knows whose it is.
    @Test func anEntryThatIsLeftOverMakesAMatchUncertain() {
        func matches(_ frames: [CGRect], _ entries: [CGRect]) -> (Matches, [AppWindow]) {
            let windows = frames.enumerated().map { AppWindow(id: $0, kind: .ordinary, frame: $1) }
            let listed = entries.enumerated().map { ListedWindow(number: $0, pid: notes.pid, layer: 0, alpha: 1, frame: $1) }
            return (Matches([notes: windows], in: Listed(windows: listed, refused: []), on: desk), windows)
        }
        let (good, windows) = matches([inView, elsewhere], [elsewhere, inView])
        #expect(windows.allSatisfy { !good[$0].isUncertain } && good.uncertainNumbers.isEmpty)
        #expect(good[windows[0]].entry == .listed(ListedWindow(number: 1, pid: notes.pid, layer: 0, alpha: 1, frame: inView)))
        let (uncertain, both) = matches([inView, inView], [inView, elsewhere])
        #expect(both.allSatisfy { uncertain[$0].isUncertain } && uncertain.uncertainNumbers == [1])
        // Behind the Dock, it says so too.
        let bar = AppWindow(id: 0, kind: .other, frame: rect(500, 300, 440, 100))
        let hidden = ListedWindow(number: 0, pid: notes.pid, layer: 0, alpha: 1, frame: behindTheDock)
        #expect(Matches([notes: [bar]], in: Listed(windows: [hidden], refused: []), on: [centerWithDock])[bar].isUncertain)
        // The entry of a closed window belongs to no other one.
        #expect(Matches([notes: [bar]], closed: [0], in: Listed(windows: [hidden], refused: []), on: [centerWithDock])[bar].entry == .notInView)
        // Another size is another window.
        let (other, one) = matches([inView], [rect(500, 300, 200, 100)])
        #expect(other[one[0]].entry == .notInView && !other[one[0]].isUncertain)
    }
}
