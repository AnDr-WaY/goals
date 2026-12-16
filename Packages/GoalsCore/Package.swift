// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GoalsCore",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "GoalsCore", targets: ["GoalsCore"])
    ],
    targets: [
        .target(name: "GoalsCore", dependencies: []),
        .testTarget(name: "GoalsCoreTests", dependencies: ["GoalsCore"])
    ],
    swiftLanguageVersions: [.v5]
)
