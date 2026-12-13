#!/bin/bash
# Build the Mind fluid preview driver against the real InlyMindFluidSim.swift (copied, never edited) and dump frames.
# Usage: Tools/MindFluidPreview/run.sh OUT.bin [seed] [seconds] [--no-touch]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; root="$(cd "$here/../.." && pwd)"
SWIFT="${SWIFT:-/workspace/swift-toolchain/swift-6.2.3-RELEASE-debian12/usr/bin/swift}"
B="${TMPDIR:-/tmp}/inly-mindfluid-preview"
mkdir -p "$B/Sources/MindFluidPreview"
cp "$root/InlyHub/Hub/Mind/InlyMindFluidSim.swift" "$here/main.swift" "$B/Sources/MindFluidPreview/"
cat > "$B/Package.swift" <<'PKG'
// swift-tools-version:6.2
import PackageDescription
let package = Package(name: "MindFluidPreview", targets: [
  .executableTarget(name: "MindFluidPreview", swiftSettings: [.swiftLanguageMode(.v6), .unsafeFlags(["-Ounchecked"])])])
PKG
cd "$B" && "$SWIFT" build -c release 2>&1 | grep -E "error|warning: unre|Compiling|Build" | tail -20
"$B/.build/release/MindFluidPreview" "$@"
