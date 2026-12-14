#!/bin/bash
# Inly Hub suite (Linux / any Swift 6.2 toolchain, no Xcode).
# One remodelable suite: Lookbook + nav, Bloodbook pin-hunt, opt-in sharing, online squares.
# Add a new section (when Zoey evolves) in HubSuiteLinuxTests.swift and, if needed, copy its
# pure-logic sources into Sources/HubSuiteCore below. Do not delete research records or logs.
#
# Usage: SWIFT=... OUT=... ./Tools/HubSuite/run.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
OUT="${OUT:-${TMPDIR:-/tmp}/inly-hub-suite-linux}"
if [ -z "${SWIFT:-}" ]; then
  if [ -x /workspace/swift-toolchain/swift-6.2.3-RELEASE-debian12/usr/bin/swift ]; then
    SWIFT=/workspace/swift-toolchain/swift-6.2.3-RELEASE-debian12/usr/bin/swift
  else
    SWIFT=swift
  fi
fi

extract() {
  # $1 repo-relative path → $2 dest
  local rel="$1" dest="$2"
  if [ -f "$root/$rel" ]; then
    cp "$root/$rel" "$dest"
    return
  fi
  # Opt-in sources live on cursor/hub-opt-in-sharing until that work is merged.
  if git -C "$root" show "cursor/hub-opt-in-sharing:$rel" > "$dest" 2>/dev/null; then
    return
  fi
  echo "missing source: $rel" >&2
  exit 1
}

rm -rf "$OUT"
mkdir -p "$OUT/Sources/HubSuiteCore" "$OUT/Tests/HubSuiteTests" "$OUT/hub-root"

cp "$root/InlyHub/Hub/LuvLookbookCatalog.swift" "$root/InlyHub/Hub/HubNavPolicy.swift" "$root/InlyAdmin/InlyAdmin/AdminNavPolicy.swift" "$root/InlyHub/Hub/InlyBrandText.swift" "$root/InlyHub/Hub/ZoeyVoiceLevel.swift" "$root/InlyHub/Hub/BloodbookTapeVersion.swift" "$root/InlyHub/Hub/BBSI/BBSITapeLook.swift" "$root/InlyHub/Hub/BBSI/BBSITapeRain.swift" "$root/InlyHub/Hub/InlyShareModel.swift" "$root/InlyHub/Hub/InlySessionsShareModel.swift" "$root/InlyHub/Hub/InlyWrappedModel.swift" "$root/InlyHub/Hub/InlyWrappedFiles.swift" "$root/InlyHub/Hub/COMSEC/InlyPQRoute.swift" "$root/InlyHub/Hub/FeedV6/HubV6Policy.swift" "$OUT/Sources/HubSuiteCore/"
{ echo "import Foundation"; awk '/^enum HubTab: /{p=1} p{print} p&&/^}/{exit}' "$root/InlyHub/Hub/Theme.swift"; } > "$OUT/Sources/HubSuiteCore/HubTab.swift"
grep -q "case luv, home, her" "$OUT/Sources/HubSuiteCore/HubTab.swift" || { echo "HubTab not found in Theme.swift"; exit 1; }
cp "$root/Hub/BBSI/Sources/BBSI/BBSIHunt.swift" "$OUT/Sources/HubSuiteCore/"
# CONCEPT liquid glass feed nav: display corner table and the concentric panel math (Ry via Marketing, 13 Dec 2026).
cp "$root/InlyHub/Hub/InlyDisplayCorners.swift" "$OUT/Sources/HubSuiteCore/"
cp "$root/InlyHub/Hub/BloodbookOnlineCore.swift" "$OUT/Sources/HubSuiteCore/"
# Bloodbook realism pass: the film grade / one-red clamp, exposure and drift math (pure Swift + generated MSL).
cp "$root/InlyHub/Hub/BBSI/BBSIFilm.swift" "$OUT/Sources/HubSuiteCore/"
cp "$root/InlyHub/Hub/BBSI/BBSIArch.swift" "$OUT/Sources/HubSuiteCore/"
cp "$root/InlyHub/Hub/BBSI/BBSIAtmos.swift" "$OUT/Sources/HubSuiteCore/"
cp "$root/InlyHub/Hub/BBSI/BBSIFigures.swift" "$OUT/Sources/HubSuiteCore/"
cp "$root/InlyHub/Hub/BBSI/BBSIAffection.swift" "$OUT/Sources/HubSuiteCore/"
cp "$root/InlyHub/Hub/BBSI/BBSIIBL.swift" "$OUT/Sources/HubSuiteCore/"
# Zoey's sealed memory: store, hard forget and the six-label model hook (pure Foundation).
cp "$root/InlyHub/Hub/InlyMindMemory/InlyMindMemoryStore.swift" "$root/InlyHub/Hub/InlyMindMemory/InlyMindMemoryIntent.swift" "$root/InlyHub/Hub/InlyMindMemory/InlyMindMemoryPurge.swift" "$root/InlyHub/Hub/InlyMindMemory/InlyMindMemoryLR.swift" "$OUT/Sources/HubSuiteCore/"
# Mind fluid (v6 native port, CONCEPT, not wired into Home): Mind's dot colours. Ry, 13 Dec 2026.
if [ -f "$root/InlyHub/Hub/Mind/InlyMindFluidSim.swift" ]; then
  cp "$root/InlyHub/Hub/Mind/InlyMindFluidSim.swift" "$OUT/Sources/HubSuiteCore/"
fi
# Mind cloud's dynamic dot count (pure Foundation).
if [ -f "$root/InlyHub/Hub/Mind/InlyMindDotBudget.swift" ]; then
  cp "$root/InlyHub/Hub/Mind/InlyMindDotBudget.swift" "$OUT/Sources/HubSuiteCore/"
