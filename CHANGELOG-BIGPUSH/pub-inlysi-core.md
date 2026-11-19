# pub-inlysi-core — Inly SI Core: one shared memory for every part of Inly SI

- **Item id:** `pub-inlysi-core`
- **Title in Admin:** Inly SI Core: one shared memory for every part of Inly SI
- **Public build held at:** 271054 (unchanged; the public target does not link the package)
- **Date:** 17 Nov 2026, America/New_York
- **Status:** Code in the tree, review item registered as awaiting-confirm. **Not installed on the iPhone and not pushed to Inly Admin** (one big push, t558u). Held for the big push and its 90-minute structured test run.
- **Asked for in chat:** Ry, t556u: "make sure Inly SI 'talks' to itself with its many features, can't have on isolated and expect to have an amazing on-device SI model, for future integration's in other products, this is the birth on Inly's true Inly SI model."

## What changed and why

Each Inly SI feature kept its own memory and nothing flowed between them. This item adds **InlySICore**, a local Swift package (`ios/InlySICore`) that every feature reads from and writes to:

1. **One event log** — append-only, typed (a feature can only record kinds it declared), JSONL on device, Data Protection at rest, out of backups, idempotent by source ref, capped at 5,000.
2. **One memory** — facts with source, confidence, salience and expiry; reinforced instead of duplicated; a daily tidy expires, fades and merges, reversibly.
3. **One context assembler** — builds what any feature's model call gets, ranked and bounded, each line with its source and how sure Inly SI is, filtered by the feature's declared needs and the person's sharing choices.
4. **A capability registry** — 30 features declare what they produce and consume (wired / partial / pending).
5. **A stable API and a portable JSON spec** (`spec/inly-si-core.v1.json`), aligned with the sync protocol's clock and `si.` namespace, for the web build, Android, LUV, H3r and future products.

Then the existing features were connected with minimal adapters (pull adapters that read their stores without editing them, a bus subscriber for features that post `InlySICore.event`, and push hooks), and the chat now reads the shared context.

## User-visible behavior (Inly Admin only)

- **Dashboard › INLY SI CORE:** one line ("One shared memory on this iPhone: N things known, M moments, K parts connected.") and **What Inly SI knows**.
- **What Inly SI knows** (full screen, black field, thin glowing red line):
  - Headline: how many things it knows and moments it noted, from how many parts. "All of it stays on this iPhone."
  - Storage line: encrypted on this iPhone, size, not in backups, nothing sent anywhere.
  - **What it believes:** facts grouped by kind (Things you asked it to remember, Goals, Places, Bloodbook and RR …), each with source, sure / fairly sure / unsure and a percentage, "you confirmed", end date, and a trash button.
  - **Recent moments:** short summaries with time (ET) and source, each deletable.
  - **What parts of Inly may share:** a switch per kind. Wellbeing, Places, Calendar, Voice and Bloodbook and RR start private. Bridges: "Let Bloodbook and RR choices inform your wellbeing picture" and "Let wellbeing shape Bloodbook and RR" (both off). "Copy confirmed notes to my paired devices" (off). "Pause learning".
  - **How the parts connect:** every part with its status dot (wired / partial / pending), what it gives and reads, how many moments, "Stop learning from this" and "Forget all from this".
  - **What a part would be told:** pick Inly SI chat, Live picture, For you, Shaped answers, Living worlds, Bloodbook or Focus on me and see the exact lines it would receive, and how many were held back by your choices.
  - **Care:** Tidy now, Undo last tidy, Erase everything (with confirmation; chats, notes and journal stay in their own places).
