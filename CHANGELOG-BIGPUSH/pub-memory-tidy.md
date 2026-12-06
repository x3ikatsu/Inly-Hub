# pub-memory-tidy — Nightly memory tidy

- **Item id:** `pub-memory-tidy`
- **Title in Admin:** Nightly memory tidy
- **Public build held at:** 271054 (unchanged; Admin-source only until the combined push)
- **Date:** 17 Nov 2026, America/New_York


- **Status:** Code is in the Inly Admin tree and registered as an awaiting-confirm review item. Not installed on the iPhone. Held for the one big Admin push.
- **Approved in chat:** Ry, t535u ("All of them"), Nov 17, 2026, America/New_York. From Sydney Runkle's LangChain article: a nightly "dreaming" pass that tidies an agent's memory.
- **Public app:** Public InlyHub build 271054 is unchanged. This is Admin-only until Ry confirms it with Face ID and it is included in the combined push.

## What changed and why

Inly SI already keeps confirm-only memory notes on the phone (`MemoryNote` / `MemoryNoteStore`). There was no automatic pass to drop notes whose dates have passed, merge duplicates or contradictions, or rank what still matters, so stale event notes could sit forever next to living facts.

This item adds a nightly on-device tidy, scheduled as a background processing task that iOS is asked to run while the iPhone is charging and idle. Anything the tidy removes is copied to a reversible log first. Admin shows a short last-tidy summary, plus manual "Run tidy now" and "Restore last tidy" controls. Nothing leaves the device, and nothing is wiped without a way back.

## User-visible behavior

