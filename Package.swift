// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "BBCGameKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BBCController", targets: ["BBCController"]),
        .library(name: "BBCFrame", targets: ["BBCFrame"]),
        .library(name: "BBCHighScores", targets: ["BBCHighScores"]),
        .library(name: "BBCIconMask", targets: ["BBCIconMask"]),
        .library(name: "BBCAppShell", targets: ["BBCAppShell"]),
        .library(name: "BBCGameKit", targets: ["BBCController", "BBCFrame", "BBCHighScores", "BBCIconMask", "BBCAppShell"]),
    ],
    targets: [
        .target(
            name: "BBCController",
            path: "Sources/BBCController",
            linkerSettings: [
                .linkedFramework("GameController"),
                .linkedFramework("CoreHaptics"),
            ]
        ),
        .target(
            name: "BBCFrame",
            path: "Sources/BBCFrame",
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreText"),
                .linkedFramework("Accelerate"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalPerformanceShaders"),
            ]
        ),
        .target(
            name: "BBCHighScores",
            path: "Sources/BBCHighScores"
        ),
        .target(
            name: "BBCIconMask",
            path: "Sources/BBCIconMask",
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ImageIO"),
            ]
        ),
        .target(
            name: "BBCAppShell",
            dependencies: ["BBCFrame"],
            path: "Sources/BBCAppShell",
            linkerSettings: [
                .linkedFramework("AppKit"),
            ]
        ),
        .testTarget(
            name: "BBCGameKitTests",
            dependencies: ["BBCController", "BBCFrame", "BBCHighScores", "BBCIconMask", "BBCAppShell"],
            path: "Tests/BBCGameKitTests"
        ),
    ]
)
