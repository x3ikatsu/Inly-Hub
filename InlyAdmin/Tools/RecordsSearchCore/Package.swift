// swift-tools-version:6.0
// Test package for the platform-independent core of Admin's records search (CONCEPT).
// The sources are the same files the Admin app builds (symlinked), compiled with INLY_ADMIN defined, Swift 6 mode like the app.
import PackageDescription

let package = Package(
    name: "RecordsSearchCore",
    products: [.library(name: "RecordsCore", targets: ["RecordsCore"])],
    targets: [
        .target(name: "RecordsCore", path: "Sources/RecordsCore", swiftSettings: [.define("INLY_ADMIN")]),
        .testTarget(name: "RecordsCoreTests", dependencies: ["RecordsCore"], path: "Tests/RecordsCoreTests", resources: [.copy("Fixtures")], swiftSettings: [.define("INLY_ADMIN")])
    ],
    swiftLanguageModes: [.v6]
)
