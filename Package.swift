// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GitBar",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "GitBar", targets: ["GitBar"])],
    targets: [
        .target(name: "GitBarCore"),
        .executableTarget(name: "GitBar", dependencies: ["GitBarCore"]),
        .testTarget(name: "GitBarCoreTests", dependencies: ["GitBarCore"]),
        .testTarget(name: "GitBarTests", dependencies: ["GitBar"])
    ]
)
