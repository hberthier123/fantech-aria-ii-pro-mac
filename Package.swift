// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AriaControl",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "AriaCore"),
        .executableTarget(name: "AriaControl", dependencies: ["AriaCore"]),
        .testTarget(name: "AriaCoreTests", dependencies: ["AriaCore"])
    ]
)
