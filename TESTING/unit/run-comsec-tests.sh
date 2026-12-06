#!/bin/bash
# COMSEC (inly-comsec/v1) crypto, padding, jitter, zeroization, revocation and file tests on the Mac (a few MB, no simulator).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-comsec-tests"
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -o "$out" \
  "$ios/InlyHub/Hub/InlySettingsKey.swift" \
  "$ios/InlyHub/Hub/COMSEC/InlyComsecCrypto.swift" "$here/InlyComsecCryptoTests.swift"
"$out"
