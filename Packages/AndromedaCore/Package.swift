// swift-tools-version: 5.7
import PackageDescription

let package = Package(
    name: "AndromedaCore",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
    ],
    products: [
        // Explicitly static so Xcode never embeds AndromedaCore.framework into the app.
        .library(name: "AndromedaCore", type: .static, targets: ["AndromedaCore"]),
    ],
    targets: [
        .target(
            name: "AndromedaCore",
            path: "Sources/AndromedaCore"
        ),
        .testTarget(
            name: "AndromedaCoreTests",
            dependencies: ["AndromedaCore"],
            path: "Tests/AndromedaCoreTests"
        ),
    ]
)
