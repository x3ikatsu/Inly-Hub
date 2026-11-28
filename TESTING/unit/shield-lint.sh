#!/usr/bin/env bash
# InlyShield bypass lint: every gated decision in the Hub must go through InlyShield.
# Runs anywhere (grep only). Exit 1 if any call site skips the shield.
set -euo pipefail
cd "$(dirname "$0")/../../InlyHub/Hub"
fail=0
check() { # pattern, allowed files (regex)
  local hits
  hits=$(grep -rnE "$1" --include='*.swift' . | grep -vE "$2" || true)
  if [ -n "$hits" ]; then echo "BYPASS ($1):"; echo "$hits"; fail=1; fi
}
# Decisions only inside the shield (and each policy's own self-test).
check 'CompanionToolPolicy\.decide\(' '^\./(InlyShield|CompanionToolPolicy)\.swift:'
check 'MusicGate\.decide\(' '^\./(InlyShield|MusicMoodEngine)\.swift:'
check 'InlyAccessStore\.allows\(' '^\./(InlyShield|AccessControl)\.swift:'
check 'BugWatchEngine\.redact\(' '^\./BugWatchEngine\.swift:'
check 'InlyHardening\.(validateDeepLink|validateHealthValue|loadBoundedJSON)\(' '^\./(InlyShield|InlyHardening)\.swift:'
# Photos: Apple's limited picker only; never ask for the whole library.
check 'PHPhotoLibrary\.(requestAuthorization|authorizationStatus)|PHAsset\.fetchAssets' '^$'
# Photo text (Vision) must ask the shield first.
if grep -q 'RecognizeTextRequest()' MediaDescriber.swift && ! grep -q 'InlyShield.photoTextAllowed' MediaDescriber.swift; then
  echo "BYPASS: MediaDescriber reads photo text without InlyShield"; fail=1
fi
# Network: one session factory. Only InlyRelayProxy creates URLSessions or sets a proxy (GB-48), and the relay
# route is decided by InlyShield (relayRoute).
check 'URLSession\(configuration' '^\./(InlyRelayProxy|InlyNetwork)\.swift:'
check 'proxyConfigurations' '^\./InlyRelayProxy\.swift:'
if grep -q 'proxyConfigurations' InlyRelayProxy.swift && ! grep -q 'InlyShield.check(.relayRoute' InlyRelayProxy.swift; then
  echo "BYPASS: InlyRelayProxy sets a proxy without InlyShield"; fail=1
fi
[ $fail -eq 0 ] && echo "InlyShield lint: OK (no bypasses)"
exit $fail
