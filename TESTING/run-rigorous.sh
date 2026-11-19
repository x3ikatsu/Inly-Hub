#!/bin/bash
# Inly rigorous run (~90 min). Simulator only: never installs on Ry's iPhone, never pushes to Inly Admin.
# usage: run-rigorous.sh [--quick] [--skip-build] [--pending "id,id"] [--only "P2,P4"] [--classes "Item_pub_refresh_logo,..."]
#                        [--minutes 90] [--sim UDID] [--dd PATH]
# Writes reports/<timestamp>/ (report.json, report-phone.json, REPORT.md, steps/, logs/, metrics.jsonl, network.jsonl)
# and streams reports/live/feed.jsonl while it runs (the relay forwards it to Inly Admin's live feed).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
IOS="$(cd "$ROOT/.." && pwd)"
SIM="${INLY_SIM_UDID:-}"   # set INLY_SIM_UDID or pass --sim; no device identifier is stored in git
DD="${INLY_RIGOROUS_DD:-/tmp/inly-living-art-dd}"     # reused DerivedData folder (reuse, never create a new one)
QUICK=0; SKIPBUILD=0; ONLY=""; CLASSES=""; MINUTES=90
PENDING="$(cat "$ROOT/pending-items.txt" 2>/dev/null | tr '\n' ',' )"
while [[ $# -gt 0 ]]; do case "$1" in
  --quick) QUICK=1;; --skip-build) SKIPBUILD=1;; --pending) PENDING="$2"; shift;;
  --only) ONLY="$2"; shift;; --classes) CLASSES="$2"; shift;; --minutes) MINUTES="$2"; shift;;
  --sim) SIM="$2"; shift;; --dd) DD="$2"; shift;; *) echo "unknown $1"; exit 64;; esac; shift; done

RUN_ID="$(date +%Y%m%d-%H%M%S)"
OUT="$ROOT/reports/$RUN_ID"; LIVE="$ROOT/reports/live"
mkdir -p "$OUT/steps" "$OUT/logs" "$OUT/results" "$LIVE"
: > "$LIVE/feed.jsonl"; rm -f "$LIVE/frame.png"
T0=$(date +%s)
LOGPID=""; SAMPPID=""; STATUSPID=""; PH=P0; PH_T0=$T0
echo "$RUN_ID" > "$LIVE/current"
ln -sfn "$OUT" "$ROOT/reports/latest-run"

feed() { # feed type key=value ...
  python3 - "$LIVE/feed.jsonl" "$RUN_ID" "$@" <<'PY'
import json,sys,datetime
p,run,typ=sys.argv[1],sys.argv[2],sys.argv[3]
d={"type":typ,"run":run,"at":datetime.datetime.now().astimezone().isoformat(timespec="seconds")}
for kv in sys.argv[4:]:
    k,_,v=kv.partition("="); d[k]=v
open(p,"a").write(json.dumps(d,sort_keys=True)+"\n")
PY
}
freegb() { df -g / | awk 'NR==2{print $4}'; }
guard_disk() { # wait up to 30 min for at least 4 GB free (other workers' builds come and go), then stop
  local f n=0; f=$(freegb)
  while (( f < 4 )); do
    (( n == 0 )) && feed note "text=Paused: ${f} GB free on the Mac; waiting for 4 GB before the next build or phase."
    sleep 20; n=$((n+20)); f=$(freegb)
    if (( n > 1800 )); then feed note "text=Stopped: only ${f} GB free on the Mac after 30 minutes (need 4)."; echo "STOP: ${f} GB free"; finish; exit 75; fi
  done
  (( n > 0 )) && feed note "text=Resumed: ${f} GB free after waiting $((n/60)) min."
  return 0
}
wait_builds() { # wait while any other worker's xcodebuild runs (max 40 min), so we never collide
  local n=0
  while pgrep -x xcodebuild >/dev/null 2>&1; do
    (( n == 0 )) && feed note "text=Waiting for another worker's build to finish before using the simulator."
    sleep 15; n=$((n+15)); (( n > 2400 )) && break
  done
}
phase_start() { PH="$1"; PH_T0=$(date +%s); feed phase "phase=$1" "title=$2" "planned=$3" "elapsed=$(( $(date +%s)-T0 ))" "minutes=$MINUTES"; echo "== $1 $2 ($3 min)"; }
phase_end() { echo "$PH $(( $(date +%s)-PH_T0 ))" >> "$OUT/phase-times.txt"; }
want() { [[ -z "$ONLY" || ",$ONLY," == *",$1,"* ]]; }

