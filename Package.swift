// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "BBCGameKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BBCController", targets: ["BBCController"]),
        .library(name: "BBCFrame", targets: ["BBCFrame"]),
        .library(name: "BBCGameKit", targets: ["BBCController", "BBCFrame"]),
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
            ]
        ),
        .testTarget(
            name: "BBCGameKitTests",
            dependencies: ["BBCController", "BBCFrame"],
            path: "Tests/BBCGameKitTests"
        ),
    ]
)
