#!/bin/bash
set -euo pipefail
# Do not run this while the Mac has under 4 GB free (it compiles a tiny scratch binary only).
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
AVAIL_KB=$(df -k / | awk 'NR==2 {print $4}')
if [ "${AVAIL_KB:-0}" -lt 4194304 ]; then
  echo "Refusing to compile: / has ${AVAIL_KB} KB free (need 4 GB)."
  exit 2
fi
"$ROOT/Tools/WeeklyCheckInEval/check-drift.sh"
OUT="/tmp/inly-weekly-checkin-eval"
# Small, own scratch only. Does not touch /tmp/inly-living-art-dd.
swiftc -O -o "$OUT"   "$ROOT/InlySICore/Sources/InlySICore/WeeklyCheckInTiming.swift"   "$ROOT/Tools/WeeklyCheckInEval/main.swift"
"$OUT"
