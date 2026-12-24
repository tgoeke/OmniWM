// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "omnirec",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "omnirec", targets: ["omnirec"])],
    targets: [
        .target(name: "OmnirecCore"),
        .executableTarget(name: "omnirec", dependencies: ["OmnirecCore"]),
        .testTarget(name: "OmnirecCoreTests", dependencies: ["OmnirecCore"], resources: [.copy("Fixtures")]),
    ]
)