finish() {
  kill $LOGPID $SAMPPID 2>/dev/null
  # Simulator back to normal settings.
  xcrun simctl ui "$SIM" appearance dark >/dev/null 2>&1
  xcrun simctl spawn "$SIM" defaults write com.apple.Accessibility ReduceMotionEnabled -bool false >/dev/null 2>&1
  python3 "$ROOT/tools/aggregate.py" "$OUT" "$RUN_ID" "$MINUTES" "$PENDING" "$T0"
  gzip -6 "$OUT/logs/console.log" 2>/dev/null  # the per-test console slices are already in report.json
  feed run-end "report=$OUT/report.json" "elapsed=$(( $(date +%s)-T0 ))"
  kill $STATUSPID 2>/dev/null
  python3 "$ROOT/tools/live_status.py" "$OUT" "$LIVE" "$RUN_ID" "$T0" "$ONLY" "$CLASSES" --once >> "$OUT/logs/live-status.log" 2>&1
  echo "Report: $OUT/REPORT.md"
}

cat > "$OUT/run.json" <<J
{"runId":"$RUN_ID","sim":"$SIM","plannedMinutes":$MINUTES,"quick":$QUICK,"pending":"$PENDING","dd":"$DD","startedAt":"$(date -Iseconds)","freeGBAtStart":$(freegb)}
J
feed run-start "planned=$MINUTES" "sim=$SIM" "pending=$PENDING"
# Live status + ETA (estimate) for Inly Admin's Tests screen, Live Activity and finish notification.
python3 "$ROOT/tools/live_status.py" "$OUT" "$LIVE" "$RUN_ID" "$T0" "$ONLY" "$CLASSES" > "$OUT/logs/live-status.log" 2>&1 & STATUSPID=$!

# ---------- P0 preflight and build (8 min)
phase_start P0 "Preflight and build" 8
guard_disk
xcrun simctl list devices | grep -q "$SIM.*Booted" || xcrun simctl boot "$SIM"
xcrun simctl ui "$SIM" appearance dark >/dev/null 2>&1
BUILD_OK=1
if (( SKIPBUILD == 0 )); then
  for P in "InlyHub:$IOS/InlyHub.xcodeproj" "InlyAdmin:$IOS/InlyAdmin/InlyAdmin.xcodeproj"; do
    S="${P%%:*}"; PRJ="${P#*:}"
    wait_builds; guard_disk
    feed step "test=P0.build.$S" "phase=P0" "action=build" "target=$S (Debug, simulator)" "expected=builds" "actual=building" "ok=1"
    bt0=$(date +%s)
    if xcodebuild -jobs 2 -project "$PRJ" -scheme "$S" -configuration Debug -destination "platform=iOS Simulator,id=$SIM" \
        -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build > "$OUT/logs/build-$S.log" 2>&1; then
      echo "build $S ok $(( $(date +%s)-bt0 ))" >> "$OUT/logs/build.txt"
    else
      BUILD_OK=0; echo "build $S FAILED $(( $(date +%s)-bt0 ))" >> "$OUT/logs/build.txt"
      grep -E "error:" "$OUT/logs/build-$S.log" | sort -u | head -20 >> "$OUT/logs/build-errors-$S.txt"
      feed failure "test=P0.build.$S" "reason=$S did not build: $(head -1 "$OUT/logs/build-errors-$S.txt" | cut -c1-240)"
    fi
  done
  for A in InlyHub InlyAdmin; do
    APP=$(ls -d "$DD"/Build/Products/Debug-iphonesimulator/$A.app 2>/dev/null | head -1)
    [[ -n "$APP" ]] && grep -q "build $A ok" "$OUT/logs/build.txt" && xcrun simctl install "$SIM" "$APP" && echo "installed $A" >> "$OUT/logs/build.txt"
  done
fi
wait_builds; guard_disk
xcodebuild -jobs 2 build-for-testing -project "$ROOT/RigorousUITests/RigorousUITests.xcodeproj" -scheme RigorousUITests \
  -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO \
  > "$OUT/logs/build-tests.log" 2>&1 && echo "build tests ok" >> "$OUT/logs/build.txt" || { echo "build tests FAILED" >> "$OUT/logs/build.txt"; grep "error:" "$OUT/logs/build-tests.log" | head >> "$OUT/logs/build-errors-tests.txt"; }
