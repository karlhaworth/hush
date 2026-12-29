// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Hush",
    platforms: [.macOS("14.2")],
    targets: [
        // Decisions only: no CoreAudio, Accessibility or AppKit, so all of it is unit tested.
        .target(name: "HushCore"),
        // Thin adapters that talk to macOS and to Teams.
        .target(name: "HushSystem", dependencies: ["HushCore"]),
        .executableTarget(name: "Hush", dependencies: ["HushCore", "HushSystem"]),
        .testTarget(name: "HushCoreTests", dependencies: ["HushCore"]),
        .testTarget(name: "HushSystemTests", dependencies: ["HushSystem"]),
        .testTarget(name: "HushTests", dependencies: ["Hush"]),
    ]
)
