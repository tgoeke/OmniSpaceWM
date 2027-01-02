import CoreGraphics
import Dispatch
import Foundation
import OmniSpaceParkSettings
import Synchronization

public struct Application: Hashable, Sendable {
    public var pid: Int32
    public var name: String
    public var bundleID: String?
    public var isHidden: Bool
    /// Has no Dock icon, such as a menu bar application.
    public var isBackground: Bool

    public init(pid: Int32, name: String, bundleID: String?, isHidden: Bool, isBackground: Bool) {
        self.pid = pid
        self.name = name
        self.bundleID = bundleID
        self.isHidden = isHidden
        self.isBackground = isBackground
    }

    /// Whether it can be added to the list of the permission.
    var canBeAllowed: Bool { bundleID != nil }
}

extension [Application] {
    /// Those that run, each once.
    var windowManagers: [WindowManager] {
        WindowManager.allCases.filter { manager in
            contains { $0.bundleID.map(manager.bundleIDs.contains) == true }
        }
    }

    /// With the names that System Settings shows, as far as they are known. Each belongs to a process number.
    func named(_ names: [Int32: String]) -> [Application] {
        map { application in
            var application = application
            application.name = names[application.pid] ?? application.name
            return application
        }
    }
}

/// A window that its application reports through Accessibility.
public struct AppWindow: Equatable, Sendable {
    public enum Kind: Sendable {
        case ordinary, minimized, fullscreen
        /// A dialog, a panel or a helper window.
        case other

        /// macOS can call an ordinary window a dialog while it is minimized or its application is hidden.
        public init(subrole: String?, isMinimized: Bool, isFullscreen: Bool, inHiddenApplication: Bool) {
            let isWindow = subrole == "AXStandardWindow" || inHiddenApplication && subrole == "AXDialog"
            self = if isMinimized { .minimized }
                else if !isWindow { .other }
                else if isFullscreen { .fullscreen }
                else { .ordinary }
        }
    }

    public var id: Int
    public var kind: Kind
    public var frame: CGRect
    /// Its number in the CoreGraphics list. Nil if it is not known.
    public var number: Int?

    public init(id: Int, kind: Kind, frame: CGRect, number: Int? = nil) {
        self.id = id
        self.kind = kind
        self.frame = frame
        self.number = number
    }
}

/// An entry in the CoreGraphics list of on-screen windows, front to back.
public struct ListedWindow: Equatable, Sendable {
    public var number: Int
    public var pid: Int32
    public var layer: Int
    public var alpha: Double
    public var frame: CGRect

    public init(number: Int, pid: Int32, layer: Int, alpha: Double, frame: CGRect) {
        self.number = number
        self.pid = pid
        self.layer = layer
        self.alpha = alpha
        self.frame = frame
    }
}

/// An entry that CoreGraphics has, also if it does not list it as on the screen.
public struct KnownWindow: Equatable, Sendable {
    public var window: ListedWindow
    /// Whether it is open on a Space in view. False for a tab behind another one, and for a window that was
    /// closed, never shown or is on another Space. Nil if macOS refused to say, as it can for a window that has
    /// just closed.
    public var isOpenHere: Bool?

    public init(window: ListedWindow, isOpenHere: Bool?) {
        self.window = window
        self.isOpenHere = isOpenHere
    }
}

/// The application did not answer in time, or refused to.
public struct NoAnswer: Error {
    /// macOS did not let this program ask. Somebody can allow a terminal to control only some applications.
    public let isForbidden: Bool

    public init(isForbidden: Bool = false) { self.isForbidden = isForbidden }
}

/// What can be read. `--dry-run` gets nothing else, so it cannot move a window.
public protocol MacReader: Sendable {
    /// Whether the terminal may control at least one application.
    var isTrusted: Bool { get }
    /// Whether the terminal can be allowed to control only some applications, from macOS 27.3.
    var canNameApplications: Bool { get }
    /// Whether macOS says that the terminal may control this application. Shows no dialog. Nil if macOS cannot say.
    func mayControl(_ application: Application) -> Bool?
    /// The application that needs the permission, with its name in System Settings. Nil if it was not found.
    var terminalName: String? { get }
    /// Can differ from the name in the menu bar: iTerm2 is "iTerm" there. Reads the disk, so it can take long.
    func nameInSettings(of application: Application) -> String?
    var displays: [Display] { get }
    var applications: [Application] { get }

    func isRunning(_ application: Application) -> Bool
    /// Also one that was opened after `applications` was read. Nil for a background program, which has no windows.
    func application(_ pid: Int32) -> Application?
    /// Asks again, because `applications` was read at the start.
    func isHidden(_ application: Application) throws(NoAnswer) -> Bool
    /// Front to back. `found` gets each one as soon as it is read, so that a slow application does not lose all of them. `goesOn` is
    /// asked before each window. If it is false, nothing more is asked, and that counts as no answer.
    func readWindows(of application: Application, while goesOn: () -> Bool, found: (AppWindow) -> Void) throws(NoAnswer)
    /// Reads the window again. Nil if it has closed.
    func look(at window: Int, inHiddenApplication: Bool) throws(NoAnswer) -> AppWindow?
    /// The number of a window in the CoreGraphics list. Nil if it is not known. The application is asked, so
    /// this can take as long as any other request. Throws only if the terminal may not control the application.
    func number(of window: Int) throws(NoAnswer) -> Int?
    /// Those on the screen, front to back. Nil if macOS gives no list.
    func onScreenWindows() -> WindowSnapshot<ListedWindow>?
    /// Those on the screen and all others, also a window that is wholly outside every display. Nil if macOS does not say.
    func allWindows() -> WindowSnapshot<KnownWindow>?
    /// For when no places are needed. Nil if macOS does not say.
    func isMissionControlOpen() -> Bool?
    /// The same, with the windows on the screen in the same list. For the start, before any application is read.
    func windowsAtTheStart() -> WindowSnapshot<ListedWindow>?
    /// The same, with the place of one window in the same list, by its number there. Nil if it is not on the screen.
    func isMissionControlOpen(besides window: Int) -> (isOpen: Bool?, place: CGRect?)
    /// Whether a display was connected, disconnected or moved since `displays` was read, or meanwhile.
    func displaysHaveChanged() -> Bool
    /// Opens the list of the permission in System Settings, and changes nothing there. False if macOS did not open it.
    func openPermissionList() -> Bool
}

/// A window that refuses a request causes no error. Reading its frame shows what happened.
public protocol Mac: MacReader {
    /// Nil if the window has closed.
    func frame(of window: Int) throws(NoAnswer) -> CGRect?
    func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer)
    func setSize(_ size: CGSize, of window: Int) throws(NoAnswer)
}

/// Remembers for the whole run that the displays changed, even if they are back as they were a moment later.
final class DisplayChanges: Sendable {
    private let mac: any MacReader
    private let seen = Mutex(false)
    private let end = DispatchSemaphore(value: 0)

    init(_ mac: any MacReader) { self.mac = mac }

    func wereSeen() -> Bool {
        if seen.withLock({ $0 }) { return true }
        // Outside the lock, so that a late answer holds up nobody else.
        let haveChanged = mac.displaysHaveChanged()
        return seen.withLock {
            $0 = $0 || haveChanged
            return $0
        }
    }

    /// Looks by itself until `stop()`, because a display can go and come back between two steps of the run, and macOS does not
    /// always announce that.
    func watch(every pause: Duration) {
        Thread.detachNewThread { [self] in
            while !wereSeen(), end.wait(timeout: .now() + pause.inSeconds) == .timedOut {}
        }
    }

    func stop() { end.signal() }
}
