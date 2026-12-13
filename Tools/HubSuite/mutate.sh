#!/bin/bash
# Break-it-on-purpose checks for the Hub suite.
# Each mutation is applied only to a throwaway copy of sources (never the repo).
# The new suite must fail, the same way the old tests caught the break.
# Usage: SWIFT=... ./Tools/HubSuite/mutate.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
SWIFT="${SWIFT:-/workspace/swift-toolchain/swift-6.2.3-RELEASE-debian12/usr/bin/swift}"
base_out="${TMPDIR:-/tmp}/inly-hub-suite-mutate"
mkdir -p "$base_out"
failed=0
passed_ok=0

run_mut() {
  local name="$1"
  local py="$base_out/$name.mutate.py"
  cat > "$py"
  local out="$base_out/$name"
  echo "===== MUTATION $name ====="
  set +e
  env SWIFT="$SWIFT" OUT="$out" HUBSUITE_MUTATE_PY="$py" "$here/run.sh" > "$out.log" 2>&1
  local ec=$?
  set -e
  if grep -qE "Test Case .* failed|Executed [0-9]+ tests, with [1-9][0-9]* failure|✘ Test " "$out.log"; then
    echo "CAUGHT $name (exit $ec)"
    rg -n "failed \(|Test Case '.*' failed|✘ Test |Executed .+ failure" "$out.log" | head -8 || true
    passed_ok=$((passed_ok + 1))
  else
    echo "MISS $name: expected a test failure (exit $ec)"
    tail -30 "$out.log"
    failed=$((failed + 1))
  fi
}

run_mut "hold-delay" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/HubNavPolicy.swift"
text = p.read_text()
old = "publicHoldDelay: Double = 0.15"
assert old in text, "anchor missing: hold delay"
p.write_text(text.replace(old, "publicHoldDelay: Double = 0.30", 1))
PY

run_mut "first-pin-range" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/BBSIHunt.swift"
text = p.read_text()
old = "firstPinRange: ClosedRange<Int> = 67...186"
assert old in text, "anchor missing: first pin range"
p.write_text(text.replace(old, "firstPinRange: ClosedRange<Int> = 1...186", 1))
PY

run_mut "flash-hz" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/BBSIHunt.swift"
text = p.read_text()
old = "reduce ? 0.5 : min(0.6 + 1.8 * smooth(0.5, 1.0, p), maxFlashHz)"
assert old in text, "anchor missing: flashHz"
p.write_text(text.replace(old, "reduce ? 0.5 : 5.0", 1))
PY

run_mut "leave-pace-on-final-excl" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/InlyPaceVault.swift"
text = p.read_text()
old = """            if !finalExcluded {
                removeItems(url, tmp)
                restorePrevious()
                return false
            }"""
assert old in text, "anchor missing: finalExcluded"
p.write_text(text.replace(old, """            if !finalExcluded {
                // MUTATED: leave the file in place
                return true
            }""", 1))
PY

run_mut "no-switch-off-wipe" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/InlyOptInSharing.swift"
text = p.read_text()
old = """            state.queue.removeAll(keepingCapacity: false)
            state.days.removeAll(keepingCapacity: false)
            #if !INLY_ADMIN
            _ = InlyPaceVault.wipe(base: paceBase)
            #endif"""
assert old in text, "anchor missing: switch-off wipe"
p.write_text(text.replace(old, """            state.queue.removeAll(keepingCapacity: false)
            state.days.removeAll(keepingCapacity: false)
            #if !INLY_ADMIN
            // MUTATED: no wipe
            #endif""", 1))
PY

run_mut "pace-in-payload" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/InlyOptInSharing.swift"
text = p.read_text()
old = """        }
        return out
    }

    func thumbMap(_ counts: [InlyOptInReplyType: Int]) -> [String: Int] {"""
assert old in text, "anchor missing: serialize return"
p.write_text(text.replace(old, """        }
        out["texting_pace"] = 123
        return out
    }

    func thumbMap(_ counts: [InlyOptInReplyType: Int]) -> [String: Int] {""", 1))
PY

run_mut "keep-id-on-off" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/InlyOptInSharing.swift"
text = p.read_text()
old = """            rememberFormerIdLocked()
            state.enabled = false
            state.installId = nil"""
assert old in text, "anchor missing: drop install id"
p.write_text(text.replace(old, """            rememberFormerIdLocked()
            state.enabled = false
            // MUTATED: keep install id""", 1))
PY

run_mut "pace-while-off" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/InlyOptInSharing.swift"
text = p.read_text()
old = """    func recordLocalTextingPace(ms: Int) {
        guard InlyOptInRecordGuard.allowsRecording else { return }
        lock.lock(); defer { lock.unlock() }
        guard state.enabled else { return }"""
assert old in text, "anchor missing: pace off check"
p.write_text(text.replace(old, """    func recordLocalTextingPace(ms: Int) {
        guard InlyOptInRecordGuard.allowsRecording else { return }
        lock.lock(); defer { lock.unlock() }
        // MUTATED: no off check""", 1))
PY

run_mut "mind-memory-soft-forget" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/InlyMindMemoryStore.swift"
text = p.read_text()
old = """        ledger.items.removeAll { ids.contains($0.id) }
        guard persist(ledger) else { return .failed }"""
assert old in text, "anchor missing: hard forget"
p.write_text(text.replace(old, """        // MUTATED: hidden from the answer, but the sealed file keeps the item""", 1))
PY

run_mut "mind-memory-forget-all-no-confirm" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/InlyMindMemoryIntent.swift"
text = p.read_text()
old = """            pending = .forgetAll
            return .confirmForgetAll(count: items.count)"""
assert old in text, "anchor missing: forget_all confirm"
p.write_text(text.replace(old, """            return confirmForgetAll()  // MUTATED: wipes without asking""", 1))
PY

run_mut "russian-crisis-unhooked" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/CompanionCrisis.swift"
text = p.read_text()
old = "if !hit, RussianSafety.crisis(raw) { hit = true }"
assert old in text, "anchor missing: russian crisis hook"
p.write_text(text.replace(old, "", 1))
PY

run_mut "russian-lookalikes-ignored" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/InlyRussianSafety.swift"
text = p.read_text()
old = "w = String(w.map { lookAlike[$0] ?? $0 })"
assert old in text, "anchor missing: look-alike folding"
p.write_text(text.replace(old, "w = String(w)", 1))
PY

run_mut "russian-translit-off" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/InlyRussianSafety.swift"
text = p.read_text()
old = "w = translit(w)"
assert old in text, "anchor missing: transliteration"
p.write_text(text.replace(old, "w = String(w)", 1))
PY

run_mut "russian-shown-in-public" <<'PY'
from pathlib import Path
import os
p = Path(os.environ["OUT"]) / "Sources/HubSuiteCore/InlyLocalization.swift"
text = p.read_text()
old = "if resolved.hasPrefix(\"ru\"), !russianEnabled { return \"en\" }"
assert old in text, "anchor missing: russian gate"
p.write_text(text.replace(old, "", 1))
PY

echo
echo "Mutations caught: $passed_ok"
echo "Mutations missed or unclear: $failed"
[ "$failed" -eq 0 ]
