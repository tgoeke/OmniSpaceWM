import CoreGraphics
import OmniSpaceParkCore
import OmniSpaceParkSettings

/// Adds the displays of the desk, changes them, moves a test window between them, and says what macOS reported.
@MainActor
public final class DisplayTrial {
    enum Answer: Equatable, Sendable {
        case works
        /// Each line is a reason.
        case doesNotWork([String])
        /// Nothing failed, but something could not be measured.
        case notMeasured([String])
        case notTried(String)
    }

    private struct Problem {
        let text: String
        /// False if it says nothing about whether macOS can do it.
        var isMeasured = true
    }

    struct Limits: Sendable {
        let listing, appearing, disappearing, settling, opening, arriving, look: Duration

        init(_ settings: Settings) {
            listing = settings.time(.parkingDisplaysGoBack)
            appearing = settings.time(.parkingDisplayAppears)
            disappearing = settings.time(.parkingDisplayDisappears)
            settling = settings.time(.parkingDisplaysSettle)
            opening = settings.time(.parkingTestAppOpens)
            arriving = settings.time(.parkingWindowArrives)
            look = settings.time(.parkingPauseBetweenLooks)
        }
    }

    static let questions = ["One virtual display", "The four displays of the desk", "Displays that come and go", "A real window"]
    static let refused = "This program runs only on GitHub's own Macs. Nothing was changed."
    private static let unlisted = "macOS could not list the displays"
    private static let unclear = "macOS could not list the displays, or they kept changing"
    private static let gitHubs = "GitHub's display"

    /// Without a proof, nothing is made that could change a Mac. Gives the exit status: 0 if every question has an answer,
    /// also if it is no.
    public static func start(
        on proof: GitHubsMac?, settings: () -> Settings, say: (String) -> Void, mac: (GitHubsMac, Settings) -> any TrialMac
    ) -> Int32 {
        guard let proof else {
            say(refused)
            return 2
        }
        let settings = settings()
        DisplayTrial(on: mac(proof, settings), limits: Limits(settings)).run()
        return 0
    }

    private let mac: any TrialMac
    private let limits: Limits
    /// The displays that GitHub's Mac had before, and where they go: below the main display, where the desk has none.
    private var own: [(id: UInt32, origin: CGPoint)] = []
    /// Where the displays were since a move of the window began, also for a moment between two looks.
    private var arrangements: [[UInt32: CGRect]] = []
    /// By name. A display gets a new number each time that it is added.
    private var added: [String: UInt32] = [:]

    init(on mac: any TrialMac, limits: Limits) {
        (self.mac, self.limits) = (mac, limits)
    }

    @discardableResult
    func run() -> [Answer] {
        mac.say("macOS \(mac.system)")
        mac.say("Permission to control other applications: \(mac.isTrusted ? "yes" : "no")")
        let answers: [Answer]
        if let start = read() {
            var x = 0.0
            for display in start {
                own.append((display.id, CGPoint(x: x, y: TrialDisplay.desk[0].frame.maxY)))
                x += display.frame.width
            }
            mac.say("Displays at the start: \(start.isEmpty ? "none" : "\(start.count)")")
            list(start, wanted: [])
            answers = askAll()
        } else {
            mac.say(Self.unlisted + ".")
            answers = Self.notTried(Self.questions.count, Self.unlisted)
        }
        cleanUp()
        mac.say("\nResults")
        for (index, (question, answer)) in zip(Self.questions, answers).enumerated() {
            mac.say("\(index + 1). \(question): \(answer.text)")
        }
        return answers
    }

    private func askAll() -> [Answer] {
        let desk = TrialDisplay.desk
        mac.say("\n1. One virtual display")
        let first = add(desk[0])
        guard first.isEmpty else {
            let reason = first.contains(where: \.isMeasured) ? "one display does not work" : Self.unlisted
            return [Self.answer(first)] + Self.notTried(3, reason)
        }

        mac.say("\n2. The four displays of the desk")
        var problems = desk.dropFirst().flatMap(add)
        mac.say("Arranging the displays as on the desk.")
        guard let arranged = place(desk) else {
            return [.works, Self.answer(problems + [problem(Self.unlisted, isMeasured: false)])] + Self.notTried(2, Self.unlisted)
        }
        let four = Self.answer(problems + self.problems(after: arranged, wanted: desk, known: []))
        // The same list as for the answer. A change after it counts in the next question.
        let listed = arranged.after
        // A display can also disappear after it was added.
        let missing = desk.map(\.name).filter { name in !listed.contains { $0.id == added[name] } }
        guard missing.isEmpty else { return [.works, four] + Self.notTried(2, "\(missing.joined(separator: ", ")) is missing") }

        // The answer to the second question names one that is missing. From here on, every missing display counts.
        own.removeAll { id, _ in !listed.contains { $0.id == id } }

        mac.say("\n3. Displays that come and go")
        // Another scale, for example, is an answer to the second question only.
        problems = comeAndGo(desk, known: differences(listed, wanted: desk))
        let changes = Self.answer(problems)

        mac.say("\n4. A real window")
        return [.works, four, changes, Self.answer(moveWindow())]
    }

