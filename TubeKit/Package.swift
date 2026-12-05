// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TubeKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "TubeKit", targets: ["TubeKit"]),
        .library(name: "MonsterKit", targets: ["MonsterKit"]),
    ],
    targets: [
        .target(name: "TubeKit"),
        .testTarget(name: "TubeKitTests", dependencies: ["TubeKit"]),
        // Hand-drawn tiles of solid shapes: the MonsterTiles app's model.
        .target(name: "MonsterKit", dependencies: ["TubeKit"]),
        .testTarget(name: "MonsterKitTests", dependencies: ["MonsterKit"]),
    ]
)
