#!/bin/bash
# Bloodbook's sky (BBSI) lives in Hub/BBSI as a tested Swift package; the app compiles an exact copy
# from InlyHub/Hub/BBSI (synchronized folder, so no project-file edits). Edit the package, then run
# this. `--check` fails if the copies differ (the music evals call it).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/Hub/BBSI/Sources/BBSI"
DST="$ROOT/InlyHub/Hub/BBSI"
if [[ "${1:-}" == "--check" ]]; then
  diff -rq "$SRC" "$DST" && echo "BBSI app copy in sync"
  exit $?
fi
mkdir -p "$DST"
rsync -a --delete --include='*.swift' --exclude='*' "$SRC/" "$DST/"
echo "Synced $(ls "$DST" | wc -l | tr -d ' ') BBSI files into the app"
