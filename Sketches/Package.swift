// swift-tools-version: 6.2
import PackageDescription

// Directions tried before there's an app to try them in.
let package = Package(
    name: "Sketches",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "Window", path: "Window", swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
