#!/bin/bash
# Builds and runs the heavy-run Live Activity keeper tests on the Mac (no simulator, injected clock).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-heavy-keeper-tests"
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -D INLY_ADMIN -o "$out" \
  "$ios/InlyAdmin/InlyAdmin/AdminPipeline/TestRunner/HeavyRunKeeper.swift" "$here/HeavyRunKeeperTests.swift"
"$out"; rc=$?; rm -f "$out"; exit $rc
