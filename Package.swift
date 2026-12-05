// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "L-Pulse",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "L-Pulse", targets: ["LPulse"])],
    targets: [
        .executableTarget(name: "LPulse", dependencies: ["TrafficWindow", "CPU", "Memory", "Cleaning", "Fan"], path: "Sources/App"),
        .target(name: "TrafficWindow", dependencies: ["ProcessKit", "PanelUI"], path: "Sources/TrafficWindow"),
        .target(name: "ProcessKit", path: "Sources/ProcessKit"),
        .target(name: "PanelUI", path: "Sources/PanelUI"),
        .target(name: "CPU", dependencies: ["ProcessKit", "PanelUI"], path: "Sources/CPU"),
        .target(name: "Memory", dependencies: ["ProcessKit", "PanelUI"], path: "Sources/Memory"),
        .target(name: "Cleaning", path: "Sources/Cleaning"),
        .target(name: "Fan", dependencies: ["PanelUI"], path: "Sources/Fan"),
        .testTarget(
            name: "LPulseTests",
            dependencies: ["TrafficWindow", "CPU", "Memory", "Fan"],
            path: "Tests/LPulseTests"
        )
    ]
)
