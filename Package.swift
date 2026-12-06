// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WinCoreText",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "WinCoreText", targets: ["WinCoreText"]),
    ],
    dependencies: [
        .package(path: "../CoreGraphics"),
    ],
    targets: [
        .target(
            name: "WinCoreText",
            dependencies: [
                .product(name: "WinCoreGraphics", package: "CoreGraphics"),
            ],
            swiftSettings: [
                .define("STANDALONE")
            ]
        ),
        .testTarget(
            name: "WinCoreTextTests",
            dependencies: ["WinCoreText"],
            swiftSettings: [
                .define("STANDALONE")
            ]
        ),
    ]
)
