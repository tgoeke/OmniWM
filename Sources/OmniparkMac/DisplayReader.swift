import AppKit
import ColorSync
import OmniparkCore
import Synchronization

/// Reads the displays. It changes nothing.
enum DisplayReader {
    private static let start = ContinuousClock.now
    private static let names = Mutex<[CGDirectDisplayID: String]>([:])
    /// What macOS announced since the last look. A short change would be missed between two looks.
    private static let announced = Mutex<[DisplayReading]>([])

    static var now: Duration { ContinuousClock.now - start }

    /// Not tied to the main thread, because macOS chooses the thread of a notification.
    static func startListening() {
        _ = start
        CGDisplayRegisterReconfigurationCallback(
            { _, flags, _ in
                guard !flags.contains(.beginConfigurationFlag) else { return }
                let reading = DisplayReader.read()
                DisplayReader.announced.withLock { $0.append(reading) }
            }, nil)
    }

    @MainActor
    static func readings() -> [DisplayReading] {
        for screen in NSScreen.screens {
            guard let id = screen.displayID, names.withLock({ $0[id] }) == nil else { continue }
            let name = screen.localizedName
            names.withLock { $0[id] = name }
        }
        let earlier = announced.withLock { readings in
            defer { readings = [] }
            return readings
        }
        return earlier + [read()]
    }

    private static func read() -> DisplayReading {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        // Also lists mirrored displays.
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else {
            return DisplayReading(time: now, displays: nil)
        }
        var keys: [String: Int] = [:]
        let displays = ids.prefix(Int(count)).map { id in
            var key = CGDisplayCreateUUIDFromDisplayID(id).map {
                CFUUIDCreateString(nil, $0.takeRetainedValue()) as String
            } ?? "display \(id)"
            // Two displays of the same model can look the same to macOS.
            keys[key, default: 0] += 1
            if let copies = keys[key], copies > 1 { key += " \(copies)" }
            let mode = CGDisplayCopyDisplayMode(id)
            let name = names.withLock { $0[id] }
            return ConnectedDisplay(
                id: id, key: key, name: name ?? "Display \(id)",
                vendor: CGDisplayVendorNumber(id), product: CGDisplayModelNumber(id),
                serial: CGDisplaySerialNumber(id), isMain: CGDisplayIsMain(id) != 0,
                state: ConnectedDisplay.State(
                    frame: CGDisplayBounds(id),
                    pixels: CGSize(width: mode?.pixelWidth ?? 0, height: mode?.pixelHeight ?? 0),
                    refreshRate: mode?.refreshRate ?? 0,
                    isMirror: CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay),
                hasName: name != nil, hasMode: mode != nil)
        }
        return DisplayReading(time: now, displays: displays)
    }

    @MainActor
    static func usableArea(of display: CGDirectDisplayID) -> CGRect? {
        NSScreen.screens.first { $0.displayID == display }?.visibleFrame
            .fromAppKit(mainDisplayHeight: CGDisplayBounds(CGMainDisplayID()).height)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
