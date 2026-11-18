// swift-tools-version: 5.9
import PackageDescription

// Snowdrift (working title): weather effects drawn over the macOS desktop.
//
// SnowCore  – pure logic (window tracking, surfaces, snow simulation). No UI, fully unit-tested.
// Snowdrift – the menu-bar app (AppKit + SpriteKit) that renders SnowCore's state.
let package = Package(
    name: "Snowdrift",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Snowdrift", targets: ["Snowdrift"]),
        .library(name: "SnowCore", targets: ["SnowCore"]),
    ],
    targets: [
        .target(name: "SnowCore"),
        .executableTarget(name: "Snowdrift", dependencies: ["SnowCore"]),
        .testTarget(name: "SnowCoreTests", dependencies: ["SnowCore"]),
    ]
)
