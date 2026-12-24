/// The fixed identity of the parking display. Both programs use it, so gather-windows can recognize the display.
/// macOS stores settings per identity, so never vary these values.
public enum ParkingIdentity {
    public static let name = "OmniWM Parking"
    public static let vendor: UInt32 = 0x3E0B
    public static let product: UInt32 = 0x504B
    public static let serial: UInt32 = 1
    /// Size in points. The display has twice as many pixels in each direction.
    public static let width = 1280
    public static let height = 800

    public static func matches(vendor: UInt32, product: UInt32) -> Bool {
        vendor == Self.vendor && product == Self.product
    }
}

public enum OmniWM {
    public static let bundleIDs = ["com.barut.OmniWM", "com.barut.OmniWM.dev"]
}