- A **Last tidy** section on the Admin dashboard shows a one-line summary, for example "Tidied: dropped 1 expired note, merged 2 duplicates. Ranked 5 notes. A copy of anything removed is in the reversible log." If it has never run: "No tidy has run yet. It runs on this iPhone at night, while it's charging and idle."
- The stamp line includes time in America/New_York (labeled ET), whether it was applied, and how many notes were scanned.
- **Run tidy now** applies the same rules immediately (for a first look, or if a nightly run hasn't happened yet).
- **Restore last tidy** puts back every note removed in the last applied run, from the reversible log. It will not invent notes from the simulator demo seed (that seed is marked not reversible and is not written to the log file).
- The tidy itself:

  - Drops a note only when the text has an event-like cue (on / by / until / meeting / appointment / deadline, and similar) and a detected calendar date earlier than today. Bare years or "since 2019" style facts are left alone.
  - Merges case/spacing duplicates and near-duplicates (word overlap at or above 0.75), keeping the newest `lastConfirmedAt`.
  - Merges conservative contradictions (for example "I live in A" vs "I live in B", or "X calms me" vs "X stresses me"), keeping the newest.
  - Ranks remaining notes by salience (recency, preference language, names and numbers) for the summary. The ranked order is not used to silently rewrite the user's note list beyond the drops and merges above.

## Files touched

New (Inly Admin target only):

- `InlyAdmin/InlyAdmin/AdminPipeline/MemoryTidy.swift` — `MemoryTidyEngine` (pure rules on snapshots), `MemoryTidyStore` (SwiftData apply, JSON reversible log under Application Support `InlyAdmin/memory-tidy-log.json` with complete file protection, UserDefaults summary), `AdminProactiveRuntime` (BG task register/schedule), and `MemoryTidySection` UI.

Edited:

- `InlyHub/InlyHubApp.swift` — a small `#if INLY_ADMIN` call to `AdminProactiveRuntime.install()` in `init()`, compiled out of the public InlyHub target.
- `InlyAdmin/InlyAdmin.xcodeproj/project.pbxproj` — the existing Admin-only PlistBuddy script now also adds `UIBackgroundModes = processing` and `BGTaskSchedulerPermittedIdentifiers = com.inly.admin.memoryTidy` to the *built* Admin Info.plist. The public `InlyHub/Info.plist` file on disk is not edited. `CURRENT_PROJECT_VERSION` is 21 for this Admin project (held for the combined push; not installed).
- `InlyAdmin/InlyAdmin/AdminPipeline/AdminPipelineView.swift` — Last tidy section; reschedule on background; DEBUG scroll hook `inlyAdminFocus=tidy`.
- `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` — seed `pub-memory-tidy`, state `awaiting-confirm`.

Existing InlyHub sources used, not modified: `InlyHub/Hub/MemoryNoteStore.swift`, `MemoryNoteRules.swift`, `JournalStore.swift` (`InlyStore` container).

Safety copy: `ios/.safety-proactive-2026-11-17/`.

## Permissions or privacy changes

- Admin-only Info.plist (via the Admin build-phase script, not the public plist file): background mode `processing`, permitted identifier `com.inly.admin.memoryTidy`.
- The task is requested with external power required and network connectivity not required. iOS still decides when it actually runs.
- All reads and writes stay on this iPhone: SwiftData `InlyCompanion` store, a local JSON log, and a UserDefaults summary. No network, no iCloud, no analytics.
- The public app's entitlements and privacy nutrition labels are unchanged. No new user-facing permission prompt.

## Risks

- A bad date parse could drop a still-relevant note. Mitigated by requiring both an event cue and a recent calendar day, and by writing the reversible log *before* any delete. Restore puts the same id/text/dates back.
- A false "contradiction" could merge two different facts. The matcher is conservative and only fires on a small set of opposing patterns; borderline notes are left alone.
- Registering a background task in `App.init` is required by the system and is wrapped in `#if INLY_ADMIN`, so a public InlyHub build must not include it. Verify with the public target if this file is ever compiled without `INLY_ADMIN`.
- `BGTaskScheduler.submit` is deprecated in iOS 27; the code uses `submitTaskRequest(_:completionHandler:)`.
- Simulator demo seed (`-inlyAdminSeedProactive YES`) must not restore fake notes into the real store; Restore is disabled for that sample.
- Disk: the log is small JSON. The nightly task does not download anything.

## How to test

Simulator (rules and UI) and a device *build* (plist and compile) — do not install on the iPhone until the combined push:

1. Launch Admin with `-inlySkipLaunch YES -inlySkipLock YES -inlyAdminPipe YES -inlyAdminSeedProactive YES`. Confirm the Last tidy summary line (seeded: dropped 1 expired, merged 2 duplicates, ranked 5). Restore should stay disabled for the seed.
2. Clear the seed (or use a fresh sim container) and add memory notes, including: an expired "Dentist appointment on Nov 10, 2026", two near-duplicate facts, a contradiction pair, and a timeless preference such as "walking by the water calms me." Run tidy now. Confirm only the expired and merged notes are removed, the preference remains, the summary matches, and Restore last tidy brings the removed notes back.
3. Confirm the built Admin Info.plist (not the public file) contains `processing` and `com.inly.admin.memoryTidy`.
4. Device build of the Inly Admin scheme, `ARCHS=arm64`, should succeed. Do not install.

Expected: no public InlyHub build or install as part of this item. Notes never leave the phone.

## Verification (17 Nov 2026, America/New_York)

- **Not installed** on the iPhone. Held for the one big Admin push.
- Review item is in `PublicUpdateStore.swift` with state `awaiting-confirm`.
- Standalone logic tests for the tidy rules, morning-report headlines, and weekly "acted on 7 of 10" line all passed (`/tmp/inly-proactive-tests/run`, compiled from the current sources).
- A full Inly Admin simulator or device build was not completed in this pass: other in-flight Admin items in the same target (Screen Search, Live Picture, and others) were still being edited and did not compile, so a shared `xcodebuild` could not finish. This item's own sources produced no compile errors in those logs.
- Simulator stills were not captured, for the same reason. Re-run the "How to test" steps once the Admin target builds cleanly. Do not install on the iPhone until the combined push.
