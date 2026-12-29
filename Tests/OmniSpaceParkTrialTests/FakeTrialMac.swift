import CoreGraphics
import OmniSpaceParkCore
import OmniSpaceParkTrial

/// Stands in for GitHub's Mac. It has a display of its own and follows every request, unless a test says otherwise.
@MainActor
final class FakeTrialMac: TrialMac {
    let system = "Version 27.0.1"
    var isTrusted = true
    private(set) var awake = Duration.zero
    private(set) var lines: [String] = []
    /// Everything that was asked for.
    private(set) var requests: [String] = []

    var displays = [state(1, CGRect(x: 0, y: 0, width: 1024, height: 768))]
    /// Earlier states since the last look, which macOS announced.
    var announced: [[ConnectedDisplay]] = []
    /// macOS cannot list the displays.
    var cannotList = false
    /// When it can again.
    var failsUntil: Duration?
    /// What happens when the trial has said a line.
    var at: [String: (FakeTrialMac) -> Void] = [:]
    private var nextID: UInt32 = 10
    private var later: [(time: Duration, change: () -> Void)] = []

    /// How long macOS takes for each change of the displays.
    var delay = Duration.milliseconds(300)
    /// The names of displays that macOS refuses, or takes but never lists.
    var refused: Set<String> = []
    var neverListed: Set<String> = []
    /// Refused when they are added again.
    var comesOnlyOnce: Set<String> = []
    /// Displays that cannot be removed.
    var staysListed = false
    /// macOS adds every display without a doubled resolution first.
    var startsWithoutDoubling = false
    var offersNoDoubling = false
    var refusesPositions = false
    /// macOS puts a display that is added again where it was.
    var remembersPlaces = false
    private var places: [String: CGPoint] = [:]
    /// macOS puts a display somewhere else than asked.
    var movesElsewhere: Set<String> = []
    /// One display changes its refresh rate at every look.
    var neverSettles = false

    var hasTestApp = true
    var windowOpens = true
    var testAppEnds = false
    var refusesToMove: Set<String> = []
    var keepsWindow = false
    /// macOS ignores the first move only.
    var keepsWindowOnce = false
    /// The display where macOS opens the window, if it is not the one that was asked for.
    var opensOn: String?
    /// What happens when the trial has asked for a move.
    var onMove: (FakeTrialMac) -> Void = { _ in }
    var window: CGRect?
    private(set) var testApp: TestAppStatus?

    static func state(_ id: UInt32, _ frame: CGRect, scale: Double = 1) -> ConnectedDisplay {
        ConnectedDisplay(
            id: id, key: "\(id)", name: "Display \(id)", vendor: 0, product: 0, serial: 0, isMain: frame.origin == .zero,
            state: ConnectedDisplay.State(
                frame: frame, pixels: CGSize(width: frame.width * scale, height: frame.height * scale), refreshRate: 60, isMirror: false))
    }

    func wait(_ duration: Duration) {
        awake += duration
        if let failsUntil, awake >= failsUntil { cannotList = false }
        while let index = later.firstIndex(where: { $0.time <= awake }) { later.remove(at: index).change() }
    }

    func say(_ text: String) {
        lines += text.split(separator: "\n").map(String.init)
        at[text]?(self)
    }

    func lose(_ name: String) { displays.removeAll { names[$0.id] == name } }

    func put(_ name: String, at origin: CGPoint) {
        displays = displays.map {
            names[$0.id] == name ? Self.state($0.id, CGRect(origin: origin, size: $0.frame.size), scale: $0.state.scale) : $0
        }
    }

    func after(_ delay: Duration? = nil, _ change: @escaping () -> Void) { later.append((awake + (delay ?? self.delay), change)) }

    // MARK: Displays

    private var names: [UInt32: String] = [1: "GitHub's display", 2: "GitHub's second display"]

    func readings() -> [DisplayReading] {
        if neverSettles { displays[0].state.refreshRate = displays[0].state.refreshRate == 60 ? 50 : 60 }
        defer { announced = [] }
        return (announced + [cannotList ? nil : displays]).map { DisplayReading(time: awake, awake: awake, displays: $0) }
    }

    func add(_ display: TrialDisplay) throws(Refusal) -> UInt32 {
        requests.append("add \(display.name)")
        guard !refused.contains(display.name), !(comesOnlyOnce.contains(display.name) && names.values.contains(display.name)) else { throw Refusal("macOS refused the resolution") }
        nextID += 1
        let id = nextID
        names[id] = display.name
        guard !neverListed.contains(display.name) else { return id }
        after { [self] in
            // To the right of all others, as macOS does it.
            let edge = displays.map(\.frame.maxX).max() ?? 0
            let origin = (remembersPlaces ? places[display.name] : nil) ?? CGPoint(x: edge, y: 0)
            let place = CGRect(origin: origin, size: display.frame.size)
            displays.append(Self.state(id, place, scale: startsWithoutDoubling ? 1 : display.scale))
        }
        return id
    }

    func remove(_ display: UInt32) {
        requests.append("remove \(names[display] ?? "a display that was not added")")
        guard !staysListed else { return }
        after { [self] in displays.removeAll { $0.id == display } }
    }

    func chooseResolution(of wanted: TrialDisplay, for display: UInt32) throws(Refusal) {
        requests.append("resolution of \(wanted.name)")
        guard !offersNoDoubling else { throw Refusal("it offers only 3360 x 1890 at 1x") }
        after { [self] in
            guard let index = displays.firstIndex(where: { $0.id == display }) else { return }
            displays[index] = Self.state(display, displays[index].frame, scale: wanted.scale)
        }
    }

    func setOrigins(_ origins: [UInt32: CGPoint]) throws(Refusal) {
        requests.append("positions")
        guard !refusesPositions else { throw Refusal("CGError 1001") }
        after { [self] in
            displays = displays.map { display in
                guard var origin = origins[display.id] else { return display }
                if let name = names[display.id] { places[name] = origin }
                if let name = names[display.id], movesElsewhere.contains(name) { origin.y += 40 }
                return Self.state(display.id, CGRect(origin: origin, size: display.frame.size), scale: display.state.scale)
            }
        }
    }

    // MARK: The window

    func openTestWindow(at frame: CGRect) -> Bool {
        requests.append("open the window")
        guard hasTestApp else { return false }
        testApp = TestAppStatus(pid: 42, end: testAppEnds ? .other : nil)
        if windowOpens, !testAppEnds {
            window = frame
            if let place = displays.first(where: { names[$0.id] == opensOn })?.frame { window?.origin = place.origin }
            testApp?.output = "opened pid=42 window=7 frame=0,0,480,320 state=normal\n"
        }
        return true
    }

    func closeTestApp() {
        requests.append("close the test application")
        window = nil
        testApp?.end = .other
    }

    func frame(of window: Int) -> CGRect? { window == 7 ? self.window : nil }

    func moveTestWindow(_ window: Int, to origin: CGPoint) throws(Refusal) {
        let name = displays.first { $0.frame.contains(origin) }.flatMap { names[$0.id] } ?? "nowhere"
        requests.append("move to \(name)")
        defer { onMove(self) }
        guard !refusesToMove.contains(name) else { throw Refusal("the application did not answer") }
        if !keepsWindow, !keepsWindowOnce { self.window?.origin = origin }
        keepsWindowOnce = false
    }
}
