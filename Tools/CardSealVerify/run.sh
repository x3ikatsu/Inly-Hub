#!/bin/bash
# Card seal verification tests on Linux (Swift 6.2, no Xcode). swift-crypto 5.2.0 stands in for CryptoKit through a tiny
# shim module named CryptoKit, so the app sources compile unchanged. Throwaway package in a temp dir; nothing is written
# into the repo. Usage: SWIFT=... OUT=... Tools/CardSealVerify/run.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
OUT="${OUT:-${TMPDIR:-/tmp}/inly-card-seal-verify}"
SWIFT="${SWIFT:-/workspace/swift-toolchain/swift-6.2.3-RELEASE-debian12/usr/bin/swift}"
[ -x "$SWIFT" ] || SWIFT=swift
# This box has no C++ standard headers (BoringSSL inside swift-crypto needs them). If libstdc++-14-dev was unpacked
# (not installed) under swift-toolchain/cxx-headers/root, use it.
CXXH=/workspace/swift-toolchain/cxx-headers/root
if [ ! -d /usr/include/c++ ] && [ -d "$CXXH/usr/include/c++/14" ]; then
  export CPLUS_INCLUDE_PATH="$CXXH/usr/include/c++/14:$CXXH/usr/include/x86_64-linux-gnu/c++/14"
  export LIBRARY_PATH="$CXXH/usr/lib/gcc/x86_64-linux-gnu/14"
fi
rm -rf "$OUT"; mkdir -p "$OUT/Sources/CryptoKit" "$OUT/Sources/CardSealCore" "$OUT/Tests/CardSealTests/vectors"
echo '@_exported import Crypto' > "$OUT/Sources/CryptoKit/Shim.swift"
cp "$root"/InlyHub/Hub/CardSeal/*.swift "$OUT/Sources/CardSealCore/"
cp "$here/CardSealVerifyTests.swift" "$OUT/Tests/CardSealTests/"
cp "$here/vectors/crosscheck-vectors.json" "$OUT/Tests/CardSealTests/vectors/"
cat > "$OUT/Package.swift" <<'PKG'
// swift-tools-version:6.2
import PackageDescription
let package = Package(
    name: "CardSeal",
    dependencies: [.package(url: "https://github.com/apple/swift-crypto.git", exact: "5.2.0")],
    targets: [
        .target(name: "CryptoKit", dependencies: [.product(name: "Crypto", package: "swift-crypto")]),
        .target(name: "CardSealCore", dependencies: ["CryptoKit"], swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(name: "CardSealTests", dependencies: ["CardSealCore", "CryptoKit"], exclude: ["vectors"], swiftSettings: [.swiftLanguageMode(.v6)]),
    ]
)
PKG
export INLY_HUB_ROOT="$root"
cd "$OUT" && "$SWIFT" test 2>&1
