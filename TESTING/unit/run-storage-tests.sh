#!/bin/bash
# Unit test runner for InlyHub customizable on-device Storage Manager (Linux Swift 6.2.3).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
OUT="${OUT:-${TMPDIR:-/tmp}/inly-storage-tests}"
SWIFT="${SWIFT:-/workspace/swift-toolchain/swift-6.2.3-RELEASE-debian12/usr/bin/swift}"

rm -rf "$OUT"
mkdir -p "$OUT/Sources/InlyStorageCore" "$OUT/Tests/InlyStorageCoreTests"
cp "$root/InlyHub/Hub/Storage/InlyDeviceStorageManager.swift" "$OUT/Sources/InlyStorageCore/"
cp "$root/TESTING/unit/InlyDeviceStorageTests.swift" "$OUT/Tests/InlyStorageCoreTests/"

cat > "$OUT/Package.swift" <<EOF
// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "InlyStorageTestsPkg",
    targets: [
        .target(name: "InlyStorageCore"),
        .testTarget(name: "InlyStorageCoreTests", dependencies: ["InlyStorageCore"])
    ]
)
EOF

cd "$OUT"
CXX_FLAGS=()
if [ -d "/workspace/swift-toolchain/cxx-headers/root/usr/include/c++/14" ]; then
  CXX_FLAGS+=(-Xcxx "-I/workspace/swift-toolchain/cxx-headers/root/usr/include/c++/14" -Xcxx "-I/workspace/swift-toolchain/cxx-headers/root/usr/include/x86_64-linux-gnu/c++/14" -Xlinker "-L/workspace/swift-toolchain/cxx-headers/root/usr/lib/gcc/x86_64-linux-gnu/14")
fi
"$SWIFT" test "${CXX_FLAGS[@]}"
