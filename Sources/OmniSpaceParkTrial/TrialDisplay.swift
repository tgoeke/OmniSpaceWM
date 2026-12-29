import CoreGraphics
import OmniSpaceParkCore

/// A display that the trial adds, as it should be.
public struct TrialDisplay: Equatable, Sendable {
    public static let vendor = ParkingDisplay.vendor
    /// Not that of the parking display.
    public static let product: UInt32 = 0x6F71

    public let name: String
    /// The same each time that it is added, as for a real display that is connected again.
    public let serial: UInt32
    /// In points, measured down from the top left corner of the main display.
    public var frame: CGRect
    public let scale: Double

    /// The desk of the tested configurations. Two of the displays are portrait, and one has no doubled resolution.
    public static let desk = [
        TrialDisplay(name: "PA32QCV", serial: 1, frame: CGRect(x: 0, y: 0, width: 3360, height: 1890), scale: 2),
        TrialDisplay(name: "TYPE-C", serial: 2, frame: CGRect(x: 0, y: -1890, width: 3360, height: 1890), scale: 2),
        TrialDisplay(name: "U32J59x", serial: 3, frame: CGRect(x: -2160, y: -1890, width: 2160, height: 3840), scale: 1),
        TrialDisplay(name: "LG Ultra HD", serial: 4, frame: CGRect(x: 3360, y: -1079, width: 1692, height: 3008), scale: 2),
    ]
    static let left = "U32J59x"
    static let right = "LG Ultra HD"

    /// The display on the left goes to the right, and the other way round, each at its own height.
    static func changingPlaces(_ displays: [TrialDisplay]) -> [TrialDisplay] {
        guard let first = displays.first(where: { $0.name == left })?.frame, let second = displays.first(where: { $0.name == right })?.frame
        else { return displays }
        return displays.map { display in
            var display = display
            if display.name == left { display.frame.origin.x = second.minX }
            if display.name == right { display.frame.origin.x = first.maxX - second.width }
            return display
        }
    }

    func hasSize(of state: ConnectedDisplay.State) -> Bool { state.frame.size == frame.size && state.hasScale(scale) }

    /// Each names what was wanted and what macOS reports. Empty if all is as wanted.
    func differences(from state: ConnectedDisplay.State) -> [String] {
        var found: [String] = []
        if state.frame.origin != frame.origin { found.append("wanted at \(frame.origin.text), is at \(state.frame.origin.text)") }
        if state.frame.size != frame.size { found.append("wanted \(frame.size.text) points, has \(state.frame.size.text)") }
        if !state.hasScale(scale) { found.append("wanted \(scaleText(scale)), has \(scaleText(state.scale))") }
        if state.isMirror { found.append("shows the same as another display") }
        return found
    }
}

extension ConnectedDisplay.State {
    private static let roundingOfScale = 0.01

    fileprivate func hasScale(_ wanted: Double) -> Bool { abs(scale - wanted) < Self.roundingOfScale }

    var text: String { "at \(frame.origin.text), \(frame.size.text) points, \(scaleText(scale))" }
}

extension CGPoint {
    var text: String { "(\(short(x)), \(short(y)))" }
}

extension CGSize {
    public var text: String { "\(short(width)) x \(short(height))" }
}

public func scaleText(_ scale: Double) -> String { "\(short(scale))x" }

/// At most two places after the point, and none for a whole number.
func short(_ value: Double) -> String {
    let rounded = (value * 100).rounded() / 100
    return Int(exactly: rounded).map(String.init) ?? "\(rounded)"
}
