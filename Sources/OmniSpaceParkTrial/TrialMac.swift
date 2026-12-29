import CoreGraphics
import OmniSpaceParkCore

/// What macOS said when it did not do something.
public struct Refusal: Error, Equatable {
    public let text: String
    public init(_ text: String) { self.text = text }
}

/// Everything that the trial reads and does.
@MainActor
public protocol TrialMac: AnyObject {
    /// The version of macOS.
    var system: String { get }
    /// Whether macOS lets this program control other applications. Asking does not show a dialog.
    var isTrusted: Bool { get }
    var awake: Duration { get }
    /// Handles events meanwhile.
    func wait(_ duration: Duration)
    func say(_ text: String)

    /// Every state of the displays since the last call, oldest first. The last one is from now.
    func readings() -> [DisplayReading]
    /// Gives the number of the new display. macOS lists it a little later, or not at all.
    func add(_ display: TrialDisplay) throws(Refusal) -> UInt32
    func remove(_ display: UInt32)
    /// Chooses the resolution among those that macOS offers for the display.
    func chooseResolution(of wanted: TrialDisplay, for display: UInt32) throws(Refusal)
    /// Changes every position in one step. macOS can choose another place, so the result must be read back.
    func setOrigins(_ origins: [UInt32: CGPoint]) throws(Refusal)

    /// False if the test application was not built or could not be started.
    func openTestWindow(at frame: CGRect) -> Bool
    var testApp: TestAppStatus? { get }
    func closeTestApp()
    /// Where macOS shows the window. Nil if it does not list it.
    func frame(of window: Int) -> CGRect?
    func moveTestWindow(_ window: Int, to origin: CGPoint) throws(Refusal)
}
