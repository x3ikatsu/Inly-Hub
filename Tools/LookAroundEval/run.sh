#!/bin/bash
# pub-her-look-around logic tests (macOS, no simulator, no device). Builds a test binary from the real
# source text of HerWorldGenesis.swift, LookAroundController's pure functions, HerExplore's strength and
# glitch chance, and LivingWorlds' templates/RNG (extracted by gen.py), then runs it. Output in /tmp only.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
OUT="${TMPDIR:-/tmp}/inly-lookaround-eval"
mkdir -p "$OUT"
python3 "$HERE/gen.py" "$ROOT" "$OUT/LookAroundLogicTests.swift"
xcrun swiftc -O -o "$OUT/lookaround-tests" "$OUT/LookAroundLogicTests.swift"
"$OUT/lookaround-tests"
