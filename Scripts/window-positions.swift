// Prints where the windows of one application are, as macOS lists them and as the application reports them. The two are
// normally the same. It only reads, and prints no titles.
// Usage: window-positions NAME-OR-BUNDLE-ID   `make window-positions` builds it in .build.
// Exit status: 0 all agree, 1 a window in view that is not fullscreen has two places, 2 none was found, but it could not run,
// could not read everything, or the application does not report a window in view.
import AppKit
import ApplicationServices

func stop(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(2)
}

guard CommandLine.arguments.count == 2, let name = CommandLine.arguments.last, !name.hasPrefix("-") else {
    stop("Usage: window-positions NAME-OR-BUNDLE-ID")
}
let found = NSWorkspace.shared.runningApplications.filter {
    $0.localizedName?.localizedCaseInsensitiveCompare(name) == .orderedSame || $0.bundleIdentifier == name
}
guard !found.isEmpty else { stop("\(name) is not open. Use the name in its menu bar.") }

/// Private, and only for reading, as in `gather-windows`. Without it, two windows of one application could be mixed up.
typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
guard let function = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else {
    stop("This version of macOS does not say which window is which.")
}
let getWindow = unsafeBitCast(function, to: GetWindow.self)

/// Shows no dialog. The first question to an application could make macOS show one, so none is asked without the permission.
func mayControl(_ application: NSRunningApplication) -> Bool {
    guard AXIsProcessTrusted() else { return false }
    guard let id = application.bundleIdentifier else { return true }
    return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: id] as CFDictionary)
}

func value(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
}

/// Nil if a number is not finite, or so large that no display can be there, or if the size is negative. An application can
/// report any.
func usable(_ frame: CGRect) -> CGRect? {
    guard frame.size.width >= 0, frame.size.height >= 0 else { return nil }
    return [frame.origin.x, frame.origin.y, frame.size.width, frame.size.height].allSatisfy { abs($0) < 1_000_000_000 } ? frame : nil
}

/// Measured from the top left corner of the main display, like the list of macOS.
func frame(of window: AXUIElement) -> CGRect? {
    var frame = CGRect.zero
    guard let position = value(window, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
        let size = value(window, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID(),
        AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin), AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
    else { return nil }
    return usable(frame)
}

func text(_ frame: CGRect?) -> String {
    frame.map { "(\(Int($0.minX.rounded())), \(Int($0.minY.rounded()))), \(Int($0.width.rounded())) x \(Int($0.height.rounded()))" } ?? "not given"
}

var isIncomplete = false
var areAnyApart = false
for application in found {
    let pid = application.processIdentifier
    print("\(application.localizedName ?? name), process \(pid), \(Date().formatted(date: .omitted, time: .standard))")
    var reported: [Int: (frame: CGRect?, state: String)] = [:]
    if mayControl(application) {
        var list: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &list)
        if result != .success, result != .noValue {
            print("  The application did not answer (error \(result.rawValue)).")
            isIncomplete = true
        }
        // Finder also lists the desktop, which is no window.
        for window in list as? [AXUIElement] ?? [] where value(window, kAXRoleAttribute) as? String == kAXWindowRole {
            var number: CGWindowID = 0
            guard getWindow(window, &number) == .success else { isIncomplete = true; continue }
            let state = value(window, kAXMinimizedAttribute) as? Bool == true ? ", minimized"
                : value(window, "AXFullScreen") as? Bool == true ? ", fullscreen" : ""
            reported[Int(number)] = (frame(of: window), state)
        }
    } else {
        print("  The terminal may not control it, so only the positions of macOS are known.")
        isIncomplete = true
    }
    let entries = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    if entries == nil {
        print("  macOS gave no window list.")
        isIncomplete = true
    }
    for entry in entries ?? [] where entry[kCGWindowOwnerPID as String] as? Int32 == pid && entry[kCGWindowLayer as String] as? Int == 0 {
        guard let number = entry[kCGWindowNumber as String] as? Int, let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
            let listed = CGRect(dictionaryRepresentation: bounds).flatMap(usable)
        else {
            print("  macOS gave no position for a window.")
            isIncomplete = true
            continue
        }
        let isInView = entry[kCGWindowIsOnscreen as String] as? Bool == true
        let own = reported.removeValue(forKey: number)
        // Tabs, closed windows and helpers, which nobody sees.
        if own == nil, !isInView { continue }
        print("  Window \(number)\(isInView ? "" : ", not in view")\(own?.state ?? "")")
        print("    macOS:       \(text(listed))")
        guard let own else {
            print("    Application: does not report this window")
            isIncomplete = true
            continue
        }
        print("    Application: \(text(own.frame))")
        guard let place = own.frame else { isIncomplete = true; continue }
        let distance = hypot(place.minX - listed.minX, place.minY - listed.minY)
        if distance > 10, isInView, own.state.isEmpty { areAnyApart = true }
        print("    Difference:  \(Int(distance.rounded())) points")
    }
    for (number, own) in reported.sorted(by: { $0.key < $1.key }) {
        if own.frame == nil { isIncomplete = true }
        print("  Window \(number)\(own.state), not listed by macOS\n    Application: \(text(own.frame))")
    }
}
// A helper window that is not reported must not hide a difference that was found.
exit(areAnyApart ? 1 : isIncomplete ? 2 : 0)
