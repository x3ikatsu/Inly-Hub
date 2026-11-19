#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
A="$ROOT/InlySICore/Sources/InlySICore/WeeklyCheckInTiming.swift"
B="$ROOT/InlyHub/Hub/WeeklyCheckInTiming.swift"
if ! cmp -s "$A" "$B"; then
  echo "WeeklyCheckInTiming drift between InlySICore and Hub copies:"
  diff -u "$A" "$B" || true
  exit 1
fi
echo "No drift: InlySICore and Hub WeeklyCheckInTiming.swift are identical."
