#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="/tmp/inly-adaptive-red-eval"
# Small, own scratch only. Does not touch /tmp/inly-living-art-dd.
swiftc -O -o "$OUT" \
  "$ROOT/InlyAdmin/InlyAdmin/AdminPipeline/AdaptiveRed/InlyAdaptiveRedMath.swift" \
  "$ROOT/Tools/AdaptiveRedEval/main.swift"
"$OUT"
