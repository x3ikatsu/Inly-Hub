// swift-tools-version: 6.2
// Bloodbook SI generative feed. Canonical package; InlyHub compiles a copy from InlyHub/Hub/BBSI via Tools/sync-bbsi.sh.
import PackageDescription

let package = Package(
    name: "BBSI",
    platforms: [.iOS(.v26)],
    products: [.library(name: "BBSI", targets: ["BBSI"])],
    targets: [
        .target(
            name: "BBSI",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "BBSITests",
            dependencies: ["BBSI"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ],
    swiftLanguageModes: [.v6]
)
