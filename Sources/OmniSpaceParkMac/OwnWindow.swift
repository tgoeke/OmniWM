import AppKit

/// A window of `parktest own`. It has no close button and takes no focus.
final class OwnWindow: NSWindow {
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320), styleMask: [.titled, .resizable],
            backing: .buffered, defer: false)
        title = "parktest: test window"
        isRestorable = false
        isReleasedWhenClosed = false
        tabbingMode = .disallowed
        animationBehavior = .none
        collectionBehavior = .fullScreenNone
        let label = NSTextField(wrappingLabelWithString: "This is a test window of parktest.\nIt closes by itself.")
        label.alignment = .center
        label.frame = (contentView?.bounds ?? .zero).insetBy(dx: 8, dy: 8)
        label.autoresizingMask = [.width, .height]
        contentView?.addSubview(label)
    }

    override var canBecomeKey: Bool { false }

    /// AppKit calls this to push a window back on screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
