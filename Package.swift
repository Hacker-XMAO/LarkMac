// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LarkMac",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "LarkMac"),
        .testTarget(name: "LarkMacTests", dependencies: ["LarkMac"]),
    ]
)
