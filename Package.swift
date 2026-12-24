// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "omnipark",
    platforms: [.macOS("27.0")],
    products: [
        .executable(name: "gather-windows", targets: ["gather-windows"]),
        .executable(name: "parktest", targets: ["parktest"]),
    ],
    targets: [
        .target(name: "OmniparkCore"),
        // Only parktest links this, so gather-windows has no code that can create a display.
        .target(name: "CVirtualDisplay"),
        .executableTarget(name: "gather-windows", dependencies: ["OmniparkCore"]),
        .executableTarget(name: "parktest", dependencies: ["OmniparkCore", "CVirtualDisplay"]),
        .testTarget(name: "OmniparkCoreTests", dependencies: ["OmniparkCore"]),
    ]
)
