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
        problems += arrange(desk)
        let four = Self.answer(problems)
        guard let listed = read() else { return [.works, four] + Self.notTried(2, Self.unlisted) }
        // A display can also disappear after it was added.
        let missing = desk.map(\.name).filter { name in !listed.contains { $0.id == added[name] } }
        guard missing.isEmpty else { return [.works, four] + Self.notTried(2, "\(missing.joined(separator: ", ")) is missing") }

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
        var refusal: Refusal?
        let change = change(within: limits.appearing) {
            do throws(Refusal) { id = try mac.add(display) } catch { refusal = error }
        } until: { displays in refusal != nil || displays.contains { $0.id == id } }
        if let refusal { return [problem("\(display.name) was not added: \(refusal.text)")] }
        guard let id, let took = change.took else {
            if let id { mac.remove(id) }
            guard change.isRead else { return [problem(Self.unlisted, isMeasured: false)] }
            return [problem("macOS did not list \(display.name) within \(limits.appearing.plainText)")]
        }
        added[display.name] = id
        mac.say("macOS listed it after \(took.text).")
        list(change.displays, wanted: [])

        guard let state = change.displays.first(where: { $0.id == id })?.state, !display.hasSize(of: state) else { return [] }
        mac.say("Choosing \(display.frame.size.text) points at \(scaleText(display.scale)) for \(display.name).")
        do throws(Refusal) {
            var refusal: Refusal?
            let change = self.change(within: limits.appearing) {
                do throws(Refusal) { try mac.chooseResolution(of: display, for: id) } catch { refusal = error }
            } until: { displays in refusal != nil || displays.contains { $0.id == id && display.hasSize(of: $0.state) } }
            if let refusal { throw refusal }
            guard let took = change.took else { throw Refusal("nothing changed within \(limits.appearing.plainText)") }
            mac.say("Done after \(took.text).")
        } catch {
            mac.say("macOS did not change the resolution: \(error.text)")
        }
        return []
    }

    /// Puts every display in its place. Gives every difference that is left. The time is that until all are in their places,
    /// because another resolution does not change any more.
    private func arrange(_ wanted: [TrialDisplay]) -> [Problem] {
        let present = wanted.filter { added[$0.name] != nil }
        var origins: [UInt32: CGPoint] = [:]
        for display in present { origins[added[display.name]!] = display.frame.origin }
        guard let listed = read() else { return [problem(Self.unlisted, isMeasured: false)] }
        for display in own where listed.contains(where: { $0.id == display.id }) { origins[display.id] = display.origin }
        var refusal: Refusal?
        let change = change(within: limits.appearing) {
            do throws(Refusal) { try mac.setOrigins(origins) } catch { refusal = error }
        } until: { displays in
            refusal != nil || origins.allSatisfy { id, origin in displays.contains { $0.id == id && $0.frame.origin == origin } }
        }
        if let refusal {
            mac.say("macOS did not change the positions: \(refusal.text)")
        } else if let took = change.took {
            mac.say("Done after \(took.text).")
        } else {
            let last = change.last.map { "The last change came after \($0.text)." } ?? "Nothing changed."
            mac.say("Not every display is in its place after \(limits.appearing.plainText). \(last)")
        }
        let problems = refusal.map { [Problem(text: "macOS did not change the positions: \($0.text)")] } ?? []
        guard change.isRead else { return problems + [problem(Self.unlisted, isMeasured: false)] }
        list(change.displays, wanted: present)
        return problems + differences(change.displays, wanted: present).map { Problem(text: $0) }
    }

    /// `known` are the differences from before, which are not counted again.
    private func comeAndGo(_ desk: [TrialDisplay], known: [String]) -> [Problem] {
        func notMoved() -> Problem { problem("It was not tried whether the portrait displays can change places", isMeasured: false) }
        let leaving = desk.first { $0.name == TrialDisplay.right }!
        var problems: [Problem] = []

        mac.say("Removing \(leaving.name).")
        let id = added[leaving.name]!
        let change = change(within: limits.disappearing) { mac.remove(id) } until: { displays in !displays.contains { $0.id == id } }
        guard let took = change.took else {
            guard change.isRead else { return [problem(Self.unlisted, isMeasured: false), notMoved()] }
            return [problem("macOS still listed \(leaving.name) after \(limits.disappearing.plainText)"), notMoved()]
        }
        added[leaving.name] = nil
        if let before = change.before, before.contains(where: { $0.id == id }) {
            mac.say("It was gone after \(took.text).")
        } else {
            let reason = change.before == nil ? Self.unlisted : "\(leaving.name) was already missing"
            problems.append(problem("\(reason), so the removal was not measured", isMeasured: false))
        }
        list(change.displays, wanted: desk.filter { $0 != leaving })

        problems += add(leaving)
        guard added[leaving.name] != nil else { return problems + [notMoved()] }
        guard let listed = read() else { return problems + [problem(Self.unlisted, isMeasured: false), notMoved()] }
        let moved = differences(listed, wanted: desk).filter { !known.contains($0) }
        mac.say(moved.isEmpty ? "Everything is as it was before." : "Not everything is as it was before. Arranging the displays again.")
        if !moved.isEmpty { problems += arrange(desk).filter { !known.contains($0.text) } }

        mac.say("\(TrialDisplay.left) and \(TrialDisplay.right) change places.")
        let changed = TrialDisplay.changingPlaces(desk)
        guard let before = read() else { return problems + [problem(Self.unlisted, isMeasured: false), notMoved()] }
        for display in changed where [TrialDisplay.left, TrialDisplay.right].contains(display.name) {
            let origin = before.first { $0.id == added[display.name] }?.frame.origin
            if origin == nil || origin == display.frame.origin {
                let state = origin == nil ? "missing" : "in its new place"
                problems.append(problem("\(display.name) was already \(state), so its change of place was not measured", isMeasured: false))
            }
        }
        return problems + arrange(changed).filter { !known.contains($0.text) }
    }

    private func cleanUp() {
        mac.closeTestApp()
        guard !added.isEmpty else { return }
        mac.say("\nRemoving every display that was added.")
        let ids = Array(added.values)
        let change = change(within: limits.disappearing) { ids.forEach(mac.remove) } until: { displays in
            !displays.contains { ids.contains($0.id) }
        }
        added = [:]
        guard change.isRead else { return mac.say(Self.unlisted + ".") }
        mac.say(change.took.map { "They were gone after \($0.text)." } ?? "macOS still listed one after \(limits.disappearing.plainText).")
        list(change.displays, wanted: [])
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

        // The display where it opens comes last. Otherwise, a window that never moves would count as moved there.
        let names = TrialDisplay.desk.map(\.name)
        return (names.filter { added[$0] != main.id } + names.filter { added[$0] == main.id }).compactMap { move(window, to: $0) }
    }

    /// Gives what went wrong. The displays are read before and after, because they can change meanwhile.
    private func move(_ window: Int, to name: String) -> Problem? {
        let offset = 200.0
        guard let listed = read() else { return problem("\(name): \(Self.unlisted)", isMeasured: false) }
        guard let wanted = listed.first(where: { $0.id == added[name] })?.frame else { return problem("macOS does not list \(name)", isMeasured: false) }
        guard let before = mac.frame(of: window) else { return problem("\(name): macOS does not list the window any more") }
        guard !wanted.contains(before) else {
            return problem("\(name): the window was already there, at \(before.origin.text), so no move was measured", isMeasured: false)
        }
        let target = CGPoint(x: wanted.minX + offset, y: wanted.minY + offset)
        do throws(Refusal) { try mac.moveTestWindow(window, to: target) } catch {
            return problem("\(name): macOS did not move the window: \(error.text)\(whereabouts(of: window))")
        }
        _ = wait(within: limits.arriving) { mac.frame(of: window)?.origin == target }
        guard let frame = mac.frame(of: window) else { return problem("\(name): macOS does not list the window any more") }
        guard frame.origin != before.origin else { return problem("\(name): the window did not move. It is at \(frame.origin.text)") }
        guard let now = read() else { return problem("\(name): \(Self.unlisted)", isMeasured: false) }
        guard let place = now.first(where: { $0.id == added[name] })?.frame else { return problem("macOS does not list \(name)", isMeasured: false) }
        guard place.contains(frame) else { return problem("\(name): the window is not there, but at \(frame.origin.text)") }
        guard !now.contains(where: { $0.id != added[name] && $0.frame.intersects(frame) }) else {
            return problem("\(name): the window is at \(frame.origin.text), but another display is there too", isMeasured: false)
        }
        let exactly = frame.origin == target ? "" : ", and not at \(target.text)"
        mac.say("\(name): the window is there, at \(frame.origin.text)\(exactly).")
        return nil
    }

    private func whereabouts(of window: Int) -> String {
        mac.frame(of: window).map { ". It is at \($0.origin.text)" } ?? ". macOS does not list it"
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
        /// Right before the change. Nil if macOS could not list them.
        let before: [ConnectedDisplay]?
        /// The last ones that macOS listed.
        let displays: [ConnectedDisplay]
        /// False if macOS could not list the displays at the end.
        let isRead: Bool
        /// Until the displays were as wanted. Nil if they were not in time.
        let took: Duration?
        /// Until macOS changed something for the last time. Nil if it changed nothing.
        let last: Duration?
    }

    /// Starts a change, and waits until the displays are as wanted and nothing changes any more.
    private func change(within limit: Duration, by action: () -> Void, until isDone: ([ConnectedDisplay]) -> Bool) -> Change {
        // Also takes the announcements from before the change.
        let before = read()
        var latest = before ?? []
        var isRead = true
        let start = mac.awake
        action()
        var since: Duration?
        var last: Duration?
        func result() -> Change {
            Change(
                before: before, displays: latest, isRead: isRead, took: since.map { max($0 - start, .zero) },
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
                if isDone(displays) { since = since ?? reading.awake } else { since = nil }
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
