// swift-tools-version: 6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v5),
    .defaultIsolation(MainActor.self),
]

let package = Package(
    name: "GlassDock",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "GlassDock", targets: ["GlassDock"]),
        // 統合アプリ（Shoji）から本体機能だけを組み込むためのライブラリ
        .library(name: "GlassDockKit", targets: ["GlassDockKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0"),
    ],
    targets: [
        .target(
            name: "GlassDockKit",
            path: "Sources/GlassDock",
            swiftSettings: swiftSettings,
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ApplicationServices"),
            ]
        ),
        .executableTarget(
            name: "GlassDock",
            dependencies: [
                "GlassDockKit",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources/GlassDockApp",
            swiftSettings: swiftSettings,
            linkerSettings: [
                // .app に同梱した Sparkle.framework を見つけるため
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .testTarget(name: "GlassDockTests", dependencies: ["GlassDockKit"], swiftSettings: swiftSettings),
    ]
)
