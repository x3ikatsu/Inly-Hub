#!/bin/zsh
cd "$(dirname "$0")"
S=Sources/BBSI
swiftc -O -parse-as-library -default-isolation MainActor -swift-version 6 -o .look/lookdev \
  $S/BBSIParams.swift $S/BBSISim.swift $S/BBSITimeline.swift $S/BBSIRenderCore.swift $S/BBSIShaders.swift $S/BBSIStretch.swift Tools/lookdev/main.swift 2>&1 | grep -E "error" | head
./.look/lookdev .look/ld.png && sips -Z 1800 .look/ld.png --out .look/ld_small.png >/dev/null
