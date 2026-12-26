// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "omnipark",
    platforms: [.macOS("27.0")],
    targets: [
        // Every wait and timeout, and nothing else, because the check command uses it too.
        .target(name: "OmniparkSettings", swiftSettings: strict),
        .testTarget(name: "OmniparkSettingsTests", dependencies: ["OmniparkSettings"], swiftSettings: strict),
        // Decisions only. It makes no macOS calls.
        .target(name: "OmniparkCore", dependencies: ["OmniparkSettings", "TestAppCore"], swiftSettings: strict),
        // The only code that touches the private macOS display classes.
        .target(name: "CVirtualDisplay", cSettings: [.treatAllWarnings(as: .error)]),
        .target(
            name: "OmniparkMac", dependencies: ["CVirtualDisplay", "OmniparkCore", "OmniparkSettings", "TestAppCore"],
            swiftSettings: strict),
        .executableTarget(
            name: "gather-windows", dependencies: ["OmniparkCore", "OmniparkMac", "OmniparkSettings"],
            swiftSettings: strict, plugins: ["SourceVersion"]),
        // Reads VERSION and the commit before every build, for `gather-windows --version`.
        .plugin(name: "SourceVersion", capability: .buildTool()),
        .executableTarget(
            name: "parktest", dependencies: ["OmniparkCore", "OmniparkMac", "OmniparkSettings"],
            swiftSettings: strict),
        .testTarget(
            name: "OmniparkMacTests",
            dependencies: ["CVirtualDisplay", "LogProbe", "OmniparkCore", "OmniparkMac", "OmniparkSettings", "TestAppCore"],
            swiftSettings: strict),
        // Writes a log about invented windows, so that a test can kill it.
        .executableTarget(
            name: "LogProbe", dependencies: ["OmniparkCore", "OmniparkMac"],
            path: "Tests/LogProbe", swiftSettings: strict),
        .testTarget(
            name: "OmniparkCoreTests", dependencies: ["OmniparkCore", "OmniparkMac", "OmniparkSettings", "TestAppCore"],
            swiftSettings: strict),
        // Judges the results of gather-windows, so it must not use OmniparkCore.
        .target(name: "CheckCore", dependencies: ["OmniparkSettings", "TestAppCore"], swiftSettings: strict),
        .executableTarget(
            name: "omnipark-check", dependencies: ["CheckCore", "OmniparkSettings", "TestAppCore"],
            swiftSettings: strict),
        .testTarget(
            name: "CheckCoreTests", dependencies: ["CheckCore", "OmniparkCore", "OmniparkSettings", "TestAppCore"],
            swiftSettings: strict),
        .testTarget(
            name: "OmniparkCheckTests", dependencies: ["CheckCore", "OmniparkMac", "OmniparkSettings", "omnipark-check"],
            swiftSettings: strict),
        // Says whether tests that need more than a GitHub Mac has must be skipped.
        .target(name: "GitHubRunner", path: "Tests/GitHubRunner", swiftSettings: strict),
        .testTarget(name: "GitHubRunnerTests", dependencies: ["GitHubRunner"], swiftSettings: strict),
        .target(name: "TestAppCore", dependencies: ["OmniparkSettings"], swiftSettings: strict),
        .executableTarget(
            name: "omnipark-testapp", dependencies: ["OmniparkSettings", "TestAppCore"],
            swiftSettings: strict),
        // A program without a window, so that closing can be tested with real processes.
        .executableTarget(
            name: "WatchdogProbe", dependencies: ["TestAppCore"],
            path: "Tests/WatchdogProbe", swiftSettings: strict),
        .testTarget(
            name: "TestAppCoreTests", dependencies: ["OmniparkSettings", "TestAppCore", "WatchdogProbe"],
            swiftSettings: strict),
    ],
    swiftLanguageModes: [.v6]
)
