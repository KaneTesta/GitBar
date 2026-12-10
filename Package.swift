// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GitBar",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "GitBarCore"),
        .testTarget(name: "GitBarCoreTests", dependencies: ["GitBarCore"])
    ]
)
