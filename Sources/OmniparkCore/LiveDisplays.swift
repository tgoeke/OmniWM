import AppKit

/// Reads the displays. Nothing here changes one.
@MainActor
public struct LiveDisplays {
    public struct Display {
        public let id: CGDirectDisplayID
        public let state: DisplayState
        /// The area without the menu bar and Dock.
        public let usable: CGRect
        /// Made by software, such as a BetterDisplay virtual screen. False if it mirrors, because then a real display shows it.
        public let isVirtual: Bool
    }

    public let physical: [Display]
    /// The parking display, even if macOS left it offline or mirrored.
    public let parkingID: CGDirectDisplayID?
    /// nil unless the parking display is active, as its own part of the desktop.
    public let parking: CGRect?
    public let parkingScale: CGFloat?

    public var states: [DisplayState] { physical.map(\.state) }
    public var bounds: [CGRect] { physical.map(\.state.bounds) }
    public var usable: [CGRect] { physical.map(\.usable) }

    /// Where to put windows that have no reachable place. nil if no display is active.
    public var destination: CGRect? {
        GatherRules.destination(physical: bounds, virtual: Set(physical.indices.filter { physical[$0].isVirtual })).map { usable[$0] }
    }

    public static func current() -> LiveDisplays {
        let screens = Dictionary(NSScreen.screens.compactMap { screen in
            (screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber).map { ($0.uint32Value, screen) }
        }, uniquingKeysWith: { a, _ in a })
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let active = list(CGGetActiveDisplayList)
        let physical = active.filter { !isParking($0) && CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }.map { id in
            let mode = CGDisplayCopyDisplayMode(id)
            let uuid = CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
            let bounds = CGDisplayBounds(id), screen = screens[id]
            return Display(
                id: id,
                state: DisplayState(uuid: uuid ?? "display-\(id)", name: screen?.localizedName ?? "Display \(id)", bounds: bounds,
                                    pixelWidth: mode?.pixelWidth ?? 0, pixelHeight: mode?.pixelHeight ?? 0,
                                    refreshRate: mode?.refreshRate ?? 0, mode: mode?.ioDisplayModeID ?? 0, rotation: CGDisplayRotation(id)),
                // AppKit can lag behind while displays change. Its Dock and menu bar only count if it agrees on the frame.
                usable: screen.flatMap {
                    Geometry.isClose(Geometry.flip($0.frame, mainDisplayHeight: mainHeight), bounds)
                        ? Geometry.flip($0.visibleFrame, mainDisplayHeight: mainHeight) : nil
                } ?? bounds,
                isVirtual: isVirtualDevice(id) && CGDisplayIsInMirrorSet(id) == 0
            )
        }
        let parkingID = list(CGGetOnlineDisplayList).first(where: isParking)
        let live = parkingID.flatMap { active.contains($0) && CGDisplayIsInMirrorSet($0) == 0 ? $0 : nil }
        return LiveDisplays(physical: physical, parkingID: parkingID, parking: live.map(CGDisplayBounds),
                            parkingScale: live.flatMap { screens[$0]?.backingScaleFactor })
    }

    public static var isAsleep: Bool { CGDisplayIsAsleep(CGMainDisplayID()) != 0 }

    private static func isParking(_ id: CGDirectDisplayID) -> Bool {
        ParkingIdentity.matches(vendor: CGDisplayVendorNumber(id), product: CGDisplayModelNumber(id))
    }

    private typealias GetInfo = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?

    /// Private, but there is no public way to tell. Looked up by name: if it is missing, every display counts as real.
    private static let getInfo: GetInfo? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDisplay_DisplayCreateInfoDictionary")
        .map { unsafeBitCast($0, to: GetInfo.self) }

    private static func isVirtualDevice(_ id: CGDirectDisplayID) -> Bool {
        let info = getInfo?(id)?.takeRetainedValue() as? [String: Any]
        return (info?["kCGDisplayIsVirtualDevice"] as? NSNumber)?.boolValue ?? false
    }

    private static func list(_ get: (UInt32, UnsafeMutablePointer<CGDirectDisplayID>?, UnsafeMutablePointer<UInt32>?) -> CGError)
        -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        return get(32, &ids, &count) == .success ? Array(ids.prefix(Int(count))) : []
    }
}
