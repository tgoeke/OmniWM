import CoreGraphics
import OmniSpaceParkSettings

/// How long ago somebody last clicked or pressed a key. Only the time is read, never which key it was. Without
/// moves of the pointer alone, because those change no display.
@Sendable public func timeSinceLastInput() -> Duration? {
    let types = [CGEventType.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .otherMouseDown, .keyDown]
    let ago = types.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min()
    return ago.map { Duration(inSeconds: $0) }
}
