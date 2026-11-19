#!/bin/zsh
cd "$(dirname "$0")"
TEST_RUNNER_BBSI_OUT="$PWD/.look" xcodebuild test -scheme BBSI -configuration Release ENABLE_TESTABILITY=YES -destination "${INLY_SIM_DEST:-platform=iOS Simulator,name=iPhone 16 Pro}" -derivedDataPath .dd "-only-testing:BBSITests/CaptureTests/lookdevSheet()" > .look.log 2>&1
grep -E "error:|✘|passed after" .look.log | head -5
sips -Z 1000 .look/_lookdev.png --out .look/_lookdev_small.png >/dev/null
