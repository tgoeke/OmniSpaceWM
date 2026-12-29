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
        case notTried(String)
    }

    struct Limits: Sendable {
        let appearing, disappearing, settling, opening, arriving, look: Duration

        init(_ settings: Settings) {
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
    /// The displays that GitHub's Mac had before.
    private var own: [UInt32] = []
    /// By name. A display gets a new number each time that it is added.
    private var added: [String: UInt32] = [:]

    init(on mac: any TrialMac, limits: Limits) {
        (self.mac, self.limits) = (mac, limits)
    }

    @discardableResult
    func run() -> [Answer] {
        mac.say("macOS \(mac.system)")
        mac.say("Permission to control other applications: \(mac.isTrusted ? "yes" : "no")")
        let start = displays
        own = start.map(\.id)
        mac.say("Displays at the start: \(start.isEmpty ? "none" : "\(start.count)")")
        list(start, wanted: [])

        let answers = askAll()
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
        guard first.isEmpty else { return [.doesNotWork(first)] + Self.notTried(3, "one display does not work") }

        mac.say("\n2. The four displays of the desk")
        var problems = desk.dropFirst().flatMap(add)
        let missing = desk.map(\.name).filter { added[$0] == nil }
        mac.say("Arranging the displays as on the desk.")
        problems += arrange(desk)
        let four: Answer = problems.isEmpty ? .works : .doesNotWork(problems)
        guard missing.isEmpty else { return [.works, four] + Self.notTried(2, "\(missing.joined(separator: ", ")) is missing") }

        mac.say("\n3. Displays that come and go")
        // Another scale, for example, is an answer to the second question only.
        problems = comeAndGo(desk, known: differences(displays, wanted: desk))
        let changes: Answer = problems.isEmpty ? .works : .doesNotWork(problems)

        mac.say("\n4. A real window")
        problems = moveWindow()
        return [.works, four, changes, problems.isEmpty ? .works : .doesNotWork(problems)]
    }

    private static func notTried(_ count: Int, _ reason: String) -> [Answer] { Array(repeating: .notTried(reason), count: count) }

    // MARK: Displays

    /// Gives what went wrong. Another resolution is only written down here, because `arrange` compares everything.
    private func add(_ display: TrialDisplay) -> [String] {
        mac.say("Adding \(display.name).")
        var id: UInt32?
        var refusal: Refusal?
        let change = change(within: limits.appearing) {
            do throws(Refusal) { id = try mac.add(display) } catch { refusal = error }
        } until: { displays in refusal != nil || displays.contains { $0.id == id } }
        if let refusal { return [problem("\(display.name) was not added: \(refusal.text)")] }
        guard let id, let took = change.took else {
            if let id { mac.remove(id) }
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
    private func arrange(_ wanted: [TrialDisplay]) -> [String] {
        let present = wanted.filter { added[$0.name] != nil }
        var origins: [UInt32: CGPoint] = [:]
        for display in present { origins[added[display.name]!] = display.frame.origin }
        // Below the main display, where the desk has none.
        var x = 0.0
        for display in displays where own.contains(display.id) {
            origins[display.id] = CGPoint(x: x, y: TrialDisplay.desk[0].frame.maxY)
            x += display.frame.width
        }
        var refusal: Refusal?
        let change = change(within: limits.appearing) {
            do throws(Refusal) { try mac.setOrigins(origins) } catch { refusal = error }
        } until: { displays in
            refusal != nil || present.allSatisfy { wanted in
                displays.contains { $0.id == added[wanted.name] && $0.frame.origin == wanted.frame.origin }
            }
        }
        if let refusal {
            mac.say("macOS did not change the positions: \(refusal.text)")
        } else if let took = change.took {
            mac.say("Done after \(took.text).")
        } else {
            let last = change.last.map { "The last change came after \($0.text)." } ?? "Nothing changed."
            mac.say("Not every display is in its place after \(limits.appearing.plainText). \(last)")
        }
        list(change.displays, wanted: present)
        return (refusal.map { ["macOS did not change the positions: \($0.text)"] } ?? []) + differences(change.displays, wanted: present)
    }

    /// `known` are the differences from before, which are not counted again.
    private func comeAndGo(_ desk: [TrialDisplay], known: [String]) -> [String] {
        let notMoved = "It was not tried whether the portrait displays can change places"
        let leaving = desk.first { $0.name == TrialDisplay.right }!
        var problems: [String] = []

        mac.say("Removing \(leaving.name).")
        let id = added[leaving.name]!
        let change = change(within: limits.disappearing) { mac.remove(id) } until: { displays in !displays.contains { $0.id == id } }
        guard let took = change.took else {
            return [problem("macOS still listed \(leaving.name) after \(limits.disappearing.plainText)"), problem(notMoved)]
        }
        added[leaving.name] = nil
        mac.say("It was gone after \(took.text).")
        list(change.displays, wanted: desk.filter { $0 != leaving })

        problems += add(leaving)
        guard added[leaving.name] != nil else { return problems + [problem(notMoved)] }
        let moved = differences(displays, wanted: desk).filter { !known.contains($0) }
        mac.say(moved.isEmpty ? "Everything is as it was before." : "Not everything is as it was before. Arranging the displays again.")
        if !moved.isEmpty { problems += arrange(desk).filter { !known.contains($0) } }

        mac.say("\(TrialDisplay.left) and \(TrialDisplay.right) change places.")
        return problems + arrange(TrialDisplay.changingPlaces(desk)).filter { !known.contains($0) }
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
        mac.say(change.took.map { "They were gone after \($0.text)." } ?? "macOS still listed one after \(limits.disappearing.plainText).")
        list(change.displays, wanted: [])
    }

    // MARK: The window

    private func moveWindow() -> [String] {
        let places = displays.filter { added.values.contains($0.id) }
        guard let main = places.first(where: \.isMain) ?? places.first else { return [problem("macOS lists no display")] }
        let size = CGSize(width: 480, height: 320), offset = 200.0
        guard mac.openTestWindow(at: CGRect(origin: main.frame.origin, size: size).offsetBy(dx: offset / 2, dy: offset / 2)) else {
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

        var problems: [String] = []
        // By name, in the order of the desk.
        for name in TrialDisplay.desk.map(\.name) {
            guard let place = places.first(where: { $0.id == added[name] })?.frame else {
                problems.append(problem("macOS does not list \(name)"))
                continue
            }
            let target = CGPoint(x: place.minX + offset, y: place.minY + offset)
            do throws(Refusal) { try mac.moveTestWindow(window, to: target) } catch {
                problems.append(problem("\(name): macOS did not move the window: \(error.text)\(whereabouts(of: window))"))
                continue
            }
            _ = wait(within: limits.arriving) { mac.frame(of: window)?.origin == target }
            guard let frame = mac.frame(of: window) else {
                problems.append(problem("\(name): macOS does not list the window any more"))
                continue
            }
            if place.contains(frame) {
                let exactly = frame.origin == target ? "" : ", and not at \(target.text)"
                mac.say("\(name): the window is there, at \(frame.origin.text)\(exactly).")
            } else {
                problems.append(problem("\(name): the window is not there, but at \(frame.origin.text)"))
            }
        }
        return problems
    }

    private func whereabouts(of window: Int) -> String {
        mac.frame(of: window).map { ". It is at \($0.origin.text)" } ?? ". macOS does not list it"
    }

    // MARK: Looking

    /// Now. Empty if macOS does not list them.
    private var displays: [ConnectedDisplay] { mac.readings().last?.displays ?? [] }

    private struct Change {
        let displays: [ConnectedDisplay]
        /// Until the displays were as wanted. Nil if they were not in time.
        let took: Duration?
        /// Until macOS changed something for the last time. Nil if it changed nothing.
        let last: Duration?
    }

    /// Starts a change, and waits until the displays are as wanted and nothing changes any more.
    private func change(within limit: Duration, by action: () -> Void, until isDone: ([ConnectedDisplay]) -> Bool) -> Change {
        // Also takes the announcements from before the change.
        var latest = displays
        let start = mac.awake
        action()
        var since: Duration?
        var last: Duration?
        func result() -> Change {
            Change(displays: latest, took: since.map { max($0 - start, .zero) }, last: last.map { max($0 - start, .zero) })
        }
        while true {
            for reading in mac.readings() {
                let displays = reading.displays ?? []
                if displays.states != latest.states { last = reading.awake }
                latest = displays
                if reading.displays != nil, isDone(displays) { since = since ?? reading.awake } else { since = nil }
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

    private func differences(_ displays: [ConnectedDisplay], wanted: [TrialDisplay]) -> [String] {
        wanted.flatMap { display in
            guard let state = displays.first(where: { $0.id == added[display.name] })?.state else { return ["\(display.name): missing"] }
            return display.differences(from: state).map { "\(display.name): \($0)" }
        }
    }

    // MARK: Text

    private func problem(_ text: String) -> String {
        mac.say(text + ".")
        return text
    }

    /// Everything that macOS reports, and how it differs from what is wanted.
    private func list(_ displays: [ConnectedDisplay], wanted: [TrialDisplay]) {
        for display in displays {
            let name = added.first { $0.value == display.id }?.key ?? (own.contains(display.id) ? "GitHub's display" : "A new display")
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
