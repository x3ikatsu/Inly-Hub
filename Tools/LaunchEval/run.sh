#!/bin/bash
# Launch + safety rule evals: intro is 6.0 s, Zoey's onboarding shows once, Sign in with Apple cancel vs
# failure, and the racism rule (direct, disguised, role-play, hypothetical, jailbreak, false positives).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
HUB="$(cd "$ROOT/../../InlyHub/Hub" && pwd)"
BIN="${TMPDIR:-/tmp}/inly-launch-eval"
xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -parse-as-library -O -D INLY_EVAL -o "$BIN" \
  "$HUB/CompanionCrisis.swift" \
  "$HUB/InlyRussianSafety.swift" \
  "$HUB/CompanionRacism.swift" \
  "$HUB/InlyLaunchRules.swift" \
  "$ROOT/main.swift"
"$BIN"