fi

# Opt-in sharing is optional here. When its two sources exist (merged, or on cursor/hub-opt-in-sharing) the opt-in
# tests run too (HUBSUITE_OPTIN); on a branch without them the suite still builds and runs on its own, and those
# tests are left out rather than faked. Nothing from another branch is ever written into the working tree.
OPTIN=0
if { [ -f "$root/InlyHub/Hub/InlyOptIn/InlyOptInSharing.swift" ] && [ -f "$root/InlyHub/Hub/InlyLayer/InlyPaceVault.swift" ]; } || \
   { git -C "$root" cat-file -e "cursor/hub-opt-in-sharing:InlyHub/Hub/InlyOptIn/InlyOptInSharing.swift" 2>/dev/null && \
     git -C "$root" cat-file -e "cursor/hub-opt-in-sharing:InlyHub/Hub/InlyLayer/InlyPaceVault.swift" 2>/dev/null; }; then
  extract "InlyHub/Hub/InlyOptIn/InlyOptInSharing.swift" "$OUT/Sources/HubSuiteCore/InlyOptInSharing.swift"
  extract "InlyHub/Hub/InlyLayer/InlyPaceVault.swift" "$OUT/Sources/HubSuiteCore/InlyPaceVault.swift"
  OPTIN=1
else
  echo "note: opt-in sharing sources not on this branch; running HubSuite without the opt-in section" >&2
fi
# Safety checks (English + Russian): crisis, racism, authority claims, memory-note directives.
cp "$root/InlyHub/Hub/CompanionCrisis.swift" "$root/InlyHub/Hub/CompanionRacism.swift" "$root/InlyHub/Hub/CompanionUntrusted.swift" "$root/InlyHub/Hub/MemoryNoteRules.swift" "$root/InlyHub/Hub/InlyRussianSafety.swift" "$root/InlyHub/Hub/InlyLocalization.swift" "$OUT/Sources/HubSuiteCore/"
cp "$here/HubSuiteLinuxTests.swift" "$OUT/Tests/HubSuiteTests/"
cp "$here/HubSuiteRussianSafetyTests.swift" "$OUT/Tests/HubSuiteTests/"

# Shadow hub root so source-scan tests see the real tree plus extracted opt-in files,
# without writing those files into the working tree.
mkdir -p "$OUT/hub-root"
for item in "$root"/*; do
  base="$(basename "$item")"
  [ "$base" = "InlyHub" ] && continue
  ln -s "$item" "$OUT/hub-root/$base"
done
mkdir -p "$OUT/hub-root/InlyHub"
for item in "$root/InlyHub"/*; do
  base="$(basename "$item")"
  [ "$base" = "Hub" ] && continue
  ln -s "$item" "$OUT/hub-root/InlyHub/$base"
done
mkdir -p "$OUT/hub-root/InlyHub/Hub"
for item in "$root/InlyHub/Hub"/*; do
  base="$(basename "$item")"
  [ "$base" = "InlyOptIn" ] || [ "$base" = "InlyLayer" ] && continue
  ln -s "$item" "$OUT/hub-root/InlyHub/Hub/$base"
done
if [ -d "$root/InlyHub/Hub/InlyOptIn" ]; then
  mkdir -p "$OUT/hub-root/InlyHub/Hub/InlyOptIn"
  for item in "$root/InlyHub/Hub/InlyOptIn"/*; do
    [ -e "$item" ] || continue
    ln -s "$item" "$OUT/hub-root/InlyHub/Hub/InlyOptIn/$(basename "$item")"
  done
else
  mkdir -p "$OUT/hub-root/InlyHub/Hub/InlyOptIn"
fi
if [ -d "$root/InlyHub/Hub/InlyLayer" ]; then
  mkdir -p "$OUT/hub-root/InlyHub/Hub/InlyLayer"
  for item in "$root/InlyHub/Hub/InlyLayer"/*; do
    [ -e "$item" ] || continue
    ln -s "$item" "$OUT/hub-root/InlyHub/Hub/InlyLayer/$(basename "$item")"
  done
else
  mkdir -p "$OUT/hub-root/InlyHub/Hub/InlyLayer"
fi
if [ "$OPTIN" = 1 ]; then
  cp "$OUT/Sources/HubSuiteCore/InlyOptInSharing.swift" "$OUT/hub-root/InlyHub/Hub/InlyOptIn/InlyOptInSharing.swift"
  cp "$OUT/Sources/HubSuiteCore/InlyPaceVault.swift" "$OUT/hub-root/InlyHub/Hub/InlyLayer/InlyPaceVault.swift"
fi

# Optional mutation hook used by mutate.sh (applied to copied sources only, never the repo).
if [ -n "${HUBSUITE_MUTATE_PY:-}" ]; then
  python3 "$HUBSUITE_MUTATE_PY"
fi

OPTIN_DEFINE=""
[ "$OPTIN" = 1 ] && OPTIN_DEFINE=', .define("HUBSUITE_OPTIN")'
cat > "$OUT/Package.swift" <<PKG
// swift-tools-version:6.2
import PackageDescription
let settings: [SwiftSetting] = [.swiftLanguageMode(.v6)$OPTIN_DEFINE]
let package = Package(
    name: "HubSuite",
    targets: [
        .target(name: "HubSuiteCore", swiftSettings: settings),
        .testTarget(name: "HubSuiteTests", dependencies: ["HubSuiteCore"], swiftSettings: settings),
    ]
)
PKG

export INLY_HUB_ROOT="$OUT/hub-root"
cd "$OUT" && "$SWIFT" test 2>&1
