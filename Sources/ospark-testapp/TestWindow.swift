import AppKit

final class TestWindow: NSWindow {
    var staysWherePut = false
    var mayTakeFocus = false

    override var canBecomeKey: Bool { mayTakeFocus }

    /// AppKit calls this to push a window back on screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        staysWherePut ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }
}
