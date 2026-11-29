#!/bin/bash
# Reply screen: personhood claims and a yes to "are you a real person?"
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-unsure-gate-tests"
if [[ -n "${SWIFTC:-}" ]]; then
  compiler=("$SWIFTC")
elif command -v swiftc >/dev/null 2>&1; then
  compiler=(swiftc)
else
  compiler=(xcrun swiftc)
fi
"${compiler[@]}" -swift-version 6 -parse-as-library -o "$out" \
  "$ios/InlyHub/OnDeviceModel/InlySIUnsureGate.swift" \
  "$here/InlySIUnsureGateTests.swift"
"$out"
rm -f "$out"
