// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Features",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "Features", targets: ["Features"])
    ],
    dependencies: [
        .package(path: "../DesignSystem"),
        .package(path: "../WidgetShared")
    ],
    targets: [
        .target(name: "Features", dependencies: ["DesignSystem", "WidgetShared"], resources: [.copy("Resources/Emoji3D"), .copy("Resources/EMOJI-LICENSE.txt"), .copy("Resources/Sounds")])
    ]
)
