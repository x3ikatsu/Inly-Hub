#!/bin/bash
# Builds and runs the iCloud sync gate tests on the Mac (no simulator).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-sync-gate-tests"
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -o "$out" \
  "$ios/InlyAdmin/InlyAdmin/Sync/InlySyncCloudGate.swift" "$here/InlySyncCloudGateTests.swift"
"$out"; rm -f "$out"
echo "--- as the Admin build (INLY_ADMIN) ---"
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -D INLY_ADMIN -o "$out" \
  "$ios/InlyAdmin/InlyAdmin/Sync/InlySyncCloudGate.swift" "$here/InlySyncCloudGateTests.swift"
"$out"; rm -f "$out"