    private static func answer(_ problems: [Problem]) -> Answer {
        if problems.isEmpty { return .works }
        let reasons = problems.map(\.text)
        return problems.contains(where: \.isMeasured) ? .doesNotWork(reasons) : .notMeasured(reasons)
    }

    private static func notTried(_ count: Int, _ reason: String) -> [Answer] { Array(repeating: .notTried(reason), count: count) }

    // MARK: Displays

    /// Gives what went wrong. Another resolution is only written down here, because `arrange` compares everything.
    private func add(_ display: TrialDisplay) -> [Problem] {
        mac.say("Adding \(display.name).")
        var id: UInt32?
        let change = change(within: limits.appearing) { _ throws(Refusal) in
            id = try mac.add(display)
        } until: { displays in displays.contains { $0.id == id } }
        if let refusal = change?.refusal { return [problem("\(display.name) was not added: \(refusal.text)")] }
        guard let change, let id, let took = change.took else {
            if let id { mac.remove(id) }
            guard change != nil else { return [problem(Self.unlisted, isMeasured: false)] }
            return [problem("macOS did not list \(display.name) within \(limits.appearing.plainText)")]
        }
        added[display.name] = id
        mac.say("macOS listed it after \(took.text).")
        list(change.after, wanted: [])

        guard let state = change.after.first(where: { $0.id == id })?.state, !display.hasSize(of: state) else { return [] }
        mac.say("Choosing \(display.frame.size.text) points at \(scaleText(display.scale)) for \(display.name).")
        let choice = self.change(within: limits.appearing) { _ throws(Refusal) in
            try mac.chooseResolution(of: display, for: id)
        } until: { displays in displays.contains { $0.id == id && display.hasSize(of: $0.state) } }
        if let choice, choice.refusal == nil, let took = choice.took {
            mac.say("Done after \(took.text).")
        } else {
            let reason = choice.map { $0.refusal?.text ?? "nothing changed within \(limits.appearing.plainText)" } ?? Self.unlisted
            mac.say("macOS did not change the resolution: \(reason)")
        }
        return []
    }

    /// Puts every display in its place. Gives every difference that is left, without those that are `known` from before.
    private func arrange(_ wanted: [TrialDisplay], known: [String]) -> [Problem] {
        guard let change = place(wanted) else { return [problem(Self.unlisted, isMeasured: false)] }
        return problems(after: change, wanted: wanted, known: known)
    }

    private func problems(after change: Change, wanted: [TrialDisplay], known: [String]) -> [Problem] {
        let refusal = change.refusal.map { [Problem(text: "macOS did not change the positions: \($0.text)")] } ?? []
        let present = wanted.filter { added[$0.name] != nil }
        return refusal + differences(change.after, wanted: present).filter { !known.contains($0) }.map { Problem(text: $0) }
    }

    /// The time is that until all are in their places, because another resolution does not change any more.
    private func place(_ wanted: [TrialDisplay]) -> Change? {
        let present = wanted.filter { added[$0.name] != nil }
        var origins: [UInt32: CGPoint] = [:]
        for display in present { origins[added[display.name]!] = display.frame.origin }
        let change = change(within: limits.appearing) { before throws(Refusal) in
            for display in own where before.contains(where: { $0.id == display.id }) { origins[display.id] = display.origin }
            try mac.setOrigins(origins)
        } until: { displays in
            origins.allSatisfy { id, origin in displays.contains { $0.id == id && $0.frame.origin == origin } }
        }
        guard let change else { return nil }
        if let refusal = change.refusal {
            mac.say("macOS did not change the positions: \(refusal.text)")
        } else if let took = change.took {
            mac.say("Done after \(took.text).")
        } else {
            let last = change.last.map { "The last change came after \($0.text)." } ?? "Nothing changed."
            mac.say("Not every display is in its place after \(limits.appearing.plainText). \(last)")
        }
        list(change.after, wanted: present)
        return change
    }

