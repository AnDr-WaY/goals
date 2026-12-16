// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "WidgetViews",
    defaultLocalization: "ru",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "WidgetViews", targets: ["WidgetViews"])
    ],
    dependencies: [
        .package(path: "../GoalsCore")
    ],
    targets: [
        .target(
            name: "WidgetViews",
            dependencies: ["GoalsCore"],
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "WidgetViewsTests",
            dependencies: ["WidgetViews", "GoalsCore"]
        )
    ],
    swiftLanguageVersions: [.v5]
)