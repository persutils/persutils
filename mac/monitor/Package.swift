// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Monitor",
    platforms: [.macOS("27.0")],
    targets: [
        .executableTarget(name: "Monitor"),
        .testTarget(name: "MonitorTests", dependencies: ["Monitor"]),
    ],
    swiftLanguageModes: [.v6]
)