    /// `known` are the differences from before, which are not counted again.
    private func comeAndGo(_ desk: [TrialDisplay], known: [String]) -> [Problem] {
        func notMoved() -> Problem { problem("It was not tried whether the portrait displays can change places", isMeasured: false) }
        let leaving = desk.first { $0.name == TrialDisplay.right }!
        var problems: [Problem] = []

        mac.say("Removing \(leaving.name).")
        let id = added[leaving.name]!
        let change = change(within: limits.disappearing) { _ in mac.remove(id) } until: { displays in !displays.contains { $0.id == id } }
        guard let change else { return [problem(Self.unlisted, isMeasured: false), notMoved()] }
        let wasThere = change.before.contains { $0.id == id }
        if !wasThere { problems.append(problem("\(leaving.name) was already missing, so the removal was not measured", isMeasured: false)) }
        guard let took = change.took else {
            if wasThere { problems.append(problem("macOS still listed \(leaving.name) after \(limits.disappearing.plainText)")) }
            return problems + [notMoved()]
        }
        added[leaving.name] = nil
        if wasThere { mac.say("It was gone after \(took.text).") }
        list(change.after, wanted: desk.filter { $0 != leaving })

        problems += add(leaving)
        guard added[leaving.name] != nil else { return problems + [notMoved()] }
        guard let listed = read() else { return problems + [problem(Self.unlisted, isMeasured: false), notMoved()] }
        let moved = differences(listed, wanted: desk).filter { !known.contains($0) }
        mac.say(moved.isEmpty ? "Everything is as it was before." : "Not everything is as it was before. Arranging the displays again.")
        if !moved.isEmpty { problems += arrange(desk, known: known) }
        return problems + changePlaces(desk, known: known)
    }

    /// Each portrait display must be on its own side right before, and on the other one afterward.
    private func changePlaces(_ desk: [TrialDisplay], known: [String]) -> [Problem] {
        let (left, right) = (TrialDisplay.left, TrialDisplay.right)
        mac.say("\(left) and \(right) change places.")
        let changed = TrialDisplay.changingPlaces(desk)
        guard let change = place(changed) else { return [problem(Self.unlisted, isMeasured: false)] }
        let found = problems(after: change, wanted: changed, known: known)
        // What macOS said is an answer, wherever the displays were.
        guard change.refusal == nil else { return found }
        guard center(in: change.before) != nil else {
            return [problem("\(desk[0].name) was not in its place before, so the change of places was not measured", isMeasured: false)]
        }
        let unclear = [(left, Side.left), (right, .right)].filter { side(of: $0.0, in: change.before) != $0.1 }
        guard unclear.isEmpty else {
            return unclear.map { name, _ in
                problem("\(name) was not on its side of \(desk[0].name) before, so its change of place was not measured", isMeasured: false)
            }
        }
        guard found.isEmpty else { return found }
        return [(left, Side.right), (right, .left)].filter { side(of: $0.0, in: change.after) != $0.1 }.map { name, _ in
            problem("\(name) is not on the other side of \(desk[0].name)")
        }
    }

    private enum Side { case left, right }

    /// The display in the middle. Nil if it is missing or not in its place.
    private func center(in displays: [ConnectedDisplay]) -> CGRect? {
        let middle = TrialDisplay.desk[0]
        return displays.first { $0.id == added[middle.name] && $0.frame.origin == middle.frame.origin }?.frame
    }

    /// Beside the display in the middle. Nil if it is on neither side, or if one of the two is missing.
    private func side(of name: String, in displays: [ConnectedDisplay]) -> Side? {
        guard let center = center(in: displays), let frame = displays.first(where: { $0.id == added[name] })?.frame else { return nil }
        return frame.maxX <= center.minX ? .left : frame.minX >= center.maxX ? .right : nil
    }

    private func cleanUp() {
        mac.closeTestApp()
        guard !added.isEmpty else { return }
        mac.say("\nRemoving every display that was added.")
        let ids = Array(added.values)
        let change = change(within: limits.disappearing) { _ in ids.forEach(mac.remove) } until: { displays in
            !displays.contains { ids.contains($0.id) }
        }
        added = [:]
        guard let change else {
            ids.forEach(mac.remove)
            return mac.say(Self.unlisted + ".")
        }
        mac.say(change.took.map { "They were gone after \($0.text)." } ?? "macOS still listed one after \(limits.disappearing.plainText).")
        list(change.after, wanted: [])
    }

    // MARK: The window

