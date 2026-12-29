import AppKit

final class TestWindow: NSWindow {
    var staysWherePut = false
    var mayTakeFocus = false
    /// Added to the position that the window reports to other programs, to the right and down. macOS lists the real one.
    var reportOffset = CGVector.zero

    override var canBecomeKey: Bool { mayTakeFocus }

    override func accessibilityFrame() -> NSRect {
        // AppKit measures up.
        super.accessibilityFrame().offsetBy(dx: reportOffset.dx, dy: -reportOffset.dy)
    }

    /// AppKit calls this to push a window back on screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        staysWherePut ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }
}