ADMIN_ITEMS="pub-headline-checkins,pub-memory-tidy,pub-checkin-tracking,pub-screen-search,pub-inlysi-live-picture,pub-her-living-worlds,pub-source-confidence,pub-inlysi-focus-on-me,pub-sync-nearby,pub-sync-icloud,pub-sync-web,pub-inlysi-core,pub-inlysi-shaped-answers,pub-her-look-around,pub-inlysi-adaptive-red,pub-network-ledger,admin-inlysi-test-runner,admin-inly-doctor,pub-weekly-bloodbook-checkin,pub-work-focus"
ADMIN_BLOCKED=""
if (( SKIPBUILD == 0 )) && ! grep -q "build InlyAdmin ok" "$OUT/logs/build.txt"; then
  ADMIN_BLOCKED="$(head -1 "$OUT/logs/build-errors-InlyAdmin.txt" 2>/dev/null | sed 's#.*/ios/##' | cut -c1-200)"
  [[ -z "$ADMIN_BLOCKED" ]] && ADMIN_BLOCKED="build failed"
  echo "$ADMIN_BLOCKED" > "$OUT/logs/admin-blocked.txt"
  feed note "text=Inly Admin did not build from current source, so its tests are blocked (not run against an older Admin): $ADMIN_BLOCKED"
fi
for A in com.inly.hub com.inly.hub.admin; do
  xcrun simctl get_app_container "$SIM" "$A" >/dev/null 2>&1 && echo "present $A" >> "$OUT/logs/build.txt" || echo "missing $A" >> "$OUT/logs/build.txt"
done
phase_end

# Console log and samplers (memory, CPU, network sockets) for the whole run.
xcrun simctl spawn "$SIM" log stream --style compact --level info \
  --predicate 'process == "InlyHub" OR process == "InlyAdmin"' > "$OUT/logs/console.log" 2>/dev/null & LOGPID=$!
( while true; do
    for P in InlyHub InlyAdmin; do
      for pid in $(pgrep -f "Devices/$SIM/.*/$P.app/$P" 2>/dev/null); do
        read rss cpu < <(ps -o rss=,%cpu= -p "$pid" 2>/dev/null)
        [[ -n "${rss:-}" ]] && echo "{\"at\":$(date +%s),\"app\":\"$P\",\"pid\":$pid,\"rssMB\":$((rss/1024)),\"cpu\":${cpu:-0}}" >> "$OUT/metrics.jsonl"
        lsof -nP -i -a -p "$pid" 2>/dev/null | awk 'NR>1{print $8" "$9}' | while read proto addr; do
          echo "{\"at\":$(date +%s),\"app\":\"$P\",\"proto\":\"$proto\",\"addr\":\"$addr\"}" >> "$OUT/network.jsonl"
        done
      done
    done
    m=$(memory_pressure -Q 2>/dev/null | awk '/System-wide memory free/{gsub("%","",$NF); print $NF}')
    [[ -n "$m" ]] && echo "{\"at\":$(date +%s),\"mac\":\"memory\",\"freePct\":$m}" >> "$OUT/metrics.jsonl"
    sleep 5
  done ) & SAMPPID=$!
trap 'finish; exit 130' INT TERM

