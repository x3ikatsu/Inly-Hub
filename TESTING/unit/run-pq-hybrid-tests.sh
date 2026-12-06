#!/bin/bash
# Hybrid X25519 + ML-KEM-768 tests (inly-comsec/v2 + Inly Sync v2 draft) on the Mac. CryptoKit ML-KEM needs macOS 26+.
# Cross-check: INLY_PQ_EXPORT=/tmp/pq.json TESTING/unit/run-pq-hybrid-tests.sh &&
#   python3 TESTING/unit/vectors/make_pq_hybrid_vectors.py --verify-swift /tmp/pq.json   (pyca/cryptography 48+)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-pq-hybrid-tests"
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -D DEBUG -target "$(uname -m)-apple-macos26.0" -o "$out" \
  "$ios/InlyHub/Hub/InlySettingsKey.swift" "$ios/InlyHub/Hub/COMSEC/InlyComsecCrypto.swift" \
  "$ios/InlyHub/Hub/COMSEC/InlyHybridKEM.swift" \
  "$ios/InlyHub/Hub/COMSEC/InlyComsecHybrid.swift" \
  "$ios/InlyHub/Hub/COMSEC/InlyPQRoute.swift" "$ios/InlyHub/Hub/COMSEC/InlyPQRouteSession.swift" "$ios/Shared/sync-protocol/InlySyncPQ.swift" \
  "$here/InlyPQHybridTests.swift"
INLY_PQ_VECTORS="$here/vectors" "$out"
