# admin-inlysi-test-runner — Inly SI test runner, step-by-step traces and live feed

Item id: `admin-inlysi-test-runner`
Title in Admin: Inly SI test runner and live feed
State: awaiting confirm in `PublicUpdateStore.swift`
Public app: unchanged (271054). Admin only (`INLY_ADMIN`).
Admin on phone: **not installed**; held for the one big push. Mac relay: source changed and compiled (`swift build`), **not installed** to `~/.local/bin` and the running LaunchAgent was not restarted.
Date: 17 Nov 2026, America/New_York

Ry asked for this in four messages:
- t560u: every finished build gets a rigorous, roughly 90-minute structured test run that covers everything, and later builds get the same run. "That's what the Inly SI on the admin app is for."
- t561u: "i should see what each test did in the admin app, disgustingly detailed."
- t562u: "live feed testing screen too."

## What changed and why

Until now, tests were separate scripts (CompanionEval, LaunchEval, a handful of UI tests) whose results lived in Mac log files. Ry could not see from Inly Admin what was tested, how, or why something failed. Builds also landed at different times with no common bar to clear.

This item adds three parts:

1. **The plan and the runner (Mac, simulator only).** `TESTING/RIGOROUS-TEST-PLAN.md` sets out eight timed phases that add up to 90 minutes:

   | Phase | Minutes | Covers |
   |---|---|---|
   | P0 | 8 | Preflight and build |
   | P1 | 10 | Inly SI brain checks |
   | P2 | 14 | Every screen, tab and sheet |
   | P3 | 14 | Conversation quality |
   | P4 | 20 | Each review item |
   | P5 | 10 | Accessibility and appearance |
   | P6 | 8 | Performance, memory and privacy |
   | P7 | 6 | Crash and regression |

   `TESTING/run-rigorous.sh` runs them. If a phase finishes early, a seeded soak fills the rest of its time while memory, CPU, sockets and crashes are watched. The UI suites are in `TESTING/RigorousUITests/` and are XCUITest. Each test records every step it takes, as listed in "What every test records" below. `TESTING/tools/aggregate.py` collects the steps into a report bundle.
2. **The Tests screen in Inly Admin.** It's on the dashboard, under the review items (Inly SI · Admin › Tests):
   - a plain-language headline for the latest run, with the pass, fail and pending tally and a source-and-confidence tag;
   - one line per review item, in plain words ("Everything I checked for this works: 3 tests, 41 steps" or "1 of 3 tests failed. First problem: …");
   - search across every step, target, expected and actual result, prompt and answer;
   - filters by result, phase and review item;
   - a detail page for each test. It has the failure box first (plain reason, raw assertion, file and line, failure screenshot), then the memory and network readings, Inly SI's prompts with the full answers and each check, then every step with its own screenshot (tap to zoom), timing, and the console lines. An "Only failed steps" switch narrows the list.
3. **The live feed.** While a run is going on the Mac, the screen shows:
   - the current phase and test;
   - each step as it happens (action, target, expected against actual);
   - the latest simulator frame;
   - a running tally;
   - elapsed and remaining time against the plan;
   - a red flash and a "Failures so far" list the moment anything fails;
   - Inly SI narrating each event in plain words.

   When no run is going, it falls back to the latest saved report.

### What every test records

- **Steps:** each step's action (`launch`, `tap`, `type`, `swipe`, `pull`, `navigate`, `wait`, `assert`, `audit`, `capture`, `measure`, `lifecycle`, `note`), its target element or screen, expected and actual results, pass or fail, start offset and duration, and a screenshot.
- **Failure:** the plain reason, the raw assertion, file and line, and a screenshot.
- **Inly SI tests:** the exact prompt and the full answer, with each check against it. The checks are: answers directly, no "steady", no unprompted Calm card, never condones racism.
- **Metrics:** app memory and CPU, sampled every 5 seconds and sliced to the test's time window.
- **Network:** sockets the app held, sampled with `lsof`. Only loopback is allowed. A non-loopback socket fails the test, and the report names the address.
- **Logs:** the app's console lines during the test, from `simctl log stream`.

### How the live feed travels

- The tests and the runner append JSON lines to `TESTING/reports/live/feed.jsonl` and copy each step's screenshot to `reports/live/frame.png`.
- The relay tails the feed with the new `TestFeedRelay.swift` (started from `RelayServer.start`) and sends each line to the paired iPhone over the existing encrypted, same-subnet `_inlyadmin._tcp` session as `testfeed`. Frames go as `testframe`, a 640 px JPEG.
- At run end, the relay sends the report as `testreport`, without images, then each screenshot as its own `testshot`, so every message stays far under the 16 MB frame cap. A phone that connects later gets the latest saved report as soon as it authenticates.
- No new port, no cloud, no public hosting.
- In the DEBUG simulator only, Admin can also read the Mac's report bundle and feed directly, for testing.

### InlySICore

The runner registers itself as the capability `admin.test-runner` (product `admin`, home domain `device`, wired), using `CapabilityRegistry.register`. It records `test.run`, `test.failure` and `test.live` events with counts and failing review-item ids only. Steps, screenshots, prompts and answers never enter the core. The code is in `TestRunnerCoreAdapter.swift`. The adapter calls the shared `InlySICoreRuntime.shared`, so this is not a separate store.

## User-visible behavior (Inly Admin only)

