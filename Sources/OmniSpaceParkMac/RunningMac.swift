import AppKit
@preconcurrency import ApplicationServices
import OmniSpaceParkCore
import OmniSpaceParkSettings
import Synchronization

extension NoAnswer {
    /// `AXIsProcessTrusted` is true if the terminal may control only some applications. Every request to another one
    /// then fails with this error.
    init(_ error: AXError) { self.init(isForbidden: error == .apiDisabled) }
}

/// The Mac that this command runs on. Displays and applications are read once, at the start.
public final class RunningMac: Mac {
    /// Accessibility elements can be used from any thread.
    private struct Element: @unchecked Sendable {
        let reference: AXUIElement
    }

    public let isTrusted = AXIsProcessTrusted()
    public let terminalPid: Int32?
    public let displays: [Display]
    public let applications: [Application]
    /// For an application to answer one request.
    private let request: Duration
    /// Nil if macOS did not say, or if `displays` are from another moment.
    private let arrangement: [CGDirectDisplayID: CGRect]?
    private let earlierChanges: Int
    private let elements = Mutex<[Element]>([])
    private let numbers = Mutex(WindowNumbers())
    private let readList: @Sendable (CGWindowListOption) -> [NSDictionary]?
    /// The process that shows Mission Control is found by its bundle ID, because its name can be another one in other languages.
    private let findMissionControl: @Sendable () -> Set<Int32>
    private let readArrangement: @Sendable () -> [CGDirectDisplayID: CGRect]?
    /// The first ones that were found. If they are others later, macOS can have closed the view, and its lists do not count any more.
    private let missionControl: Mutex<(pids: Set<Int32>, haveChanged: Bool)>

    @MainActor
    public convenience init(request: Duration) {
        self.init(
            request: request, readList: { CGWindowListCopyWindowInfo($0, kCGNullWindowID) as? [NSDictionary] },
            findMissionControl: {
                Starts.alive(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").map(\.processIdentifier))
            })
    }

    /// The tests give a recorded list, and can say which applications run and which displays CoreGraphics has.
    @MainActor
    init(
        request: Duration, readList: @escaping @Sendable (CGWindowListOption) -> [NSDictionary]?,
        findMissionControl: @escaping @Sendable () -> Set<Int32>,
        readApplications: @MainActor () -> [Application] = RunningMac.readApplications,
        readArrangement: @escaping @Sendable () -> [CGDirectDisplayID: CGRect]? = RunningMac.readArrangement
    ) {
        self.request = request
        self.readList = readList
        self.findMissionControl = findMissionControl
        self.readArrangement = readArrangement
        missionControl = Mutex((findMissionControl(), false))
        // Without a running NSApplication, AppKit leaves out the menu bars of all displays but the main one.
        NSApplication.shared.setActivationPolicy(.prohibited)
        terminalPid = Self.findTerminal()?.processIdentifier
        _ = Self.listening
        applications = readApplications()
        // The displays come last, because a run watches them only from then on, and reading the applications can take long.
        earlierChanges = Self.changesOfDisplays.withLock { $0 }
        let before = readArrangement()
        let read = Self.readDisplays()
        let after = readArrangement()
        displays = Self.displays(before, after, read)
        arrangement = Self.arrangement(before, after, read)
    }

    @MainActor
    private static func readApplications() -> [Application] {
        NSWorkspace.shared.runningApplications
            .filter { canHaveWindows($0.activationPolicy) && $0.processIdentifier != getpid() }.map(application)
    }

    private static func application(_ running: NSRunningApplication) -> Application {
        Application(
            pid: running.processIdentifier, name: running.localizedName ?? "Process \(running.processIdentifier)",
            bundleID: running.bundleIdentifier, isHidden: running.isHidden, isBackground: running.activationPolicy == .accessory)
    }

    static func canHaveWindows(_ policy: NSApplication.ActivationPolicy) -> Bool { policy != .prohibited }

    public func application(_ pid: Int32) -> Application? {
        NSRunningApplication(processIdentifier: pid).flatMap { Self.canHaveWindows($0.activationPolicy) ? Self.application($0) : nil }
    }

    public func isRunning(_ application: Application) -> Bool {
        kill(application.pid, 0) == 0 || errno == EPERM
    }

    // MARK: The permission

    public var canNameApplications: Bool { if #available(macOS 27.3, *) { true } else { false } }

    /// Without the option that asks the person. True for every application if the terminal controls the whole Mac.
    public func mayControl(_ application: Application) -> Bool? {
        guard #available(macOS 27.3, *), let id = application.bundleID else { return nil }
        return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: id] as CFDictionary)
    }

