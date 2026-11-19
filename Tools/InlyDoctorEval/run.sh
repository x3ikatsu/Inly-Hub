#!/bin/zsh
# Logic tests for admin-inly-doctor. Runs InlySICore InlyDoctor tests (no simulator).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT/InlySICore"
# Refuse to start a package build under the 4 GB floor.
free_kb=$(df -k /System/Volumes/Data | awk 'NR==2{print $4}')
if [[ "$free_kb" -lt 4194304 ]]; then
  echo "Paused: this Mac is under 4 GB free ($free_kb KB). Re-run when the test run finishes."
  exit 2
fi
DD="${INLY_SICORE_DD:-/tmp/inly-sicore-doctor-dd}"
mkdir -p "$DD"
swift test --filter InlyDoctorTests --scratch-path "$DD" "$@"
