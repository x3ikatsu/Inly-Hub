#!/bin/bash
# Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
# Verify gate for the Inly Admin change pipeline. The relay runs a COPY of this script taken from the base tree,
# against a patched working copy. A patch can never edit this file or the evals it runs.
#   verify-gate.sh <working-copy ios/> <out dir> <simulator UDID>
# Writes <out>/gate.json {build, eval, smoke, evalSummary} and up to 4 JPEG screenshots. Exit 0 only if all pass.
set -uo pipefail
W="$1"; OUT="$2"; UDID="$3"
GATE_DIR="$(cd "$(dirname "$0")" && pwd)"
CHECKS="$(cd "$GATE_DIR/.." && pwd)"   # the base copy of Tools/
build=false; eval_ok=false; smoke=false; summary="not run"
json() { printf '{"build":%s,"eval":%s,"smoke":%s,"evalSummary":"%s"}\n' "$build" "$eval_ok" "$smoke" "${summary//\"/\'}" > "$OUT/gate.json"; }
trap json EXIT

echo "== build for simulator"
DD="$OUT/dd"
if nice -n 10 xcodebuild -project "$W/InlyHub.xcodeproj" -scheme InlyHub -configuration Debug \
     -sdk iphonesimulator -destination "id=$UDID" -derivedDataPath "$DD" \
     CODE_SIGNING_ALLOWED=NO -quiet build > "$OUT/build.log" 2>&1; then
  build=true
else
  echo "build failed"; tail -40 "$OUT/build.log"
fi

echo "== CompanionEval (base copy of the checks, patched sources)"
mkdir -p "$OUT/evaltmp"
EV="$OUT/evaltree"; rm -rf "$EV"; mkdir -p "$EV/Tools" "$EV/InlyHub"
cp -R "$CHECKS/CompanionEval" "$EV/Tools/CompanionEval"
ln -s "$W/InlyHub/Hub" "$EV/InlyHub/Hub"
if COMPANION_EVAL_OUT="$OUT/eval-results.txt" TMPDIR="$OUT/evaltmp/" nice -n 10 bash "$EV/Tools/CompanionEval/run.sh" > "$OUT/eval.log" 2>&1; then
  summary="$(grep -E '^Companion evals:' "$OUT/eval-results.txt" | tail -1)"
  if [[ -n "$summary" ]] && ! grep -qE ' [1-9][0-9]* failed' "$OUT/eval-results.txt"; then eval_ok=true; fi
else
  summary="eval runner failed: $(tail -3 "$OUT/eval.log" | tr '\n' ' ')"
fi
echo "$summary"

if $build; then
  echo "== smoke flows on the simulator"
  APP="$(find "$DD/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name 'InlyHub.app' | head -1)"
  BOOTED_HERE=false
  if ! xcrun simctl list devices booted | grep -q "$UDID"; then xcrun simctl boot "$UDID" && BOOTED_HERE=true; xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1; fi
  xcrun simctl install "$UDID" "$APP"
  ok=0
  for flow in "1-home|-inlyOpen home" "2-calm|-inlyStartCalm YES" "3-chat|-inlyOpen chat" "4-settings|-inlyOpen settings"; do
    name="${flow%%|*}"; extra="${flow#*|}"
    xcrun simctl terminate "$UDID" com.inly.hub >/dev/null 2>&1
    # shellcheck disable=SC2086
    out="$(xcrun simctl launch "$UDID" com.inly.hub -inlySkipLaunch YES -inlySkipLock YES $extra 2>&1)"
    pid="${out##*: }"
    if [[ "$pid" =~ ^[0-9]+$ ]]; then
      sleep 10
      if kill -0 "$pid" 2>/dev/null; then
        xcrun simctl io "$UDID" screenshot --type=png "$OUT/$name.png" >/dev/null 2>&1 && \
          sips -s format jpeg -s formatOptions 70 -Z 900 "$OUT/$name.png" --out "$OUT/$name.jpg" >/dev/null 2>&1 && ok=$((ok+1))
      else
        echo "app not running after $name"
      fi
    fi
  done
  xcrun simctl terminate "$UDID" com.inly.hub >/dev/null 2>&1
  [[ $ok -eq 4 ]] && smoke=true
  echo "smoke: $ok/4 flows"
  $BOOTED_HERE && xcrun simctl shutdown "$UDID"
fi
rm -rf "$DD/Build/Intermediates.noindex" "$OUT/evaltmp" 2>/dev/null
$build && $eval_ok && $smoke
