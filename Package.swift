// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SystemMonitor",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "SystemMonitor"),
        .testTarget(name: "SystemMonitorTests", dependencies: ["SystemMonitor"])
    ]
)
