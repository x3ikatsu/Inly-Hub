#!/bin/bash
# Builds InlyLocalFileSlicer + InlyHubFileTools XCTests for the iOS simulator and runs them inside the booted
# simulator via simctl spawn (real PDFKit, AVFoundation, CryptoKit, file protection). Never touches a physical iPhone.
# Same flags as InlyHub: Swift 6, default MainActor isolation, MemberImportVisibility. Output is a few MB in $TMPDIR.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
sim="${1:-booted}"
out="${TMPDIR:-/tmp}/inly-file-slicer-sim-tests"
sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
plat="$(xcrun --sdk iphonesimulator --show-sdk-platform-path)/Developer"
xcrun --sdk iphonesimulator swiftc -swift-version 6 -default-isolation MainActor -parse-as-library \
  -enable-upcoming-feature MemberImportVisibility \
  -target arm64-apple-ios27.0-simulator -sdk "$sdk" \
  -F "$plat/Library/Frameworks" -I "$plat/usr/lib" -L "$plat/usr/lib" \
  -Xlinker -rpath -Xlinker "$plat/Library/Frameworks" -Xlinker -rpath -Xlinker "$plat/usr/lib" \
  -o "$out" \
  "$ios/InlyHub/Hub/COMSEC/InlyComsecCrypto.swift" \
  "$ios/InlyHub/Hub/FileSlicing/InlyLocalFileSlicer.swift" \
  "$ios/InlyHub/Hub/FileSlicing/InlyHubFileTools.swift" \
  "$here/InlyLocalFileSlicerTests.swift" "$here/InlyHubFileToolsTests.swift" "$here/InlyFileSlicerTestMain.swift"
status=0
xcrun simctl spawn "$sim" "$out" || status=$?
rm -f "$out"
exit $status
