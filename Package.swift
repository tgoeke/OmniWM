// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "omnipark",
    platforms: [.macOS("27.0")],
    targets: [
        // Decisions only. It makes no macOS calls.
        .target(name: "OmniparkCore", dependencies: ["TestAppCore"], swiftSettings: strict),
        // The only code that touches the private macOS display classes.
        .target(name: "CVirtualDisplay", cSettings: [.treatAllWarnings(as: .error)]),
        .target(
            name: "OmniparkMac", dependencies: ["CVirtualDisplay", "OmniparkCore", "TestAppCore"],
            swiftSettings: strict),
        .executableTarget(
            name: "gather-windows", dependencies: ["OmniparkCore", "OmniparkMac"], swiftSettings: strict),
        .executableTarget(
            name: "parktest", dependencies: ["OmniparkCore", "OmniparkMac"], swiftSettings: strict),
        .testTarget(
            name: "OmniparkMacTests", dependencies: ["CVirtualDisplay", "OmniparkCore", "OmniparkMac", "TestAppCore"],
            swiftSettings: strict),
        .testTarget(
            name: "OmniparkCoreTests", dependencies: ["OmniparkCore", "TestAppCore"], swiftSettings: strict),
        // Judges the results of gather-windows, so it must not use OmniparkCore.
        .target(name: "CheckCore", dependencies: ["TestAppCore"], swiftSettings: strict),
        .executableTarget(
            name: "omnipark-check", dependencies: ["CheckCore", "TestAppCore"], swiftSettings: strict),
        .testTarget(
            name: "CheckCoreTests", dependencies: ["CheckCore", "OmniparkCore", "TestAppCore"],
            swiftSettings: strict),
        .testTarget(name: "OmniparkCheckTests", dependencies: ["omnipark-check"], swiftSettings: strict),
        .target(name: "TestAppCore", swiftSettings: strict),
        .executableTarget(name: "omnipark-testapp", dependencies: ["TestAppCore"], swiftSettings: strict),
        // A program without a window, so that closing can be tested with real processes.
        .executableTarget(
            name: "WatchdogProbe", dependencies: ["TestAppCore"],
            path: "Tests/WatchdogProbe", swiftSettings: strict),
        .testTarget(
            name: "TestAppCoreTests", dependencies: ["TestAppCore", "WatchdogProbe"],
            swiftSettings: strict),
    ],
    swiftLanguageModes: [.v6]
)
