// swift-tools-version: 6.0
import PackageDescription

// App 和桌面小组件共用：小组件要显示的数据、两边交换数据的地方、计时的实时卡片
let package = Package(
    name: "WidgetShared",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "WidgetShared", targets: ["WidgetShared"])
    ],
    targets: [
        .target(name: "WidgetShared", swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
