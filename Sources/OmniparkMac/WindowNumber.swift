import ApplicationServices

private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

/// Private, because there is no public equivalent. Looked up when the program runs, so that
/// it still starts on a macOS version without it.
private let getWindow: GetWindow? = {
    let everywhere = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
    guard let function = dlsym(everywhere, "_AXUIElementGetWindow") else { return nil }
    return unsafeBitCast(function, to: GetWindow.self)
}()

var canNumberAccessibilityWindows: Bool { getWindow != nil }

/// The application answers this, within the time that was set for the element.
func windowNumber(of element: AXUIElement) -> Int? {
    var number: CGWindowID = 0
    guard let getWindow, getWindow(element, &number) == .success, number != 0 else { return nil }
    return Int(number)
}
