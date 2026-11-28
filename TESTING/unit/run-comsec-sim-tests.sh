#!/bin/bash
# Builds the COMSEC shield tests for the iOS simulator and runs them inside the booted simulator (simctl spawn).
# Never touches a physical iPhone.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
sim="${1:-booted}"
out="${TMPDIR:-/tmp}/inly-comsec-sim-tests"
sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
xcrun --sdk iphonesimulator swiftc -swift-version 6 -default-isolation MainActor -parse-as-library \
  -target arm64-apple-ios27.0-simulator -sdk "$sdk" -o "$out" \
  "$ios/InlyHub/Hub/COMSEC/InlyComsecCrypto.swift" "$ios/InlyHub/Hub/COMSEC/InlyComsecShield.swift" \
  "$here/InlyComsecShieldTests.swift"
xcrun simctl spawn "$sim" "$out"
