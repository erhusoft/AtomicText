// swift-tools-version: 6.0
import PackageDescription

// DirectWrite is only on Windows, where it does what CoreText does on the Mac.
#if os(Windows)
let platformTargets: [Target] = [
    .target(name: "CDirectWrite", cxxSettings: [.unsafeFlags(["-O2", "-std=c++17"])], linkerSettings: [.linkedLibrary("dwrite")]),
]
let platformDependencies: [Target.Dependency] = ["CDirectWrite"]
#else
let platformTargets: [Target] = []
let platformDependencies: [Target.Dependency] = []
#endif

let package = Package(
    name: "AtomicText",
    platforms: [.macOS(.v15)],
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
            ] + platformDependencies,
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
    ] + platformTargets
)
