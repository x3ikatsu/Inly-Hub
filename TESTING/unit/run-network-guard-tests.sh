#!/bin/bash
# Builds and runs the Admin network allowlist guard tests on the Mac (no simulator, a few MB).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-network-guard-tests"
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -o "$out" \
  "$ios/InlyAdmin/InlyAdmin/AdminPipeline/AdminNetworkGuard.swift" "$here/AdminNetworkGuardTests.swift"
"$out"
rm -f "$out"
