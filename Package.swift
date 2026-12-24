// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "omnipark",
    platforms: [.macOS("27.0")],
    targets: [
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
