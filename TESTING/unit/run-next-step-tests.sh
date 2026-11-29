#!/bin/bash
# NextStepCoordinator sequence and session rate limit.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-next-step"
if [[ -n "${SWIFTC:-}" ]]; then
  compiler=("$SWIFTC")
elif command -v xcrun >/dev/null 2>&1; then
  compiler=(xcrun swiftc)
else
  compiler=(swiftc)
fi
"${compiler[@]}" -swift-version 6 -default-isolation MainActor -parse-as-library -o "$out" \
  "$ios/InlyHub/Hub/Suggest/ActivityCenter.swift" \
  "$ios/InlyHub/Hub/Suggest/NextStepCoordinator.swift" \
  "$here/NextStepCoordinatorTests.swift"
"$out"
rm -f "$out"
