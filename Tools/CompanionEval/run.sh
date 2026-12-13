#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
HUB="$(cd "$ROOT/../../InlyHub/Hub" && pwd)"
OUT="${COMPANION_EVAL_OUT:-$ROOT/eval-results.txt}"
BIN="${TMPDIR:-/tmp}/inly-companion-eval"
sdk_flags=()
# Prefer the macOS SDK so this can run without an iPhone.
if command -v xcrun >/dev/null 2>&1; then
  if xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1; then
    sdk_flags+=(-sdk "$(xcrun --sdk macosx --show-sdk-path)")
  fi
fi
extra=()
# FoundationModels is optional. If the macOS SDK has it, the judge hook can run.
if [[ -d "$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)/System/Library/Frameworks/FoundationModels.framework" ]]; then
  extra+=(-framework FoundationModels)
fi
xcrun swiftc "${sdk_flags[@]}" -parse-as-library -O -D INLY_EVAL -o "$BIN" \
  "$HUB/CompanionCrisis.swift" \
  "$HUB/InlyRussianSafety.swift" \
  "$HUB/InlyLocalization.swift" \
  "$HUB/CompanionRacism.swift" \
  "$HUB/CompanionUntrusted.swift" \
  "$HUB/CompanionTaskState.swift" \
  "$HUB/CompanionToolPolicy.swift" \
  "$HUB/CompanionHarness.swift" \
  "$HUB/CompanionRules.swift" \
  "$HUB/CompanionPractical.swift" \
  "$HUB/CompanionTravel.swift" \
  "$HUB/CompanionCalmMap.swift" \
  "$HUB/CalmWhisperScript.swift" \
  "$HUB/InlyForYou.swift" \
  "$HUB/WalkNudge.swift" \
  "$HUB/MemoryNoteRules.swift" \
  "$HUB/MoodPoem.swift" \
  "$HUB/SessionLessonEngine.swift" \
  "$HUB/EngineRouter.swift" \
  "$HUB/BugWatchEngine.swift" \
  "$HUB/InlyHardening.swift" \
  "$HUB/InlyAdaptive.swift" \
  "$HUB/InlyPrefMigration.swift" \
  "$HUB/InlySessionLayout.swift" \
  "$HUB/InlySessionSwarm.swift" \
  "$HUB/MusicMoodEngine.swift" \
  "$ROOT/AgentSecurityEvals.swift" \
  "$ROOT/Golden.swift" \
  "$ROOT/main.swift" \
  "${extra[@]}"
INLY_HUB_SOURCES="$HUB" COMPANION_EVAL_OUT="$OUT" "$BIN"
echo "Wrote $OUT"
