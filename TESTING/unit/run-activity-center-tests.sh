#!/bin/bash
# ActivityCenter state transitions. Swift 6, MainActor by default, same as the InlyHub target.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-activity-center"
if [[ -n "${SWIFTC:-}" ]]; then
  compiler=("$SWIFTC")
elif command -v xcrun >/dev/null 2>&1; then
  compiler=(xcrun swiftc)
else
  compiler=(swiftc)
fi
"${compiler[@]}" -swift-version 6 -default-isolation MainActor -parse-as-library -o "$out" \
  "$ios/InlyHub/Hub/Suggest/ActivityCenter.swift" \
  "$here/ActivityCenterTests.swift"
"$out"
rm -f "$out"
