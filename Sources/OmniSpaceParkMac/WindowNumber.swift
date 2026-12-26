import ApplicationServices
import OmniSpaceParkCore

private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

/// Private, because there is no public equivalent. Looked up when the program runs, so that
/// it still starts on a macOS version without it.
private let getWindow: GetWindow? = {
    let everywhere = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
    guard let function = dlsym(everywhere, "_AXUIElementGetWindow") else { return nil }
    return unsafeBitCast(function, to: GetWindow.self)
}()

var canNumberAccessibilityWindows: Bool { getWindow != nil }

/// The application answers this, within the time that was set for the element. Nil if there is no number.
func windowNumber(of element: AXUIElement) throws(NoAnswer) -> Int? {
    var number: CGWindowID = 0
    guard let getWindow else { return nil }
    let result = getWindow(element, &number)
    return try windowNumber(number, result)
}

/// From the answer of macOS.
func windowNumber(_ number: CGWindowID, _ result: AXError) throws(NoAnswer) -> Int? {
    try RunningMac.confirmAnswer(result)
    return result == .success && number != 0 ? Int(number) : nil
}
