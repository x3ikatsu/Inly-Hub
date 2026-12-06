# WeeklyCheckInEval

Logic tests for Monday Bloodbook check-in timing. Do not run `run.sh` while this Mac has under 4 GB free.

- `check-drift.sh` — the InlySICore and Hub copies of `WeeklyCheckInTiming.swift` must be identical.
- `run.sh` — drift check, then `swiftc` of the timing file plus `main.swift` into `/tmp/inly-weekly-checkin-eval` (does not touch `/tmp/inly-living-art-dd`).
