// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TsubomiKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "TsubomiKit", targets: ["TsubomiCore", "TsubomiImaging"]),
    ],
    targets: [
        .target(name: "TsubomiCore"),
        .target(name: "TsubomiImaging", dependencies: ["TsubomiCore"], resources: [.copy("Films")]),
        .testTarget(name: "TsubomiCoreTests", dependencies: ["TsubomiCore"]),
        .testTarget(name: "TsubomiImagingTests", dependencies: ["TsubomiImaging"]),
    ]
)
