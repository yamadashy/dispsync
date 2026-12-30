// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "dispsync",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic only, so it can be tested without a display.
        .target(name: "NitsCore"),
        // Reads and writes the real displays.
        .target(name: "DisplayAccess", dependencies: ["NitsCore"]),
        .executableTarget(name: "dispsync", dependencies: ["NitsCore", "DisplayAccess"]),
        .executableTarget(name: "DispsyncApp", dependencies: ["NitsCore", "DisplayAccess"]),
        .testTarget(name: "NitsCoreTests", dependencies: ["NitsCore"]),
    ]
)