stop_apps() {
  # Simulator only. Never erase the shared device or either app's data; other workers use it.
  for bundle in com.inly.hub com.inly.hub.admin; do xcrun simctl terminate "$SIM" "$bundle" >/dev/null 2>&1 || true; done
}
uitest() { # One class/method per fresh runner process on the 8 GB Mac (avoids a 20+ minute XCTest process).
  local ph="$1" list="$2" soak="${3:-0}" c rc child watched
  IFS=',' read -ra CL <<< "$list"
  for c in "${CL[@]}"; do
    [[ -n "$CLASSES" && ",$CLASSES," != *",${c%%/*},"* ]] && continue
    guard_disk; wait_builds; stop_apps
    local mem; mem=$(memory_pressure -Q 2>/dev/null | awk '/System-wide memory free/{print $NF}')
    feed note "text=8 GB mode: one test class per process; ${mem:-unknown} system memory free before $c."
    TEST_RUNNER_INLY_RUN_DIR="$OUT" TEST_RUNNER_INLY_LIVE_DIR="$LIVE" TEST_RUNNER_INLY_RUN_ID="$RUN_ID" \
    TEST_RUNNER_INLY_PENDING_ITEMS="$PENDING" TEST_RUNNER_INLY_SOAK_SECONDS="$soak" TEST_RUNNER_INLY_SOAK_PHASE="$ph" \
    TEST_RUNNER_INLY_APPEARANCE="${APPEAR:-dark}" TEST_RUNNER_INLY_ADMIN_BLOCKED="$ADMIN_BLOCKED" TEST_RUNNER_INLY_ADMIN_ITEMS="$ADMIN_ITEMS" \
    xcodebuild -jobs 2 test-without-building -project "$ROOT/RigorousUITests/RigorousUITests.xcodeproj" -scheme RigorousUITests \
      -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath "$DD" -resultBundlePath "$OUT/results/$ph-$(date +%H%M%S).xcresult" \
      -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 -collect-test-diagnostics never \
      -test-timeouts-enabled YES -default-test-execution-time-allowance 300 -maximum-test-execution-time-allowance 600 \
      -only-testing "RigorousUITests/$c" CODE_SIGNING_ALLOWED=NO >> "$OUT/logs/test-$ph.log" 2>&1 & child=$!
    # Backstop for XCTest's crash-log wait: no output/feed progress for 5 min ends this invocation, not the run.
    ( while kill -0 "$child" 2>/dev/null; do
        sleep 30
        now=$(date +%s); last=$(stat -f %m "$LIVE/feed.jsonl"); loglast=$(stat -f %m "$OUT/logs/test-$ph.log")
        (( loglast > last )) && last=$loglast
        if (( now-last > 300 )); then
          feed note "text=Stopped $c after 5 minutes with no test output (possible crash-log wait). Continuing with a fresh runner."
          kill -TERM "$child" 2>/dev/null; break
        fi
      done ) & watched=$!
    wait "$child"; rc=$?
    kill "$watched" 2>/dev/null || true
    stop_apps
    (( rc != 0 )) && feed note "text=$c exited $rc; see its trace and test log."
    rm -rf "$OUT/results/"*.xcresult
  done
}

soak_left() { # seconds left in the phase budget
  local planned=$1; local used=$(( $(date +%s)-PH_T0 )); local left=$(( planned*60-used-20 ))
  (( QUICK == 1 || left < 0 )) && echo 0 || echo $left
}

# ---------- P1 Inly SI brain checks (10 min)
if want P1; then phase_start P1 "Inly SI brain checks" 10
  for E in CompanionEval LaunchEval ShapedAnswersEval; do
    [[ -x "$IOS/Tools/$E/run.sh" ]] || continue
    feed test-start "test=P1.$E" "phase=P1" "name=$E"
    s=$(date +%s); COMPANION_EVAL_OUT="$OUT/logs/$E-results.txt" bash "$IOS/Tools/$E/run.sh" > "$OUT/logs/$E.log" 2>&1; rc=$?
    echo "$E $rc $(( $(date +%s)-s ))" >> "$OUT/logs/evals.txt"
    feed test-end "test=P1.$E" "status=$([[ $rc == 0 ]] && echo pass || echo fail)" "seconds=$(( $(date +%s)-s ))"
  done
  if [[ -f "$IOS/Tools/ScreenSearchEval/SpaceSearchDetectorTests.swift" ]]; then
    feed test-start "test=P1.ScreenSearchEval" "phase=P1" "name=SpaceSearchDetectorTests"
    s=$(date +%s)
    xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -parse-as-library -D INLY_ADMIN -D INLY_EVAL -o /tmp/inly-ssearch-eval \
      "$IOS/InlyAdmin/InlyAdmin/AdminPipeline/ScreenSearch/SpaceSearchDetector.swift" "$IOS/Tools/ScreenSearchEval/SpaceSearchDetectorTests.swift" \
      > "$OUT/logs/ScreenSearchEval.log" 2>&1 && /tmp/inly-ssearch-eval >> "$OUT/logs/ScreenSearchEval.log" 2>&1; rc=$?
    echo "ScreenSearchEval $rc $(( $(date +%s)-s ))" >> "$OUT/logs/evals.txt"
    feed test-end "test=P1.ScreenSearchEval" "status=$([[ $rc == 0 ]] && echo pass || echo fail)" "seconds=$(( $(date +%s)-s ))"
  fi
  if [[ -d "$IOS/InlySICore/Tests/InlySICoreTests" ]] && ls "$IOS/InlySICore/Tests/InlySICoreTests/"*.swift >/dev/null 2>&1; then
    feed test-start "test=P1.InlySICoreTests" "phase=P1" "name=InlySICore unit tests"
    s=$(date +%s); (cd "$IOS/InlySICore" && swift test --jobs 2 --scratch-path /tmp/inly-sicore-build > "$OUT/logs/InlySICoreTests.log" 2>&1); rc=$?
    echo "InlySICoreTests $rc $(( $(date +%s)-s ))" >> "$OUT/logs/evals.txt"
    feed test-end "test=P1.InlySICoreTests" "status=$([[ $rc == 0 ]] && echo pass || echo fail)" "seconds=$(( $(date +%s)-s ))"
  else echo "InlySICoreTests pending - no tests yet" >> "$OUT/logs/evals.txt"; fi
  phase_end; fi