    /// Read only for a message, because a slow disk must not hold up a rescue.
    public var terminalName: String? {
        Self.terminalToName(terminalPid, environment: ProcessInfo.processInfo.environment) { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id).map { ($0.processIdentifier, $0.activationPolicy) }
        }.flatMap(Self.nameInSettings)
    }

    /// Only for messages. The open sessions of iTerm2 belong to no application once it was restarted, but the shells in them
    /// keep the identifier that macOS gave it.
    static func terminalToName(
        _ found: Int32?, environment: [String: String],
        running: (String) -> [(pid: Int32, policy: NSApplication.ActivationPolicy)]
    ) -> Int32? {
        found ?? environment["__CFBundleIdentifier"].flatMap { id in running(id).first { $0.policy == .regular }?.pid }
    }

    public func nameInSettings(of application: Application) -> String? { Self.nameInSettings(of: application.pid) }

    private static func nameInSettings(of pid: Int32) -> String? {
        guard let application = NSRunningApplication(processIdentifier: pid) else { return nil }
        return application.bundleURL.map { nameInSettings(atPath: $0.path) } ?? application.localizedName
    }

    /// The name in Finder, which can show the extension.
    static func nameInSettings(atPath path: String) -> String {
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// macOS 27.3 shows no dialog for a request of a command, so the list opens instead. The old name in the address opens
    /// the right one.
    public func openPermissionList() -> Bool {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility").map(NSWorkspace.shared.open) ?? false
    }

    // MARK: Reading windows

    public func windows(of application: Application) throws(NoAnswer) -> [AppWindow] {
        var windows: [AppWindow] = []
        try readWindows(of: application, while: { true }) { windows.append($0) }
        return windows
    }

    public func readWindows(of application: Application, while goesOn: () -> Bool, found: (AppWindow) -> Void) throws(NoAnswer) {
        for reference in try references(of: application) {
            guard goesOn() else { throw NoAnswer() }
            if let window = try window(reference, of: application) { found(window) }
        }
    }

    /// Asks only the application for the list, and none of the windows in it.
    private func references(of application: Application) throws(NoAnswer) -> [AXUIElement] {
        let element = AXUIElementCreateApplication(application.pid)
        limitWaiting(for: element)
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) {
        case .success: return value as? [AXUIElement] ?? []
        case .noValue, .attributeUnsupported: return []
        case let error: throw NoAnswer(error)
        }
    }

    /// Reads one window by its number, and no other one. Nil if the application does not list it.
    func window(numbered number: Int, of application: Application) throws(NoAnswer) -> AppWindow? {
        let ids = try references(of: application).map(knownID)
        let start = ContinuousClock.now
        let id = try numbers.withLock { (numbers) throws(NoAnswer) in
            try numbers.find(
                number, among: ids, ask: { (id) throws(NoAnswer) in try windowNumber(of: element(id)) },
                now: { start.duration(to: .now) }, slow: request, answers: { answers(application.pid) })
        }
        return try id.flatMap { (id) throws(NoAnswer) in try look(at: id, inHiddenApplication: application.isHidden) }
    }

    /// The same window keeps its ID.
    private func knownID(of reference: AXUIElement) -> Int {
        let id = elements.withLock { elements in elements.firstIndex { CFEqual($0.reference, reference) } }
        if let id { return id }
        limitWaiting(for: reference)
        let element = Element(reference: reference)
        return elements.withLock {
            $0.append(element)
            return $0.count - 1
        }
    }

    /// Whether it answers a simple question about itself.
    func answers(_ pid: Int32) -> Bool {
        let element = AXUIElementCreateApplication(pid)
        limitWaiting(for: element)
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) != .cannotComplete
    }

    /// Nil if the window has closed, or is not a window at all.
    private func window(_ reference: AXUIElement, of application: Application) throws(NoAnswer) -> AppWindow? {
        limitWaiting(for: reference)
        guard let (kind, frame) = try look(at: reference, inHiddenApplication: application.isHidden) else { return nil }
        let element = Element(reference: reference)
        let id = elements.withLock {
            $0.append(element)
            return $0.count - 1
        }
        return AppWindow(id: id, kind: kind, frame: frame)
    }

    /// Asks once. Nil if the window has closed, or is not a window at all.
    private func look(
        at reference: AXUIElement, inHiddenApplication: Bool
    ) throws(NoAnswer) -> (kind: AppWindow.Kind, frame: CGRect)? {
        let values = try read(
            [kAXSubroleAttribute, kAXMinimizedAttribute, "AXFullScreen", kAXPositionAttribute, kAXSizeAttribute],
            of: reference)
        return try Self.window(values, inHiddenApplication: inHiddenApplication)
    }

    /// From the answer to `look`.
    static func window(
        _ values: [AnyObject]?, inHiddenApplication: Bool
    ) throws(NoAnswer) -> (kind: AppWindow.Kind, frame: CGRect)? {
        guard let values else { return nil }
        let subrole = values[0] as? String
        guard let frame = frame(position: values[3], size: values[4]) else {
            if subrole == kAXStandardWindowSubrole { throw NoAnswer() }
            return nil
        }
        let kind = AppWindow.Kind(
            subrole: subrole, isMinimized: values[1] as? Bool == true, isFullscreen: values[2] as? Bool == true,
            inHiddenApplication: inHiddenApplication)
        return (kind, frame)
    }

    func listedWindows() -> [ListedWindow]? { list([.optionOnScreenOnly, .excludeDesktopElements])?.map(\.window) }

    func everyWindow() -> [(window: ListedWindow, isOnScreen: Bool)]? { list([.optionAll, .excludeDesktopElements]) }

    public func onScreenWindows() -> WindowSnapshot<ListedWindow>? {
        snapshot(.optionOnScreenOnly).map { WindowSnapshot(windows: $0.windows.map(\.window), isMissionControlOpen: $0.isMissionControlOpen) }
    }

    public func allWindows() -> WindowSnapshot<KnownWindow>? {
        guard let open = OpenWindows(), let all = snapshot(.optionAll) else { return nil }
        let windows = all.windows.map { KnownWindow(window: $0.window, isOpenHere: $0.isOnScreen ? true : open.isOpenHere($0.window)) }
        return WindowSnapshot(windows: windows, isMissionControlOpen: all.isMissionControlOpen)
    }

    public func isMissionControlOpen() -> Bool? { snapshot(.optionOnScreenOnly)?.isMissionControlOpen }

    public func windowsAtTheStart() -> WindowSnapshot<ListedWindow>? { onScreenWindows() }

    public func isMissionControlOpen(besides window: Int) -> (isOpen: Bool?, place: CGRect?) {
        let snapshot = snapshot(.optionOnScreenOnly)
        return (snapshot?.isMissionControlOpen, snapshot?.windows.first { $0.window.number == window }?.window.frame)
    }

    private func snapshot(_ option: CGWindowListOption) -> WindowSnapshot<(window: ListedWindow, isOnScreen: Bool)>? {
        let before = missionControl.withLock { $0.pids }
        // With the desktop, because it can own the windows of this process.
        guard let list = list(option) else { return nil }
        // Only after the list, so that it shows if the process ended before that.
        let now = findMissionControl()
        let haveChanged = missionControl.withLock { known in
            if known.pids.isEmpty { known.pids = now }
            if !before.isEmpty, now != before { known.haveChanged = true }
            return known.haveChanged
        }
        // Nor does this list count if the process was not known before it.
        var snapshot = Self.snapshot(list, missionControl: before.union(now))
        if haveChanged || before.isEmpty { snapshot.isMissionControlOpen = nil }
        return snapshot
    }

    /// One list of macOS, which includes the desktop.
    static func snapshot(
        _ list: [(window: ListedWindow, isOnScreen: Bool)], missionControl pids: Set<Int32>
    ) -> WindowSnapshot<(window: ListedWindow, isOnScreen: Bool)> {
        WindowSnapshot(
            windows: list.filter { $0.window.layer >= 0 && !pids.contains($0.window.pid) },
            // Without the process, nobody knows.
            isMissionControlOpen: pids.isEmpty ? nil : list.filter { $0.isOnScreen && pids.contains($0.window.pid) }.map(\.window).showMissionControl)
    }

    private func list(_ option: CGWindowListOption) -> [(window: ListedWindow, isOnScreen: Bool)]? {
        readList(option).map(Self.windows)
    }

    static func windows(_ entries: [NSDictionary]) -> [(window: ListedWindow, isOnScreen: Bool)] {
        entries.compactMap { entry in
            guard let number = entry[kCGWindowNumber] as? Int, let pid = entry[kCGWindowOwnerPID] as? Int32,
                let layer = entry[kCGWindowLayer] as? Int, let bounds = entry[kCGWindowBounds] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            let window = ListedWindow(
                number: number, pid: pid, layer: layer, alpha: entry[kCGWindowAlpha] as? Double ?? 1, frame: frame)
            return (window, entry[kCGWindowIsOnscreen] as? Bool ?? false)
        }
    }

    // MARK: Moving windows

    /// Not from NSRunningApplication, which can be late.
    public func isHidden(_ application: Application) throws(NoAnswer) -> Bool {
        let element = AXUIElementCreateApplication(application.pid)
        limitWaiting(for: element)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXHiddenAttribute as CFString, &value)
        try Self.confirmAnswer(result)
        return value as? Bool == true
    }

    public func look(at window: Int, inHiddenApplication: Bool) throws(NoAnswer) -> AppWindow? {
        guard let (kind, frame) = try look(at: element(window), inHiddenApplication: inHiddenApplication)
        else { return nil }
        return AppWindow(id: window, kind: kind, frame: frame)
    }

    public func frame(of window: Int) throws(NoAnswer) -> CGRect? {
        guard let values = try read([kAXPositionAttribute, kAXSizeAttribute], of: element(window)) else { return nil }
        guard let frame = Self.frame(position: values[0], size: values[1]) else { throw NoAnswer() }
        return frame
    }

    public func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer) {
        var position = position
        try set(kAXPositionAttribute, AXValueCreate(.cgPoint, &position), of: window)
    }

    public func setSize(_ size: CGSize, of window: Int) throws(NoAnswer) {
        var size = size
        try set(kAXSizeAttribute, AXValueCreate(.cgSize, &size), of: window)
    }

    private func set(_ attribute: String, _ value: AXValue?, of window: Int) throws(NoAnswer) {
        guard let value else { return }
        try Self.confirmAnswer(AXUIElementSetAttributeValue(element(window), attribute as CFString, value))
    }

    /// Any other error is an answer too, and what the window did shows in its frame.
    static func confirmAnswer(_ result: AXError) throws(NoAnswer) {
        if result == .cannotComplete || result == .apiDisabled { throw NoAnswer(result) }
    }

    public func number(of window: Int) throws(NoAnswer) -> Int? {
        try Self.numberUnlessForbidden { () throws(NoAnswer) in try windowNumber(of: element(window)) }
    }

    /// Without a number, positions are compared. But a refusal means that nothing about the window is certain.
    static func numberUnlessForbidden(_ read: () throws(NoAnswer) -> Int?) throws(NoAnswer) -> Int? {
        do throws(NoAnswer) { return try read() } catch {
            if error.isForbidden { throw error }
            return nil
        }
    }

    // MARK: Accessibility

    private func element(_ window: Int) -> AXUIElement { elements.withLock { $0[window] }.reference }

    private func limitWaiting(for element: AXUIElement) {
        AXUIElementSetMessagingTimeout(element, Float(request.inSeconds))
    }

    /// Reads several attributes with one request. Nil if the window has closed.
    private func read(_ attributes: [String], of element: AXUIElement) throws(NoAnswer) -> [AnyObject]? {
        var values: CFArray?
        let result = AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, [], &values)
        return try Self.values(values as? [AnyObject], result, count: attributes.count)
    }

    /// The request can succeed with an error in place of each value.
    static func values(_ values: [AnyObject]?, _ result: AXError, count: Int) throws(NoAnswer) -> [AnyObject]? {
        switch result {
        case .success: break
        case .invalidUIElement: return nil
        case let error: throw NoAnswer(error)
        }
        guard let values, values.count == count else { throw NoAnswer() }
        let errors = values.compactMap(error)
        if errors.contains(.apiDisabled) { throw NoAnswer(.apiDisabled) }
        if errors.contains(.invalidUIElement) { return nil }
        if errors.contains(.cannotComplete) { throw NoAnswer() }
        return values
    }

    /// An attribute that could not be read has an error in place of its value.
    private static func error(_ value: AnyObject) -> AXError? {
        var error = AXError.success
        guard let value = accessibilityValue(value), AXValueGetValue(value, .axError, &error) else { return nil }
        return error
    }

    private static func frame(position: AnyObject, size: AnyObject) -> CGRect? {
        var frame = CGRect.zero
        guard let position = accessibilityValue(position), let size = accessibilityValue(size),
            AXValueGetValue(position, .cgPoint, &frame.origin), AXValueGetValue(size, .cgSize, &frame.size)
        else { return nil }
        return frame
    }

    private static func accessibilityValue(_ value: AnyObject) -> AXValue? {
        CFGetTypeID(value) == AXValueGetTypeID() ? (value as! AXValue) : nil
    }

    // MARK: Displays and the terminal

    /// The main thread must run its run loop meanwhile, because macOS reports changes there.
    public func displaysHaveChanged() -> Bool {
        arrangement == nil || Self.changesOfDisplays.withLock { $0 } != earlierChanges || readArrangement() != arrangement
    }

    /// Those that macOS announced. Between two looks, a display can go and come back.
    private static let changesOfDisplays = Mutex(0)
    private static let listening: Void = {
        CGDisplayRegisterReconfigurationCallback({ _, _, _ in RunningMac.displaysWereAnnounced() }, nil)
    }()
    static func displaysWereAnnounced() { changesOfDisplays.withLock { $0 += 1 } }

    /// Straight from CoreGraphics, because the list in AppKit can be late. The main display is at 0, 0.
    @Sendable static func readArrangement() -> [CGDirectDisplayID: CGRect]? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return nil }
        return Dictionary(ids.prefix(Int(count)).map { ($0, CGDisplayBounds($0)) }, uniquingKeysWith: { first, _ in first })
    }

    /// None if macOS says before and after reading them that there are none, as while they sleep. AppKit can still have old ones then.
    static func displays(
        _ before: [CGDirectDisplayID: CGRect]?, _ after: [CGDirectDisplayID: CGRect]?, _ read: [(display: Display, inAppKit: CGRect)]
    ) -> [Display] {
        before?.isEmpty == true && after?.isEmpty == true ? [] : read.map(\.display)
    }

    /// Nil if it changed while `read` was read, or if AppKit has others.
    static func arrangement(
        _ before: [CGDirectDisplayID: CGRect]?, _ after: [CGDirectDisplayID: CGRect]?, _ read: [(display: Display, inAppKit: CGRect)]
    ) -> [CGDirectDisplayID: CGRect]? {
        guard let before, before == after, areTogether(Array(before.values), read) else { return nil }
        return before
    }

    /// Whether AppKit has the same displays at the same places. Mirrored displays share a place.
    private static func areTogether(_ arrangement: [CGRect], _ read: [(display: Display, inAppKit: CGRect)]) -> Bool {
        Set(arrangement) == Set(read.map(\.display.frame))
            && read.allSatisfy { display, inAppKit in
                abs(display.frame.minX - inAppKit.minX) <= 1 && abs(display.frame.minY - inAppKit.minY) <= 1
                    && abs(display.frame.width - inAppKit.width) <= 1 && abs(display.frame.height - inAppKit.height) <= 1
            }
    }

    /// Each with its frame as AppKit has it, which can be older than that of CoreGraphics. The usable area is from AppKit too.
    @MainActor
    private static func readDisplays() -> [(display: Display, inAppKit: CGRect)] {
        let main = CGMainDisplayID()
        let mainHeight = CGDisplayBounds(main).height
        return NSScreen.screens.compactMap { screen in
            guard let id = screen.displayID else { return nil }
            let display = Display(
                vendor: CGDisplayVendorNumber(id), product: CGDisplayModelNumber(id), isMain: id == main,
                frame: CGDisplayBounds(id), usable: screen.visibleFrame.fromAppKit(mainDisplayHeight: mainHeight))
            return (display, screen.frame.fromAppKit(mainDisplayHeight: mainHeight))
        }
    }

    /// The nearest application with a Dock icon among the programs that started this one.
    private static func findTerminal() -> NSRunningApplication? {
        var pid = getppid()
        while pid > 1 {
            if let application = NSRunningApplication(processIdentifier: pid), application.activationPolicy == .regular {
                return application
            }
            var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
            var process = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            guard sysctl(&query, UInt32(query.count), &process, &size, nil, 0) == 0, size > 0 else { return nil }
            pid = process.kp_eproc.e_ppid
        }
        return nil
    }
}
