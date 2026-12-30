// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "nits-sync",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic only, so it can be tested without a display.
        .target(name: "NitsCore"),
        .executableTarget(name: "nits-sync", dependencies: ["NitsCore"]),
        .testTarget(name: "NitsCoreTests", dependencies: ["NitsCore"]),
    ]
)
