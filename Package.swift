// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MacMonitor",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "MacMonitor"),
        .testTarget(name: "MacMonitorTests", dependencies: ["MacMonitor"])
    ]
)
