// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GemPhotographyCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "GemPhotographyCore", targets: ["GemPhotographyCore"])
    ],
    targets: [
        .target(
            name: "GemPhotographyCore",
            path: "GemPhotographyCore"
        ),
        .testTarget(
            name: "GemPhotographyCoreTests",
            dependencies: ["GemPhotographyCore"],
            path: "Tests/GemPhotographyCoreTests",
            exclude: ["README.md"]
        )
    ]
)
