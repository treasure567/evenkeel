// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EvenKeelCore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "EvenKeelCore", path: "Sources/EvenKeelCore"),
        .testTarget(name: "EvenKeelCoreTests", dependencies: ["EvenKeelCore"], path: "Tests/EvenKeelCoreTests"),
    ],
    swiftLanguageModes: [.v5]
)
