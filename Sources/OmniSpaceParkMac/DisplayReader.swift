import AppKit
import ColorSync
import OmniSpaceParkCore
import Synchronization

/// Reads the displays. It changes nothing.
enum DisplayReader {
    /// Goes on while the Mac sleeps. The other one stands still.
    private static let start = ContinuousClock.now
    private static let awakeStart = SuspendingClock.now
    /// By UUID, because an ID can belong to another display after sleep.
    private static let names = Mutex<[String: String]>([:])
    /// Identifiers that two displays had at the same time.
    private static let shared = Mutex<Set<String>>([])
    /// What macOS announced since the last look. A short change would be missed between two looks.
    private static let announced = Mutex<[DisplayReading]>([])

    static var now: Duration { ContinuousClock.now - start }
    static var awake: Duration { SuspendingClock.now - awakeStart }

    /// Not tied to the main thread, because macOS chooses the thread of a notification.
    static func startListening() {
        _ = (start, awakeStart)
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
            guard let uuid = screen.displayID.map(uuid), names.withLock({ $0[uuid] }) == nil else { continue }
            let name = screen.localizedName
            names.withLock { $0[uuid] = name }
        }
        let earlier = announced.withLock { readings in
            defer { readings = [] }
            return readings
        }
        return earlier + [read()]
    }

    private static func uuid(_ id: CGDirectDisplayID) -> String {
        CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
            ?? "display \(id)"
    }

    private static func read() -> DisplayReading {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        // Also lists mirrored displays.
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else {
            return DisplayReading(time: now, displays: nil)
        }
        let displays = ids.prefix(Int(count)).map { id in
            let uuid = uuid(id)
            let mode = CGDisplayCopyDisplayMode(id)
            let name = names.withLock { $0[uuid] }
            return ConnectedDisplay(
                id: id, key: uuid, name: name ?? "Display \(id)",
                vendor: CGDisplayVendorNumber(id), product: CGDisplayModelNumber(id),
                serial: CGDisplaySerialNumber(id), isMain: CGDisplayIsMain(id) != 0,
                state: ConnectedDisplay.State(
                    frame: CGDisplayBounds(id),
                    pixels: CGSize(width: mode?.pixelWidth ?? 0, height: mode?.pixelHeight ?? 0),
                    refreshRate: mode?.refreshRate ?? 0,
                    isMirror: CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay),
                hasName: name != nil, hasMode: mode != nil)
        }
        // Remembered, because one of them can leave and the other one must keep its key.
        let known = shared.withLock { keys in
            keys.formUnion(displays.sharedKeys)
            return keys
        }
        return DisplayReading(time: now, displays: displays.tellingApart(known))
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
