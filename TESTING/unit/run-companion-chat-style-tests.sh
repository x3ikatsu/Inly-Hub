#!/bin/bash
# Public Inly SI chat chrome: style contract, then the view file still matches it.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-companion-chat-style"
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -o "$out" \
  "$ios/InlyHub/Hub/CompanionChatStyle.swift" "$here/CompanionChatStyleTests.swift"
"$out"; rm -f "$out"

chrome="$ios/InlyHub/Hub/CompanionChatChrome.swift"
view="$ios/InlyHub/Hub/CompanionView.swift"
fails=0
need() { if grep -qF -- "$2" "$1"; then echo "PASS call site: $3"; else echo "FAIL call site: $3"; fails=$((fails+1)); fi; }
absent() { if grep -qF -- "$2" "$1"; then echo "FAIL should be absent: $3"; fails=$((fails+1)); else echo "PASS absent: $3"; fi; }

need "$chrome" "CompanionChatStyle.placeholder" "field uses the Message Inly SI placeholder"
need "$chrome" ".fill(.ultraThinMaterial)" "input bar uses a system material"
need "$chrome" "chat.attachPopover" "popover identifier"
need "$chrome" "chat.attach.camera" "Camera row"
need "$chrome" "chat.attach.photos" "Photos row"
need "$chrome" "chat.attach.files" "Files row"
need "$chrome" "chat.mic" "mic identifier"
need "$chrome" "Dictate" "mic VoiceOver label"
need "$chrome" "CompanionChatChrome.micFill" "mic fill comes from #690008"
need "$chrome" ".foregroundStyle(.white)" "mic glyph is white"
need "$chrome" "scale(scale: 0.86, anchor: .bottomLeading)" "popover scales from the +"
need "$chrome" "return .opacity" "Reduce Motion cross-fade"
need "$chrome" "accessibilityReduceMotion" "Reduce Motion is read"
need "$chrome" "chat.bubble.inly" "Inly SI bubble identifier"
need "$chrome" "chat.bubble.reaction" "reaction identifier"
need "$chrome" "chat.statusLine" "status line identifier"
need "$chrome" "chat.timestamp" "timestamp identifier"
need "$chrome" "RoundedRectangle(cornerRadius: CompanionChatStyle.bubbleCorner" "bubble is rounded, no tail"
absent "$chrome" "Scan" "Scan is not in the public menu"
absent "$chrome" "trayAction" "public menu is not the old tray"

need "$view" ".toolbarBackground(.ultraThinMaterial, for: .navigationBar)" "header uses a system material"
need "$view" "CompanionPublicComposer(" "public composer is the pill"
need "$view" "CompanionInlyBubble" "Inly SI replies use the grey bubble"
need "$view" "CompanionStatusLine" "notices and status have no bubble"
need "$view" "CompanionMorphButton" "line-to-arrow morph stays"
need "$view" "inlyRightMargin" "Inly SI bubbles keep a right margin"
need "$ios/InlyHub/Hub/CompanionMorphButton.swift" "InlyCrimson.brand" "morph stays #690008"
need "$ios/InlyHub/Hub/SheetBackdrop.swift" "gradient" "sheet gradient-over-blur stays"

[[ $fails == 0 ]] && echo "CALL SITES PASS" || { echo "CALL SITES FAIL ($fails)"; exit 1; }
