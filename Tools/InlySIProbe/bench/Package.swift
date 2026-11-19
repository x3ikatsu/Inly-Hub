// swift-tools-version: 5.10
import PackageDescription
let package = Package(
    name: "InlyMLXBench",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.33.0")],
    targets: [
        .executableTarget(name: "InlyMLXBench", dependencies: [
            .product(name: "MLX", package: "mlx-swift"),
            .product(name: "MLXNN", package: "mlx-swift"),
        ], path: "Sources/InlyMLXBench", swiftSettings: [.define("INLY_EVAL")])
    ]
)
