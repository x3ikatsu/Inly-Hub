#!/bin/zsh
# usage: .pc.sh <srcroot> <tag> [only]
cd "$(dirname "$0")"
S=$1/Sources/BBSI
mkdir -p .look/pc
swiftc -O -parse-as-library -default-isolation MainActor -swift-version 6 -o .look/pc/pc-$2 \
  $S/BBSIParams.swift $S/BBSISim.swift $S/BBSITimeline.swift $S/BBSIRenderCore.swift $S/BBSIShaders.swift $S/BBSIStretch.swift Tools/polishcompare/main.swift 2>&1 | grep -E "error" | head
./.look/pc/pc-$2 .look/pc $2 $3