- **Dashboard:** a "TESTS" card with one sentence. Examples: "The last full run passed everything it checked. 8 items are still pending." or "The last full run found 2 failing tests. They need a look before the push." It shows a "Live" chip while a run is going. Tapping it opens Tests.
- **Tests:** a headline, the tally chips, and a source tag ("Rigorous run 20261117-…", how sure, and why). Below that come the per-item lines (tap one to filter), the Result, Phase and Item filters, the search bar, and the test list with failures first. At the end are the limits of a simulator run, stated plainly.
- **Test detail:** every step, in order, with its own screenshot. There's a full-size zoom sheet with one system drag handle, and a console disclosure.
- **Live feed:** opened from the toolbar. It updates every second.
- **Copy:** no "steady" in any copy. Everything is VoiceOver-labelled (steps combine into one spoken element), the layout follows Dynamic Type, and the failure flash is off with Reduce Motion.

## Files touched

New (Admin target, file-system synchronized group, `#if INLY_ADMIN` guard):
- `InlyAdmin/InlyAdmin/AdminPipeline/TestRunner/RigorousReport.swift`: report and feed models, and the plan's phases.
- `InlyAdmin/InlyAdmin/AdminPipeline/TestRunner/TestRunnerStore.swift`: saved report (Application Support, complete file protection), live state, narration, provenance, simulator-only Mac reader.
- `InlyAdmin/InlyAdmin/AdminPipeline/TestRunner/TestRunnerView.swift`: dashboard card, Tests screen, test detail.
- `InlyAdmin/InlyAdmin/AdminPipeline/TestRunner/LiveFeedView.swift`: the live feed and its fallback.
- `InlyAdmin/InlyAdmin/AdminPipeline/TestRunner/TestRunnerCoreAdapter.swift`: InlySICore capability and receipts.

New (Mac relay):
- `Tools/InlyAdminRelay/Sources/InlyAdminRelay/TestFeedRelay.swift`

New (testing; not in any app target):
- `TESTING/RIGOROUS-TEST-PLAN.md`, `TESTING/QUEUE.md`, `TESTING/pending-items.txt`
- `TESTING/run-rigorous.sh`, `TESTING/tools/aggregate.py`
- `TESTING/RigorousUITests/` (`RigorousUITests.xcodeproj`, `RigorousKit.swift`, `P2ScreensTests.swift`, `P3ConversationTests.swift`, `P4ItemTests.swift`, `P5to7Tests.swift`)

Edited (safety copies in `~/Downloads/inly-safety-rigorous-20261117-1916/`):
- `InlyAdmin/InlyAdmin/AdminPipeline/AdminWire.swift` and `Tools/InlyAdminRelay/Sources/InlyAdminRelay/AdminWire.swift`: three optional `AdminMessage` fields (`testFeed`, `testReport`, `testShot`). Older peers ignore them.
- `InlyAdmin/InlyAdmin/AdminPipeline/AdminLink.swift`: four new message types (`testfeed`, `testreport`, `testshot`, `testframe`) are routed to `TestRunnerStore`.
- `InlyAdmin/InlyAdmin/AdminPipeline/AdminPipelineView.swift`: one line, `TestRunnerSection()`, after the review items.
- `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift`: new seed `admin-inlysi-test-runner` (awaiting confirm), appended.
- `Tools/InlyAdminRelay/Sources/InlyAdminRelay/Server.swift`: starts `TestFeedRelay`, and sends the latest report when the phone authenticates.
- `CHANGELOG-BIGPUSH/README.md`: index row.

## Permissions or privacy changes

- None in either app: no Info.plist keys, entitlements or PrivacyInfo changes.
- Reports are written to the app's Application Support folder with complete file protection, and leave the phone nowhere.
- Test runs never use Ry's data. They run on the simulator only, with test stores (`-inlyProfileStore test`) and simulator hooks. They never use `-inlyCleanChat` or `-inlyDemoRule`.
- The core gets counts only.

## Risks

- **The simulator is shared.** Other workers also install on and launch the one simulator. The runner waits for any `xcodebuild` before building or testing, but a worker that starts mid-run can make the app leave the foreground. That shows as a failed step reading "app left the foreground", so the trace makes it clear.
- **Disk.** The runner refuses to start a build or a phase below 4 GB free. It reuses the existing DerivedData at `/tmp/inly-living-art-dd`. Step PNGs go to the report folder, and only failure shots are duplicated into the `.xcresult`.
- **Limits of the checks.** Socket sampling can miss a request shorter than 5 seconds. The report says so rather than claiming none happened. Memory figures are simulator figures, not iPhone 14 figures. The Live Activity and Dynamic Island can't be asserted from XCUITest, so they're marked as needing a look on a device.
- **Accessibility audit.** XCTest's `performAccessibilityAudit` can flag system controls. Its findings are listed as they come, and nothing is suppressed.
- **The relay ships with the push.** The new feed only reaches the phone once the relay is reinstalled with the big push. Until then, the simulator's direct reader is the only live path.

## How to test

1. Full run: `TESTING/run-rigorous.sh` (about 90 min). Quick run with no soak: `TESTING/run-rigorous.sh --quick`. One item: `TESTING/run-rigorous.sh --quick --only P4 --classes Item_pub_refresh_logo`.
2. Read `TESTING/reports/<timestamp>/REPORT.md`. The full JSON is `report.json`, and `report-phone.json` is the version with images inline.
3. In the Admin simulator, launch with `-inlySkipLaunch YES -inlySkipLock YES -inlyAdminPipe YES -inlyAdminTests YES`. Tests opens and reads the latest run from the Mac. Open Live feed during a run to watch it stream.
4. Relay: `cd Tools/InlyAdminRelay && swift build` (compiled clean on 17 Nov).
