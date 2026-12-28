// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "MacPowerMonitor",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "PowerMonitorCore",
            targets: ["PowerMonitorCore"]
        ),
        .executable(
            name: "MacPowerMonitor",
            targets: ["MacPowerMonitor"]
        ),
    ],
    targets: [
        .target(
            name: "PowerMonitorCore"
        ),
        .executableTarget(
            name: "MacPowerMonitor",
            dependencies: ["PowerMonitorCore"]
        ),
        .testTarget(
            name: "MacPowerMonitorTests",
            dependencies: ["MacPowerMonitor", "PowerMonitorCore"]
        ),
        .testTarget(
            name: "PowerMonitorCoreTests",
            dependencies: ["PowerMonitorCore"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
