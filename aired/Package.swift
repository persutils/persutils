// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Aired",
    platforms: [.macOS("27.0")],
    targets: [
        .executableTarget(name: "Aired"),
        .testTarget(name: "AiredTests", dependencies: ["Aired"]),
    ],
    swiftLanguageModes: [.v6]
)
