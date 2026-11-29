// swift-tools-version: 6.0
// Inly's on-device runtime. No MLX, no Foundation Models, no outside model code.
import PackageDescription

let package = Package(
    name: "InlySIRuntime",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "InlySIRuntime", targets: ["InlySIRuntime"]),
    ],
    targets: [
        .target(name: "InlySIRuntime"),
        .testTarget(
            name: "InlySIRuntimeTests",
            dependencies: ["InlySIRuntime"]
        ),
    ]
)
