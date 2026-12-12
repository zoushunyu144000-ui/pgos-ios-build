// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Features",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "Features", targets: ["Features"])
    ],
    dependencies: [
        .package(path: "../DesignSystem")
    ],
    targets: [
        .target(name: "Features", dependencies: ["DesignSystem"], resources: [.copy("Resources/Emoji3D"), .copy("Resources/EMOJI-LICENSE.txt"), .copy("Resources/Sounds")])
    ]
)
