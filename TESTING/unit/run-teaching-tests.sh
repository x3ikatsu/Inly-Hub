#!/bin/bash
# Builds and runs the Inly SI teaching report tests on the Mac (no simulator).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-teaching-tests"
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -o "$out" \
  "$ios/InlyAdmin/InlyAdmin/AdminPipeline/InlySITeachingReport.swift" "$here/InlySITeachingTests.swift"
"$out"; rm -f "$out"