    private func moveWindow() -> [Problem] {
        guard let listed = read() else { return [problem(Self.unlisted, isMeasured: false)] }
        let places = listed.filter { added.values.contains($0.id) }
        guard let main = places.first(where: \.isMain) ?? places.first else { return [problem("macOS lists no display", isMeasured: false)] }
        let size = CGSize(width: 480, height: 320), offset = 100.0
        guard mac.openTestWindow(at: CGRect(origin: main.frame.origin, size: size).offsetBy(dx: offset, dy: offset)) else {
            return [problem("The test application could not be started")]
        }
        let opens = wait(within: limits.opening) { mac.testApp?.window != nil || mac.testApp?.end != nil }
        guard mac.testApp?.end == nil else { return [problem("The test application ended before its window opened")] }
        guard opens, let window = mac.testApp?.window, let opened = mac.frame(of: window)
        else { return [problem("The test window did not open within \(limits.opening.plainText)")] }
        mac.say("The test window opened at \(opened.origin.text).")
        guard mac.isTrusted else {
            return [problem("The permission to control other applications (Accessibility) is missing, so the window was not moved")]
        }

        var problems: [Problem] = []
        var names = TrialDisplay.desk.map(\.name)
        while !names.isEmpty {
            var before: Look?
            _ = wait(within: limits.listing) {
                before = look(at: window)
                return before != nil
            }
            guard let before else { return problems + [problem(Self.unclear, isMeasured: false)] }
            // One where the window is not yet. Otherwise, a window that never moves would count as moved there.
            let next = names.firstIndex { !before.shows(on: added[$0]) } ?? 0
            if let problem = move(window, to: names.remove(at: next), from: before) { problems.append(problem) }
        }
        return problems
    }

    /// Gives what went wrong. It counts only if no display changed meanwhile, because macOS then moves windows too.
    private func move(_ window: Int, to name: String, from before: Look) -> Problem? {
        let offset = 200.0
        guard let id = added[name], let wanted = before.places[id] else { return problem("macOS does not list \(name)", isMeasured: false) }
        guard let old = before.window else { return problem("\(name): macOS does not list the window any more", isMeasured: false) }
        guard !before.shows(on: id) else {
            return problem("\(name): the window was already there, at \(old.origin.text), so no move was measured", isMeasured: false)
        }
        let target = CGPoint(x: wanted.minX + offset, y: wanted.minY + offset)
        var refusal: Refusal?
        arrangements = []
        var isSteady: Bool { arrangements.allSatisfy { $0 == before.places } }
        do throws(Refusal) { try mac.moveTestWindow(window, to: target) } catch { refusal = error }
        var after: Look?
        _ = wait(within: limits.arriving) {
            after = look(at: window)
            guard let after else { return false }
            return refusal != nil || !isSteady || after.window?.origin == target
        }
        guard let after else { return problem("\(name): \(Self.unclear)", isMeasured: false) }
        guard after.places[id] != nil else { return problem("macOS does not list \(name)", isMeasured: false) }
        guard isSteady else {
            return problem("\(name): the displays changed during the move, so it was not measured", isMeasured: false)
        }
        guard let frame = after.window else { return problem("\(name): macOS does not list the window any more", isMeasured: false) }
        if let refusal { return problem("\(name): macOS did not move the window: \(refusal.text). It is at \(frame.origin.text)") }
        guard frame.origin != old.origin else { return problem("\(name): the window did not move. It is at \(frame.origin.text)") }
        guard after.shows(on: id) else { return problem("\(name): the window is not there, but at \(frame.origin.text)") }
        guard !after.places.contains(where: { $0.key != id && $0.value.intersects(frame) }) else {
            return problem("\(name): the window is at \(frame.origin.text), but another display is there too", isMeasured: false)
        }
        let exactly = frame.origin == target ? "" : ", and not at \(target.text)"
        mac.say("\(name): the window is there, at \(frame.origin.text)\(exactly).")
        return nil
    }

    /// The displays and the window at one moment.
    private struct Look {
        let places: [UInt32: CGRect]
        /// Nil if macOS does not list it.
        let window: CGRect?

        func shows(on display: UInt32?) -> Bool {
            guard let place = display.flatMap({ places[$0] }), let window else { return false }
            return place.contains(window)
        }
    }

    /// Nil if macOS could not list the displays, or if they changed while the window was read.
    private func look(at window: Int) -> Look? {
        func places() -> [UInt32: CGRect]? {
            let readings = mac.readings().map { $0.displays?.states.mapValues(\.frame) }
            arrangements += readings.compactMap { $0 }
            return readings.last ?? nil
        }
        let before = places()
        let frame = mac.frame(of: window)
        guard let after = places(), after == before else { return nil }
        return Look(places: after, window: frame)
    }

    // MARK: Looking

    /// Now. Nil if macOS cannot list them in time, which is not the same as no display.
    private func read() -> [ConnectedDisplay]? {
        var displays: [ConnectedDisplay]?
        _ = wait(within: limits.listing) {
            displays = mac.readings().last?.displays
            return displays != nil
        }
        return displays
    }

