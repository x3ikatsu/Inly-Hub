#!/bin/zsh
# Logic tests for pub-network-ledger. Runs InlySICore tests (no simulator).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT/InlySICore"
# Keep DerivedData off the system volume if possible; use a small folder under /tmp.
DD="${INLY_SICORE_DD:-/tmp/inly-sicore-netledger-dd}"
mkdir -p "$DD"
swift test --filter InlySICoreTests/testNetworkLedger --filter InlySICoreTests/testNetworkLiveBar --scratch-path "$DD" "$@"
