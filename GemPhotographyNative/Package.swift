// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GemPhotographyNativeCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GemPhotographyNativeCore", targets: ["GemPhotographyNativeCore"])
    ],
    targets: [
        .target(
            name: "GemPhotographyNativeCore",
            path: "Core"
        ),
        .testTarget(
            name: "GemPhotographyNativeCoreTests",
            dependencies: ["GemPhotographyNativeCore"],
            path: "Tests"
        )
    ]
)
