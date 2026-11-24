// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CoreText",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "CoreText", targets: ["CoreText"]),
    ],
    dependencies: [
        .package(path: "../CoreGraphics"),
    ],
    targets: [
        .target(
            name: "CoreText",
            dependencies: [
                .product(name: "CoreGraphics", package: "CoreGraphics"),
            ]
        ),
        .testTarget(
            name: "CoreTextTests",
            dependencies: ["CoreText"]
        ),
    ]
)
