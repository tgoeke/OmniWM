// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "ospark",
    platforms: [.macOS("27.0")],
    targets: [
        // Every wait and timeout, the folders, and the window managers that the tools refuse to run beside. Nothing else,
        // because the check command uses it too.
        .target(name: "OmniSpaceParkSettings", swiftSettings: strict),
        .testTarget(name: "OmniSpaceParkSettingsTests", dependencies: ["OmniSpaceParkSettings"], swiftSettings: strict),
        // Decisions only. It makes no macOS calls.
        .target(name: "OmniSpaceParkCore", dependencies: ["OmniSpaceParkSettings", "TestAppCore"], swiftSettings: strict),
        // The only code that touches the private macOS display classes.
        .target(name: "CVirtualDisplay", cSettings: [.treatAllWarnings(as: .error)]),
        .target(
            name: "OmniSpaceParkMac", dependencies: ["CVirtualDisplay", "OmniSpaceParkCore", "OmniSpaceParkSettings", "TestAppCore"],
            swiftSettings: strict),
        .executableTarget(
            name: "gather-windows", dependencies: ["OmniSpaceParkCore", "OmniSpaceParkMac", "OmniSpaceParkSettings"],
            swiftSettings: strict, plugins: ["SourceVersion"]),
        // Reads VERSION and the commit before every build, for `gather-windows --version`.
        .plugin(name: "SourceVersion", capability: .buildTool()),
        .executableTarget(
            name: "parktest", dependencies: ["OmniSpaceParkCore", "OmniSpaceParkMac", "OmniSpaceParkSettings"],
            swiftSettings: strict),
        .testTarget(
            name: "OmniSpaceParkMacTests",
            dependencies: ["CVirtualDisplay", "LogProbe", "OmniSpaceParkCore", "OmniSpaceParkMac", "OmniSpaceParkSettings", "TestAppCore"],
            swiftSettings: strict),
        // Writes a log about invented windows, so that a test can kill it.
        .executableTarget(
            name: "LogProbe", dependencies: ["OmniSpaceParkCore", "OmniSpaceParkMac"],
            path: "Tests/LogProbe", swiftSettings: strict),
        .testTarget(
            name: "OmniSpaceParkCoreTests", dependencies: ["OmniSpaceParkCore", "OmniSpaceParkMac", "OmniSpaceParkSettings", "TestAppCore"],
            swiftSettings: strict),
        // Judges the results of gather-windows, so it must not use OmniSpaceParkCore.
        .target(name: "CheckCore", dependencies: ["OmniSpaceParkSettings", "TestAppCore"], swiftSettings: strict),
        .executableTarget(
            name: "ospark-check", dependencies: ["CheckCore", "OmniSpaceParkSettings", "TestAppCore"],
            swiftSettings: strict),
        .testTarget(
            name: "CheckCoreTests", dependencies: ["CheckCore", "OmniSpaceParkCore", "OmniSpaceParkSettings", "TestAppCore"],
            swiftSettings: strict),
        .testTarget(
            name: "OmniSpaceParkCheckTests", dependencies: ["CheckCore", "OmniSpaceParkMac", "OmniSpaceParkSettings", "ospark-check"],
            swiftSettings: strict),
        // Says whether tests that need more than a GitHub Mac has must be skipped.
        .target(name: "GitHubRunner", path: "Tests/GitHubRunner", swiftSettings: strict),
        .testTarget(name: "GitHubRunnerTests", dependencies: ["GitHubRunner"], swiftSettings: strict),
        .target(name: "TestAppCore", dependencies: ["OmniSpaceParkSettings"], swiftSettings: strict),
        .executableTarget(
            name: "ospark-testapp", dependencies: ["OmniSpaceParkSettings", "TestAppCore"],
            swiftSettings: strict),
        // A program without a window, so that closing can be tested with real processes.
        .executableTarget(
            name: "WatchdogProbe", dependencies: ["TestAppCore"],
            path: "Tests/WatchdogProbe", swiftSettings: strict),
        .testTarget(
            name: "TestAppCoreTests", dependencies: ["OmniSpaceParkSettings", "TestAppCore", "WatchdogProbe"],
            swiftSettings: strict),
    ],
    swiftLanguageModes: [.v6]
)
