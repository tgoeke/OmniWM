// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "osrec",
    platforms: [.macOS("27.0")],
    products: [.executable(name: "osrec", targets: ["osrec"])],
    targets: [
        .target(name: "OmniSpaceRecCore"),
        .executableTarget(name: "osrec", dependencies: ["OmniSpaceRecCore"]),
        .testTarget(name: "OmniSpaceRecCoreTests", dependencies: ["OmniSpaceRecCore"], resources: [.copy("Fixtures")]),
    ]
)
