// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Multiverse",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "CDockSwipe",
            path: "Sources/CDockSwipe"
        ),
        .executableTarget(
            name: "Multiverse",
            dependencies: ["CDockSwipe"],
            path: "Sources/Multiverse"
        ),
    ]
)
