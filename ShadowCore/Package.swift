// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ShadowCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [
        .library(name: "ShadowCore", targets: ["ShadowCore"]),
    ],
    targets: [
        .target(
            name: "ShadowCore",
            resources: [.process("Resources")]
        ),
        .executableTarget(
            name: "LevelGen",
            dependencies: ["ShadowCore"]
        ),
        .testTarget(
            name: "ShadowCoreTests",
            dependencies: ["ShadowCore"]
        ),
    ]
)