- **Inly SI chat (Admin build):** answers can now use what other parts know (for example tomorrow's Future Self step, a saved place, a goal), within your sharing choices. Up to 5 short lines, each tagged with its source and certainty, added after the chat's own notes. No change to the crisis flow, racism rule, unsure gate, or Health switch.

## Files

New:
- `ios/InlySICore/Package.swift`
- `ios/InlySICore/Sources/InlySICore/Schema.swift`, `CapabilityRegistry.swift`, `Permissions.swift`, `CoreStorage.swift`, `EventLog.swift`, `MemoryStore.swift`, `ContextAssembler.swift`, `InlySICore.swift`
- `ios/InlySICore/Tests/InlySICoreTests/InlySICoreTests.swift` (19 tests)
- `ios/InlySICore/spec/inly-si-core.v1.json`, `README.md`, `INTEGRATION.md`
- `ios/InlyAdmin/InlyAdmin/SICore/InlySICoreRuntime.swift`, `InlySICoreAdapters.swift`, `InlySICoreHooks.swift`, `WhatInlySIKnowsView.swift`
- `ios/APP-REFRESH-PLAN.md`, `ios/CHANGELOG-BIGPUSH/README.md` (index), this file

Edited (safety copies in `ios/.safety-inlysi-core-2026-11-17/`):
- `ios/InlyAdmin/InlyAdmin.xcodeproj/project.pbxproj` — local package reference `../InlySICore`, product `InlySICore` linked to the InlyAdmin target only (ids `C5000000000000000000000x`).
- `ios/InlyAdmin/InlyAdmin/AdminPipeline/AdminPipelineView.swift` — one line: `InlySICoreEntry(goals: link.goals, queue: link.queue)` after the tidy section.
- `ios/InlyHub/Hub/CompanionSession.swift` — `prepareContext` uses `InlySICoreRuntime.chatKnown(...)` inside `#if INLY_ADMIN`; the public branch is the original line.
- `ios/InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` — the `pub-inlysi-core` review item.

## Permissions and privacy

- No new system permission, entitlement, network call, background mode or third-party dependency.
- New on-device store: `Application Support/InlySICore/` (events, facts, sharing choices, tidy backup), Data Protection `completeUntilFirstUserAuthentication`, excluded from backups.
- Content rules: no raw chat, journal, audio, transcripts, Health samples or coordinates in events; crisis and racism routes are never recorded; crisis records never cross features or sync.
- Sensitive kinds start private; wellbeing and story are walled from each other unless bridged.
- When the public app adopts the core (refresh phase), the privacy policy and App Store privacy labels need a line for the on-device memory. Ry reviews that diff before submission.

## Risks

- **Prompt length:** up to 480 extra characters in the chat prompt on the Admin build; bounded, and the chat's own folding still runs.
- **Duplicates:** Focus on me also saves its notes as memory notes; the adapter skips `focus:` notes to avoid counting them twice.
- **Shared hot files:** `CompanionSession.swift`, `AdminPipelineView.swift`, `PublicUpdateStore.swift`, `project.pbxproj` are edited by several workers; each change is one small, guarded block.
- **Harvest cost:** adapters read SwiftData and small files at most once a minute (on dashboard appear and chat turns).
- **Data Protection:** readable after first unlock (needed for nightly tidy), not `complete`.

## How to test

1. `cd ios/InlySICore && swift test` → 19/19 pass.
2. Build Inly Admin for the Simulator; open the dashboard; confirm **INLY SI CORE** appears under LAST TIDY.
3. Simulator demo: launch with `-inlyCoreDemo YES -inlyAdminOpenCore YES` → "What Inly SI knows" opens with sample records in a temp folder (never real data).
4. Sharing: turn Bloodbook and RR on, pick **Live picture** in "What a part would be told" → no Bloodbook line; turn on the story→wellbeing bridge → the line appears.
5. Delete one fact, one moment, "Forget all from this" on Bloodbook, then Erase everything → each disappears; the receipt line shows counts only.
6. Chat (Admin, Simulator): save a memory note and a Future Self step, ask something related → the reply prompt includes the step with its source (visible through the "What a part would be told" preview for Inly SI chat).
7. Public target: build InlyHub → unchanged (no `InlySICore` import, `#if INLY_ADMIN` branch compiled out).
8. Full 90-minute structured run (TESTING/RIGOROUS-TEST-PLAN.md P1 includes the InlySICore unit tests).

## Verification so far

See the bottom of this file (updated after the shared Admin build).

### Results (17 Nov 2026, ET)

- `swift test` in `ios/InlySICore`: **19/19 passed**.
- Shared Inly Admin simulator build (iPhone 18 Pro simulator, Debug, all workers' edits in): **BUILD SUCCEEDED** at 7:43 PM ET.
  - Fixed to get there (integration owner), each with a safety copy in `.safety-inlysi-core-2026-11-17/`:
    - `FocusOnMeRecorder.swift`: `Self.requestSpeech()` / `Self.requestMic()` (static calls); `try?` on `finalizeAndFinishThroughEndOfInput()`; `FocusOnMeAudioSink` marked `nonisolated` so the audio tap can call it off the main actor.
    - `FocusOnMeSession.swift:185`: `self.extraction = nil` (the guard's local `let` shadowed the property).
    - `Shared/FocusOnMe/FocusOnMeAttributes.swift`: `FocusOnMeDarwin` made a `nonisolated enum` so the Stop intent can post the Darwin note from the widget process (this also fixed `EndFocusOnMeIntent.swift:20`).
    - `SICore/InlySICoreRuntime.swift`: removed `FocusOnMeCoreAdapter.core = shared`; Focus on me now writes through `InlySICoreHooks.focusOnMeNotes`.
  - `InlySyncNode.swift:121` was fixed by the Sync worker.
- Installed on the simulator only. **Not installed on the iPhone, not pushed to Inly Admin.**
- Screenshot of "What Inly SI knows" (demo data, temp folder): `/workspace/inly/ui/core/what-inly-si-knows.png` on the box.
