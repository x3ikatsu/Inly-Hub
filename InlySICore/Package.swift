// swift-tools-version:6.0
// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// InlySICore: the one on-device core every Inly SI feature reads from and writes to.
// Pure Foundation, no network, no third-party dependencies. Linked by Inly Admin only for now.

import PackageDescription

let package = Package(
    name: "InlySICore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "InlySICore", targets: ["InlySICore"]),
    ],
    targets: [
        .target(name: "InlySICore", path: "Sources/InlySICore"),
        .testTarget(name: "InlySICoreTests", dependencies: ["InlySICore"], path: "Tests/InlySICoreTests"),
    ]
)
