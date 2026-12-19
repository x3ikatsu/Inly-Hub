#!/bin/bash
# Unit test runner for InlyHub Unified Feed Camera (Linux Swift 6.2.3 + local swift-crypto).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
OUT="${OUT:-${TMPDIR:-/tmp}/inly-feed-camera-tests}"
SWIFT="${SWIFT:-/workspace/swift-toolchain/swift-6.2.3-RELEASE-debian12/usr/bin/swift}"
CRYPTO_PATH="${SWIFT_CRYPTO_PATH:-/workspace/pqpair-v3-xwire/.build/checkouts/swift-crypto}"

rm -rf "$OUT"
mkdir -p "$OUT/Sources/InlyFeedCameraCore" "$OUT/Tests/InlyFeedCameraTests"

cp "$root/InlyHub/Hub/Camera/InlyCapturePrivacy.swift" "$OUT/Sources/InlyFeedCameraCore/"
cp "$root/InlyHub/Hub/Camera/InlyFeedCameraEngine.swift" "$OUT/Sources/InlyFeedCameraCore/"
cp "$root/TESTING/unit/InlyFeedCameraTests.swift" "$OUT/Tests/InlyFeedCameraTests/"

cat > "$OUT/Package.swift" <<EOF
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "InlyFeedCameraTestsPkg",
    dependencies: [
        .package(path: "$CRYPTO_PATH")
    ],
    targets: [
        .target(
            name: "InlyFeedCameraCore",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto")
            ],
            swiftSettings: [
                .define("INLY_CAPTURE_STANDALONE")
            ]
        ),
        .testTarget(
            name: "InlyFeedCameraTests",
            dependencies: ["InlyFeedCameraCore"]
        )
    ]
)
EOF

cd "$OUT"
CXX_FLAGS=()
if [ -d "/workspace/swift-toolchain/cxx-headers/root/usr/include/c++/14" ]; then
  CXX_FLAGS+=(-Xcxx "-I/workspace/swift-toolchain/cxx-headers/root/usr/include/c++/14" -Xcxx "-I/workspace/swift-toolchain/cxx-headers/root/usr/include/x86_64-linux-gnu/c++/14" -Xlinker "-L/workspace/swift-toolchain/cxx-headers/root/usr/lib/gcc/x86_64-linux-gnu/14")
fi
"$SWIFT" test "${CXX_FLAGS[@]}"
