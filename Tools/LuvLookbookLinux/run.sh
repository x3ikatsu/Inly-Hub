#!/bin/bash
# hub-restore-nav-luv: LUV concept pages + public nav rules, on Linux (or any Swift 6.2 toolchain) without Xcode.
# 1) The 8 LUV JPGs in the asset catalog are byte-identical to Marketing's build-ready set (luv-assets.sha256).
# 2) A throwaway SwiftPM package (MainActor default isolation, like the app) compiles LuvLookbookCatalog.swift,
#    HubNavPolicy.swift and HubTab (copied from Theme.swift) and runs LuvLookbookTests.swift against them; the tests
#    also read the JPEG headers and a few source lines. No network, nothing outside $OUT.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
OUT="${OUT:-${TMPDIR:-/tmp}/inly-luv-lookbook-linux}"
SWIFT="${SWIFT:-swift}"
sha() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }

echo "== asset bytes"
fail=0
while read -r want name; do
  f=$(ls "$root"/InlyHub/Assets.xcassets/LuvLookbook/*.imageset/"$name" 2>/dev/null | head -1 || true)
  if [ -z "$f" ]; then echo "MISSING $name"; fail=1; continue; fi
  got=$(sha "$f" | awk '{print $1}')
  if [ "$got" != "$want" ]; then echo "CHANGED $name"; fail=1; else echo "ok $name"; fi
done < "$here/luv-assets.sha256"
[ "$fail" = 0 ] || { echo "asset bytes: FAIL"; exit 1; }

rm -rf "$OUT"; mkdir -p "$OUT/Sources/LuvCore" "$OUT/Tests/LuvCoreTests"
cp "$root/InlyHub/Hub/LuvLookbookCatalog.swift" "$root/InlyHub/Hub/HubNavPolicy.swift" "$OUT/Sources/LuvCore/"
# HubTab, verbatim from Theme.swift (it is plain Swift; Theme.swift itself needs SwiftUI).
{ echo "import Foundation"; awk '/^enum HubTab: /{p=1} p{print} p&&/^}/{exit}' "$root/InlyHub/Hub/Theme.swift"; } > "$OUT/Sources/LuvCore/HubTab.swift"
grep -q "case luv, home, her" "$OUT/Sources/LuvCore/HubTab.swift" || { echo "HubTab not found in Theme.swift"; exit 1; }
cp "$here/LuvLookbookTests.swift" "$OUT/Tests/LuvCoreTests/"
cat > "$OUT/Package.swift" <<'PKG'
// swift-tools-version:6.2
import PackageDescription
let settings: [SwiftSetting] = [.swiftLanguageMode(.v6), .defaultIsolation(MainActor.self)]
let package = Package(
    name: "LuvCore",
    targets: [
        .target(name: "LuvCore", swiftSettings: settings),
        .testTarget(name: "LuvCoreTests", dependencies: ["LuvCore"], swiftSettings: settings),
    ]
)
PKG
export INLY_HUB_ROOT="$root"
cd "$OUT" && "$SWIFT" test 2>&1
