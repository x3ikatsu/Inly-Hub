#!/bin/bash
# Feed refresh state machine + haptic triggers (Ry t838u/t839u), on the Mac. Then checks the haptic call sites in source.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-home-pull-tests"
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -o "$out" "$ios/InlyHub/Hub/HomePull.swift" "$ios/InlyHub/Hub/HubHaptics.swift" "$ios/InlyHub/Hub/InlySettingsKey.swift" "$here/HomePullTests.swift"
"$out"; rm -f "$out"
f="$ios/InlyHub/Hub/HomePull.swift"; r="$ios/InlyHub/Hub/HubRootView.swift"; fails=0
need() { if grep -qF -- "$2" "$1"; then echo "PASS call site: $3"; else echo "FAIL call site: $3"; fails=$((fails+1)); fi; }
need "$f" "HubHaptics.play(.pullArmed); HubHaptics.prepare(.pullFire)" "light impact on the threshold, medium prepared"
need "$f" "HubHaptics.play(.pullFire); HubHaptics.prepare(.pullSettle)" "medium impact when a refresh starts (release or tap), soft prepared"
need "$f" "HubHaptics.play(.pullSettle)" "soft impact when the line settles"
h="$ios/InlyHub/Hub/HubHaptics.swift"
need "$h" "case .pullArmed: .impact(.light, nil)" "pull armed is a light impact"
need "$h" "case .pullFire: .impact(.medium, nil)" "refresh start is a medium impact"
need "$h" "case .pullSettle: .impact(.soft, 0.5)" "settle is a soft impact at 0.5"
need "$f" "if phase == .idle, next > 0 { haptics.prepare() }" "generators prepared when a pull starts"
need "$f" "haptics.prepare(); fire()" "generators prepared on a logo tap"
need "$f" "haptics.threshold()" "threshold haptic call"
need "$f" "haptics.fire()" "refresh-start haptic call"
need "$f" "haptics.done()" "settle haptic call"
need "$r" ".onTapGesture { pull.tapRefresh() }" "logo tap calls tapRefresh"
[[ $fails == 0 ]] && echo "CALL SITES PASS" || { echo "CALL SITES FAIL ($fails)"; exit 1; }
