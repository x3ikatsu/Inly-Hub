#!/bin/bash
# Builds and runs the vault key + sealed cipher unit tests on the Mac (no simulator, a few MB).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-vault-tests"
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -o "$out" \
  "$ios/InlyHub/Hub/InlyVaultKey.swift" "$here/InlyVaultKeyTests.swift"
"$out"