    private struct Change {
        /// Right before the change.
        let before: [ConnectedDisplay]
        /// At the end.
        let after: [ConnectedDisplay]
        /// If macOS did not take the request.
        let refusal: Refusal?
        /// Until the displays were as wanted. Nil if they were not in time.
        let took: Duration?
        /// Until macOS changed something for the last time. Nil if it changed nothing.
        let last: Duration?
    }

    /// Starts a change, and waits until the displays are as wanted and nothing changes any more. Nil if macOS could not list
    /// the displays before or at the end, so that nobody can take it for an answer. Without the list before, nothing is changed.
    private func change(
        within limit: Duration, by action: ([ConnectedDisplay]) throws(Refusal) -> Void, until isDone: ([ConnectedDisplay]) -> Bool
    ) -> Change? {
        // Also takes the announcements from before the change.
        guard let before = read() else { return nil }
        var latest = before
        var isRead = true
        let start = mac.awake
        var refusal: Refusal?
        do throws(Refusal) { try action(before) } catch { refusal = error }
        var since: Duration?
        var last: Duration?
        func result() -> Change? {
            guard isRead else { return nil }
            return Change(
                before: before, after: latest, refusal: refusal, took: since.map { max($0 - start, .zero) },
                last: last.map { max($0 - start, .zero) })
        }
        while true {
            for reading in mac.readings() {
                isRead = reading.displays != nil
                guard let displays = reading.displays else {
                    since = nil
                    continue
                }
                if displays.states != latest.states { last = reading.awake }
                latest = displays
                if refusal != nil || isDone(displays) { since = since ?? reading.awake } else { since = nil }
            }
            let passed = mac.awake - start
            if let since {
                if mac.awake - max(since, last ?? since) >= limits.settling { return result() }
                if passed >= limit + limits.settling {
                    mac.say("The displays were still changing after \((limit + limits.settling).plainText).")
                    return result()
                }
            } else if passed >= limit {
                return result()
            }
            mac.wait(limits.look)
        }
    }

    private func wait(within limit: Duration, until isDone: () -> Bool) -> Bool {
        let end = mac.awake + limit
        while !isDone() {
            guard mac.awake < end else { return false }
            mac.wait(limits.look)
        }
        return true
    }

    /// Also those of the displays that GitHub's Mac had before.
    private func differences(_ displays: [ConnectedDisplay], wanted: [TrialDisplay]) -> [String] {
        wanted.flatMap { display in
            guard let state = displays.first(where: { $0.id == added[display.name] })?.state else { return ["\(display.name): missing"] }
            return display.differences(from: state).map { "\(display.name): \($0)" }
        } + own.compactMap { id, origin in
            guard let found = displays.first(where: { $0.id == id })?.frame.origin else { return "\(Self.gitHubs): missing" }
            return found == origin ? nil : "\(Self.gitHubs): wanted at \(origin.text), is at \(found.text)"
        }
    }

    // MARK: Text

    private func problem(_ text: String, isMeasured: Bool = true) -> Problem {
        mac.say(text + ".")
        return Problem(text: text, isMeasured: isMeasured)
    }

    /// Everything that macOS reports, and how it differs from what is wanted.
    private func list(_ displays: [ConnectedDisplay], wanted: [TrialDisplay]) {
        for display in displays {
            let name = added.first { $0.value == display.id }?.key ?? (own.contains { $0.id == display.id } ? Self.gitHubs : "A new display")
            mac.say("  \(name): \(display.state.text)\(display.isMain ? ", main" : "")")
        }
        guard !wanted.isEmpty else { return }
        let found = differences(displays, wanted: wanted)
        mac.say(found.isEmpty ? "  Everything is as wanted." : "  Differences:\n" + found.map { "  - \($0)" }.joined(separator: "\n"))
    }
}

extension DisplayTrial.Answer {
    var text: String {
        switch self {
        case .works: "works"
        case .doesNotWork(let reasons): "does not work\n" + reasons.map { "   - \($0)" }.joined(separator: "\n")
        case .notMeasured(let reasons): "not measured\n" + reasons.map { "   - \($0)" }.joined(separator: "\n")
        case .notTried(let reason): "not tried, because \(reason)"
        }
    }
}

extension [ConnectedDisplay] {
    /// Without the names, which can come later.
    fileprivate var states: [UInt32: ConnectedDisplay.State] { Dictionary(map { ($0.id, $0.state) }, uniquingKeysWith: { first, _ in first }) }
}

extension Duration {
    var text: String { "\(short(inSeconds)) s" }
}
