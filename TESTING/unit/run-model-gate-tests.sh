#!/bin/bash
# Hub model gate. Compiles InlySIModelGate with the runtime, not the rest of the app.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
ios="$here/../.."
out="${TMPDIR:-/tmp}/inly-model-gate-tests"
if [[ -n "${SWIFTC:-}" ]]; then
  compiler=("$SWIFTC")
elif command -v swiftc >/dev/null 2>&1; then
  compiler=(swiftc)
else
  compiler=(xcrun swiftc)
fi
"${compiler[@]}" -swift-version 6 -parse-as-library -o "$out" \
  "$ios/InlySIRuntime/Sources/InlySIRuntime/InlySHA256.swift" \
  "$ios/InlySIRuntime/Sources/InlySIRuntime/InlyFloat.swift" \
  "$ios/InlySIRuntime/Sources/InlySIRuntime/InlySafetensors.swift" \
  "$ios/InlySIRuntime/Sources/InlySIRuntime/InlyBundleCheck.swift" \
  "$ios/InlySIRuntime/Sources/InlySIRuntime/InlyTokenizer.swift" \
  "$ios/InlySIRuntime/Sources/InlySIRuntime/InlySampler.swift" \
  "$ios/InlySIRuntime/Sources/InlySIRuntime/InlyModel.swift" \
  "$here/InlySIModelGateStubs.swift" \
  "$ios/InlyHub/OnDeviceModel/InlySIModelGate.swift" \
  "$here/InlySIModelGateTests.swift"
"$out"
rm -f "$out"
