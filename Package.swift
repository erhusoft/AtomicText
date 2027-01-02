// swift-tools-version: 6.0
import PackageDescription

// DirectWrite is only on Windows, where it does what CoreText does on the Mac.
#if os(Windows)
let platformTargets: [Target] = [
    .target(name: "CDirectWrite", cxxSettings: [.unsafeFlags(["-O2", "-std=c++17"])], linkerSettings: [.linkedLibrary("dwrite")]),
    // The shaping and the fonts of AtomicCoreText.
    .target(name: "CAtomicCoreText", cxxSettings: [.unsafeFlags(["-O2", "-std=c++17"])], linkerSettings: [.linkedLibrary("dwrite")]),
]
let platformDependencies: [Target.Dependency] = ["CDirectWrite"]
// On Windows AtomicCoreText is CoreText made over DirectWrite; on the Mac it is CoreText itself.
let coreTextDependencies: [Target.Dependency] = [
    "AtomicCoreTextLayout", "CAtomicCoreText",
    .product(name: "AtomicGraphics", package: "AtomicGraphics"),
]
#else
let platformTargets: [Target] = []
let platformDependencies: [Target.Dependency] = []
let coreTextDependencies: [Target.Dependency] = []
#endif

let package = Package(
    name: "AtomicText",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "AtomicText", targets: ["AtomicText"]),
        .library(name: "AtomicCoreText", targets: ["AtomicCoreText"]),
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
        // What a CTLine answers once it is shaped, worked out the same on every system.
        .target(name: "AtomicCoreTextLayout"),
        .target(name: "AtomicCoreText", dependencies: coreTextDependencies),
        .testTarget(
            name: "AtomicTextTests",
            dependencies: ["AtomicText"],
            swiftSettings: [
                .define("STANDALONE")
            ]
        ),
        .testTarget(
            name: "AtomicCoreTextTests",
            dependencies: ["AtomicCoreText", "AtomicCoreTextLayout"]
        ),
    ] + platformTargets
)
