#!/bin/bash
# Answers that shape themselves: spec validator, Basic-mode rules, fuzzy nudges, safety (crisis, medical, 'steady').
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
IOS="$(cd "$ROOT/../.." && pwd)"
HUB="$IOS/InlyHub/Hub"
BIN="${TMPDIR:-/tmp}/inly-shaped-eval"
xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -parse-as-library -O -D INLY_EVAL -o "$BIN" \
  "$HUB/CompanionCrisis.swift" \
  "$HUB/InlyRussianSafety.swift" \
  "$HUB/CompanionRacism.swift" \
  "$HUB/CompanionPractical.swift" \
  "$HUB/CompanionTravel.swift" \
  "$IOS/InlyHub/OnDeviceModel/InlySIUnsureGate.swift" \
  "$IOS/InlyAdmin/InlyAdmin/AdminPipeline/ShapedAnswers/ShapedSpec.swift" \
  "$ROOT/main.swift"
"$BIN"
rm -f "$BIN"
