#!/bin/bash
# GB-48 privacy relay config tests (Mac only, no simulator).
set -e
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-relay-tests"
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -o "$out" "$ios/InlyHub/Hub/InlyRelayConfig.swift" "$here/InlyRelayConfigTests.swift"
"$out"
