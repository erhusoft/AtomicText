// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AtomicText",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "AtomicText", targets: ["AtomicText"]),
    ],
    dependencies: [
        .package(path: "../AtomicGraphics"),
    ],
    targets: [
        .target(
            name: "AtomicText",
            dependencies: [
                .product(name: "AtomicGraphics", package: "AtomicGraphics"),
            ],
            swiftSettings: [
                .define("STANDALONE")
            ]
        ),
        .testTarget(
            name: "AtomicTextTests",
            dependencies: ["AtomicText"],
            swiftSettings: [
                .define("STANDALONE")
            ]
        ),
    ]
)
