// swift-tools-version:6.0
// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
import PackageDescription

let package = Package(
    name: "InlyAdminRelay",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "InlyAdminRelay", path: "Sources/InlyAdminRelay"),
        .testTarget(name: "InlyAdminRelayTests", dependencies: ["InlyAdminRelay"], path: "Tests/InlyAdminRelayTests"),
    ],
    swiftLanguageModes: [.v5]
)
