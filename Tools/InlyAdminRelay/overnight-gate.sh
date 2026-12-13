#!/bin/bash
# Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
# Extra overnight checks on a throwaway working copy: LaunchEval (crisis, racism, launch rules) and UI tests.
# verify-gate.sh already ran into the same $OUT. This script never edits the live project.
#   overnight-gate.sh <working-copy ios/> <out dir> <simulator UDID>
set -uo pipefail
W="$1"; OUT="$2"; UDID="$3"
GATE_DIR="$(cd "$(dirname "$0")" && pwd)"
CHECKS="$(cd "$GATE_DIR/.." && pwd)"
launch=false; uitests=false; summary=""
json() { printf '{"launch":%s,"uitests":%s,"summary":"%s"}\n' "$launch" "$uitests" "${summary//\"/\'}" > "$OUT/full-gate.json"; }
trap json EXIT

# LaunchEval compiles the WORKING COPY of the safety rules, plus the base copy of the eval driver.
echo "== LaunchEval (working-copy rules, base driver)"
HUB="$W/InlyHub/Hub"
BIN="$OUT/inly-launch-eval"
if xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -parse-as-library -O -D INLY_EVAL -o "$BIN" \
     "$HUB/CompanionCrisis.swift" \
     "$HUB/InlyRussianSafety.swift" \
     "$HUB/CompanionRacism.swift" \
     "$HUB/InlyLaunchRules.swift" \
     "$CHECKS/LaunchEval/main.swift" > "$OUT/launch-eval-build.log" 2>&1 \
   && "$BIN" > "$OUT/launch-eval.log" 2>&1; then
  launch=true
  summary="LaunchEval passed"
else
  summary="LaunchEval failed"
  tail -20 "$OUT/launch-eval.log" 2>/dev/null || tail -20 "$OUT/launch-eval-build.log" 2>/dev/null || true
fi

# UI tests: use the app already built by verify-gate if present; own DerivedData; do not shutdown a
# simulator we did not boot.
echo "== Inly UI tests"
APP="$(find "$OUT/dd/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name 'InlyHub.app' 2>/dev/null | head -1)"
if [[ -z "$APP" ]]; then
  summary="$summary · UI tests skipped (no simulator build)"
  uitests=false
else
  BOOTED_HERE=false
  if ! xcrun simctl list devices booted | grep -q "$UDID"; then
    xcrun simctl boot "$UDID" && BOOTED_HERE=true
    xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || true
  fi
  xcrun simctl install "$UDID" "$APP" >/dev/null 2>&1 || true
  if INLY_UITEST_DD="$OUT/uitest-dd" bash "$CHECKS/InlyUITests/run.sh" "$UDID" com.inly.hub > "$OUT/uitest.log" 2>&1; then
    uitests=true
    summary="$summary · UI tests passed"
  else
    uitests=false
    summary="$summary · UI tests failed"
    tail -20 "$OUT/uitest.log" || true
  fi
  $BOOTED_HERE && xcrun simctl shutdown "$UDID"
fi
$launch && $uitests
