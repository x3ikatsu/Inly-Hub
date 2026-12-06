#!/bin/bash
# usage: run.sh <simulator-udid> [bundle-id]. The Debug app must already be installed on that simulator.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
SIM="$1"; BUNDLE="${2:-com.inly.hub}"
TEST_RUNNER_INLY_BUNDLE_ID="$BUNDLE" xcodebuild test -project "$ROOT/InlyUITests.xcodeproj" -scheme InlyUITests \
  -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath "${INLY_UITEST_DD:-$HOME/InlyCrash/uitest}" \
  CODE_SIGNING_ALLOWED=NO "${@:3}"
