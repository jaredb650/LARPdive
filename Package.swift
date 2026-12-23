// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "MekaMode", platforms: [.macOS("26.0")],
    targets: [
        .target(name: "MekaCore"),
        .executableTarget(name: "MekaMode", dependencies: ["MekaCore"]),
        .testTarget(name: "MekaCoreTests", dependencies: ["MekaCore"]),
    ])