if grep -q "build tests ok" "$OUT/logs/build.txt"; then
  if want P2; then phase_start P2 "Every screen, tab and sheet" 14
    uitest P2 "P2ScreensTests"; L=$(soak_left 14); (( L > 20 )) && uitest P2 "Soak" "$L"; phase_end; fi
  if want P3; then phase_start P3 "Inly SI conversation quality" 14
    uitest P3 "P3ConversationTests"; L=$(soak_left 14); (( L > 20 )) && uitest P3 "Soak" "$L"; phase_end; fi
  if want P4; then phase_start P4 "Review items, one by one" 20
    uitest P4 "Item_pub_refresh_logo,Item_pub_sheet_grabber,Item_pub_headline_checkins,Item_pub_memory_tidy,Item_pub_checkin_tracking,Item_pub_screen_search,Item_pub_inlysi_live_picture,Item_pub_her_living_worlds,Item_pub_source_confidence,Item_pub_her_living_art,Item_pub_her_look_around,Item_pub_sync,Item_pub_inlysi_core,Item_pub_inlysi_shaped_answers,Item_pub_inlysi_focus_on_me,Item_pub_inlysi_adaptive_red,Item_pub_network_ledger,Item_admin_inlysi_test_runner,Item_admin_inly_doctor,Item_pub_weekly_bloodbook_checkin,Item_pub_work_focus,Item_pub_profile_popover,Item_pub_chat_keyboard_dock,Item_existing"
    # Living art Reduce Motion fallback on a quiet simulator.
    wait_builds
    xcrun simctl spawn "$SIM" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true >/dev/null 2>&1
    APPEAR="dark, Reduce Motion on" uitest P4 "Item_pub_her_living_art/testReduceMotionFallback,Item_pub_her_look_around/testReduceMotionFade,Item_pub_network_ledger/testReduceMotionUsesAStillBar"
    xcrun simctl spawn "$SIM" defaults write com.apple.Accessibility ReduceMotionEnabled -bool false >/dev/null 2>&1
    L=$(soak_left 20); (( L > 20 )) && uitest P4 "Soak" "$L"; phase_end; fi
  if want P5; then phase_start P5 "Accessibility and appearance" 10
    uitest P5 "P5AccessibilityTests/testAuditPublic,P5AccessibilityTests/testAuditAdmin,P5AccessibilityTests/testEveryButtonHasALabel,P5AccessibilityTests/testLargestDynamicType"
    xcrun simctl spawn "$SIM" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true >/dev/null 2>&1
    APPEAR="dark, Reduce Motion on" uitest P5 "P5AccessibilityTests/testAppearanceAndReduceMotion"
    xcrun simctl spawn "$SIM" defaults write com.apple.Accessibility ReduceMotionEnabled -bool false >/dev/null 2>&1
    L=$(soak_left 10); (( L > 20 )) && uitest P5 "Soak" "$L"; phase_end; fi
  if want P6; then phase_start P6 "Performance, memory and privacy" 8
    uitest P6 "P6PerformanceTests"; L=$(soak_left 8); (( L > 20 )) && uitest P6 "Soak" "$L"; phase_end; fi
  if want P7; then phase_start P7 "Crash and regression" 6
    uitest P7 "P7RegressionTests"; phase_end; fi
else
  feed note "text=UI tests did not build; P2 to P7 could not run. See logs/build-tests.log."
fi
# Crash reports written since the run began.
find "$HOME/Library/Logs/DiagnosticReports" -name "Inly*" -newer "$OUT/run.json" 2>/dev/null > "$OUT/logs/crashes.txt"
finish
