#!/bin/bash
# Builds and runs the blind-test queue tests on the Mac (no simulator).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-blind-test-tests"
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -D INLY_ADMIN -o "$out" \
  "$ios/InlyAdmin/InlyAdmin/SICore/BlindTestQueue.swift" "$here/BlindTestQueueTests.swift"
"$out"; rc=$?; rm -f "$out"; exit $rc
