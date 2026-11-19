# admin-test-run-live-activity — Test run ETA, Live Activity, finish alert and screenshots (Admin only)

Ry, 18 Nov 2026 (America/New_York):
- t658u: "give me an estimated time, this should also be present in the admin app"
- t659u: a lock-screen Live Activity for test runs and similar jobs in Inly Admin, "a lot more informative; no matter how cluttered"
- t661u: "push it in-app images ones finished, this should be reflected in the admin app too"

Admin only. Nothing here is compiled into the public app (checked: the InlyHub build has no TestRunAttributes or TestRunLiveActivity symbols). It was built and tried on the simulator only. On the iPhone it needs the big push, and the relay brings the numbers over.

## What changed
- **Live ETA.** `TESTING/tools/live_status.py` (new) writes `reports/live/status.json` and `<run>/status.json` every 10 s while a run is going. The ETA uses each class's median time from earlier runs plus 35 s of start-up per class. When a class has no history it falls back to `phase-times.txt`. It is then scaled by this run's pace so far, clamped to 0.6–1.8×. It shows the time left, the finish time in ET and a low–high range, and is always labeled "Estimate". `run-rigorous.sh` starts it after run-start and writes one last status after run-end.
- **Tests screen and Live feed.** A new `RunETACard` (ids `tests.eta`, `tests.eta.value`) appears at the top of Tests and in Live feed. It shows the phase, the current test, pass/fail/pending with a progress bar, time left and finish time (ET), free memory % and free disk GB, the latest failure, the run id and the estimate note. Before the first status arrives, the old plan bar is labeled "(plan, not an estimate yet)".
- **Live Activity and Dynamic Island.** `Shared/TestRun/TestRunAttributes.swift` and `InlyHubWidgets/TestRunLiveActivity.swift` are both behind `#if INLY_ADMIN`. The lock screen shows every field above plus a countdown. The Dynamic Island has expanded, compact and minimal views. `TestRunLiveController` polls every 5 s, starts or updates one activity per run, ends activities from older runs, and ends the current one when the run ends.
- **Finish alert.** One local notification per run: "N passed · N failed · N pending · run X" plus the last failure, with a screenshot thumbnail (the latest failure screen, scaled to 600 px).
- **Screenshots in results.** Every test row in Tests now shows a thumbnail: the failure screen if the test failed, otherwise its last step. The per-step screenshots in the test detail are unchanged. Pass screenshots are kept in `reports/<run>/steps/`.

## Files
TESTING/tools/live_status.py (new), TESTING/run-rigorous.sh, Shared/TestRun/TestRunAttributes.swift (new), InlyHubWidgets/TestRunLiveActivity.swift (new), InlyHubWidgets/InlyHubWidgets.swift, InlyAdmin/InlyAdmin/AdminPipeline/TestRunner/RunLiveStatus.swift (new), TestRunnerStore.swift, TestRunnerView.swift, LiveFeedView.swift.

## Privacy and permissions
- Asks for notification permission the first time Tests opens. Local notifications only, no push server.
- Status files stay on the Mac and in the app container. Nothing leaves the device.

## Risks
- The ETA is an estimate and swings on a hot, Low Power Mac.
- If Live Activities are turned off in Settings, the Tests screen still shows the same numbers.

## How to test
Start a run, open Inly Admin › Tests on the simulator, then lock the simulator to see the activity. When the run ends, check that the notification arrives with a thumbnail.

Needs Ry's Face ID before it ships. Admin stays on Ry's iPhone only.
