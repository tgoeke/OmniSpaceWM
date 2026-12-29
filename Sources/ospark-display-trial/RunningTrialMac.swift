import CVirtualDisplay
import CoreGraphics
import Foundation
import OmniSpaceParkCore
import OmniSpaceParkMac
import OmniSpaceParkSettings
import OmniSpaceParkTrial

/// GitHub's Mac. The displays disappear when this program ends for any reason.
@MainActor
final class RunningTrialMac: TrialMac {
    private let mac: RunningParkingMac
    private var added: [UInt32: CVirtualDisplay] = [:]

    init(_: GitHubsMac, _ settings: Settings) { mac = RunningParkingMac(stop: StopRequest(), settings: settings) }

    var system: String { ProcessInfo.processInfo.operatingSystemVersionString }
    var isTrusted: Bool { mac.isTrusted }
    var awake: Duration { mac.awake }
    func wait(_ duration: Duration) { mac.wait(duration) }
    /// Written at once, so that the log has it even if the next step hangs.
    func say(_ text: String) { sayLast(text, to: STDOUT_FILENO) }

    // MARK: Displays

    func readings() -> [DisplayReading] { mac.readings() }

    func add(_ display: TrialDisplay) throws(Refusal) -> UInt32 {
        var problem: NSString?
        guard let created = CVirtualDisplay(
            name: display.name, vendor: TrialDisplay.vendor, product: TrialDisplay.product, serial: display.serial,
            width: UInt32(display.frame.width), height: UInt32(display.frame.height), scale: UInt32(display.scale), refreshRate: 60,
            problem: &problem)
        else { throw Refusal(problem as String? ?? "macOS gave no reason") }
        added[created.displayID] = created
        return created.displayID
    }

    func remove(_ display: UInt32) { added.removeValue(forKey: display)?.remove() }

    func chooseResolution(of wanted: TrialDisplay, for display: UInt32) throws(Refusal) {
        // Without this option, macOS leaves out the doubled ones.
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode] ?? []
        let mode = modes.first {
            $0.width == Int(wanted.frame.width) && $0.height == Int(wanted.frame.height)
                && $0.pixelWidth == Int(wanted.frame.width * wanted.scale)
        }
        guard let mode else {
            let offered = modes.map { "\(CGSize(width: $0.width, height: $0.height).text) at \(scaleText(Double($0.pixelWidth) / Double(max($0.width, 1))))" }
            throw Refusal("it offers \(offered.isEmpty ? "nothing" : "only " + offered.joined(separator: ", "))")
        }
        try configure { CGConfigureDisplayWithDisplayMode($0, display, mode, nil) }
    }

    func setOrigins(_ origins: [UInt32: CGPoint]) throws(Refusal) {
        try configure { change in
            for (display, origin) in origins {
                let result = CGConfigureDisplayOrigin(change, display, Int32(origin.x), Int32(origin.y))
                guard result == .success else { return result }
            }
            return .success
        }
    }

    /// Lasts only as long as this program runs.
    private func configure(_ steps: (CGDisplayConfigRef?) -> CGError) throws(Refusal) {
        var change: CGDisplayConfigRef?
        var result = CGBeginDisplayConfiguration(&change)
        guard result == .success else { throw Refusal("CGError \(result.rawValue)") }
        result = steps(change)
        guard result == .success else {
            CGCancelDisplayConfiguration(change)
            throw Refusal("CGError \(result.rawValue)")
        }
        result = CGCompleteDisplayConfiguration(change, .forAppOnly)
        guard result == .success else { throw Refusal("CGError \(result.rawValue)") }
    }

    // MARK: The test window

    func openTestWindow(at frame: CGRect) -> Bool {
        let numbers = [frame.minX, frame.minY, frame.width, frame.height].map { "\(Int($0))" }.joined(separator: ",")
        return mac.startTestApp(.windows, ["--frame", numbers])
    }

    var testApp: TestAppStatus? { mac.testApp }
    func closeTestApp() { mac.killTestApp() }
    func frame(of window: Int) -> CGRect? { mac.frame(of: window) }

    func moveTestWindow(_ window: Int, to origin: CGPoint) throws(Refusal) {
        guard let pid = mac.testApp?.pid else { throw Refusal("the test application has ended") }
        let application = Application(pid: pid, name: "Test window", bundleID: nil, isHidden: false, isBackground: false)
        do throws(NoAnswer) {
            if try mac.window(window, of: application) != nil { return try mac.setPosition(origin, of: window) }
        } catch {
            throw Refusal(error.isForbidden ? "it refused the request (kAXErrorAPIDisabled)" : "the application did not answer")
        }
        throw Refusal("the application does not list it")
    }
}
