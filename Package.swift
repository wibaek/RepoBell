// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RepoBell",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "RepoBell",
            path: "RepoBell",
            exclude: ["App/RepoBellApp.swift", "Assets.xcassets", "Views"]
        ),
        .testTarget(
            name: "RepoBellTests",
            dependencies: ["RepoBell"],
            path: "RepoBellTests"
        ),
    ]
)
