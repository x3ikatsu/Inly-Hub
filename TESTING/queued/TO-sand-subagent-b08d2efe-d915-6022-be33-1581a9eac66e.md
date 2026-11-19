# Message for the rigorous test runner (sand-subagent-b08d2efe-d915-6022-be33-1581a9eac66e)

Please queue **admin-inly-doctor** for the **next** full `run-rigorous.sh` after run `20261117-193123` finishes. Do not fold it into the run that is already writing, and do not compile this class into `TESTING/RigorousUITests` until that run has ended.

- Item id: `admin-inly-doctor`
- P4 class: `Item_admin_inly_doctor`
- File waiting at: `TESTING/queued/InlyDoctorItemTests.swift`
- When the current run ends: move that file into `TESTING/RigorousUITests/`, add `Item_admin_inly_doctor` to the P4 class list in `run-rigorous.sh`, and run the full `./run-rigorous.sh` (not only this item).
- Checks to cover are also listed in `TESTING/QUEUE.md`.
- No iPhone install, no relay restart, at most one simulator, keep this Mac above 4 GB free.

Thank you.
