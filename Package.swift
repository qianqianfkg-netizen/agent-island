// swift-tools-version: 5.9
import PackageDescription

let package = Package(name: "AgentIsland", platforms: [.macOS(.v14)], targets: [
    .target(name: "Shared"),
    .executableTarget(name: "NotchIsland", dependencies: ["Shared"], path: "Sources/App"),
    .executableTarget(name: "notch-island-hook", dependencies: ["Shared"], path: "Sources/Hook")
])
