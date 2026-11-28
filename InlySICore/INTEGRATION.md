# InlySICore — integration status (17 Nov 2026, America/New_York)

How each Inly SI feature talks to the core today. "Pull" adapters read what a finished feature already keeps and mirror
it into the core without editing that feature. "Push" hooks are one call a feature makes itself. "Bus" means the
feature posts reduced events on `NotificationCenter` name `InlySICore.event` and the core maps them.

Admin glue lives in `ios/InlyAdmin/InlyAdmin/SICore/`:

- `InlySICoreRuntime.swift` — the single shared core, `install()` (bus subscriber, live picture context provider, Focus on me handle), throttled `harvest()` (60 s), daily core tidy, and `chatKnown(base:query:)` for the chat.
- `InlySICoreAdapters.swift` — pull adapters.
- `InlySICoreHooks.swift` — push hooks for features still landing, plus the Simulator-only demo seed.
- `WhatInlySIKnowsView.swift` — the "What Inly SI knows" screen and its dashboard entry.

## Wired

| Feature | Core id | How | Writes | Reads |
|---|---|---|---|---|
| Engine order (public: IBM Granite 4.0 Micro on device, then rule-based Basic; Apple's model is Admin only) | `si.engine` | Pull from `AdminEngineDiagnostics.shared.turns` | `engine.answered` (engine, route, ms) | — |
| "I'm unsure" gate | `si.unsure-gate` | Pull, same source | `gate.unsure`, `gate.answered`. Crisis and racism routes are skipped entirely. | — |
| Inly SI chat | `si.chat` | **Push (consumer):** `CompanionSession.prepareContext` → `InlySICoreRuntime.chatKnown` under `#if INLY_ADMIN` | via sessions | memory, goals, music, usage + (if shared) location, calendar, story, voice |
| Memory notes | `si.memory-notes` | Pull from `MemoryNoteStore`; `reconcile` forgets deleted notes; `focus:` notes left to Focus on me | facts, user-confirmed, syncable | — |
| What Inly SI noticed | `si.companion-notes` | Pull from `NoteKeeper` | facts, confidence grows with count | — |
| Future Self | `si.future-self` | Pull from `FutureSelfStore` | `futureself.entry` event (no text) + tomorrow's step as a goal fact that expires | memory, goals |
| Calm breathing | `si.calm` | Pull from sealed `InlySessionLog` | `calm.session` (length only) | — |
| Your sessions | `si.sessions` | Pull, same source | `session.logged` (kind, length) | usage |
| Maps travel times | `si.maps` | Pull `SavedPlaces` only while the Apple Maps switch is on; switch off → reconciled away | saved place names | calendar |
| For you | `si.for-you` | Pull dismissals (`ForYouPrefs.memoryKey`) | `foryou.dismissed` (card kind only) | *pending: card choice doesn't read the core yet* |
| Bloodbook Stay/Deeper/Enough learning | `bb.bloodbook` | Pull `BBRsi.load().clean`, `BBSIStore` | `bb.choice-pattern` fact (one current belief, replaced by ref), `bb.session`, `bb.stay-point` | music |
| Goals | `admin.goals` | Pull from the dashboard's `AdminLink.goals` | goal facts | memory, usage |
| Overnight queue | `admin.overnight-queue` | Pull `AdminLink.queue` | `queue.item` per state change | — |
| Check-in follow-through | `admin.checkin-tracking` | Pull `CheckInTracker.shared.events` | `checkin.action` | — |
| Nightly memory tidy | `si.memory-tidy` | Pull `MemoryTidyStore.shared.lastSummary`; the core tidies its own facts once a day | `tidy.ran` | — |
| Live picture | `si.live-picture` | **Bus** (`livePictureSnapshot/Observation/Focus`) + `InlySICoreBridge.contextProvider` set by the core | `picture.*` | wellbeing, calendar, location, memory, conversation, goals, usage; story only with the bridge |
| Living worlds | `bb.living-worlds` | **Bus** (`livingWorldVisit/Choice/Belief`) | `world.*` (story domain, fiction) | story, location, device |
| Source and confidence | `si.source-confidence` | **Bus** (`answerSource`) | `claim.shown` | all (every core fact already carries source + confidence) |
| Focus on me | `si.focus-on-me` | **Push:** `FocusOnMeCoreAdapter.publish` → `InlySICoreHooks.focusOnMeNotes`; `FocusOnMeCoreAdapter.core` set by `install()` | `focus.session`, notes as voice-domain facts (never audio) | memory, goals |
| Shaped answers | `si.shaped-answers` | **Push:** `ShapedEngine` → `InlySICoreHooks.shapedAnswerUsed` | `shaped.used` | **wired** (17 Nov, 7:48 PM ET): the engine calls the hook directly. `InlySICoreHooks.shapedAnswerContext(query:)` is ready if it later wants core context for its numbers. |
| Brighter reds in the dark | `si.adaptive-red` | **Push:** `InlyAdaptiveRed` → `InlySICoreHooks.adaptiveRedAmbient` | `ambient.darkness` (device domain; one current fact, replaced when it changes) | living worlds already consumes `.device`; other features can declare it |
| What left your phone | `si.network-ledger` | **Push:** every outbound path goes through `InlyNetwork` → `InlySICore.network` | On-device ledger (time, host, feature, purpose, bytes, opt-in). Never the payload. Live pill + Settings screen. | The person, via Settings › What left your phone |
| Inly Doctor | `admin.inly-doctor` | **Push:** `InlyDoctorCoreAdapter.record` after each run | `doctor.run`, `doctor.findings` (counts and check ids only) | Mac checks via the relay (or collect.py until the relay is reinstalled); phone checks on this iPhone |
| Weekly Bloodbook check-in | `si.weekly-checkin` | **Push:** `InlySICoreHooks.weeklyCheckInScheduled/Offered/Opened/Completed` | `checkin.scheduled`, `checkin.offered`, `checkin.opened`, `checkin.completed` (no note text). Timing is `WeeklyCheckInTiming` on this iPhone. | usage, calendar, device (dark-room signal), wellbeing |
| Work Focus | `si.work-focus` | **Push:** `InlyWorkFocusFilter` (`SetFocusFilterIntent`) → `WorkFocusStore` → `InlySICoreHooks.workFocusChanged` / `workFocusHeldWeeklyCheckIn` | `work.focus.on`, `work.focus.off`, `work.focus.held-checkin`; current fact “Work Focus is on”. Chat and other practical readers get a pinned context line and story-domain lines are withheld. | usage, device |
| Three brains (Ry, 18 Nov 2026) | `si.three-brains` | **Push (gate):** `AdminEngine.makeModel` wraps Inly SI's model in `ThreeBrainsCompanion`; the core's `ThreeBrains` runs Brain A (helpful, true, on your side) and Brain B (hard lines: faith, racism, medical, "steady") on every draft. Both approve or the "I'm unsure" gate answer goes out. Crisis flow is never gated. | In-memory `ThreeBrainsStore` (last 30) for Admin › Inly SI Core › Three brains. No core facts written. | the draft and the person's message only |

## Pending (stub ready; one call each when the feature lands or is next touched)

| Feature | Core id | Hook to call | Notes |
|---|---|---|---|
| Headline check-ins | `admin.headline-checkins` | `InlySICoreHooks.headlineCheckIn(_:id:)` | Call where `AdminCheckInHeadline` builds a headline. |
| Find on this screen | `si.screen-search` | `InlySICoreHooks.screenSearchUsed(screen:)` | Counts only; never pass the search text. |
| Cross-device sync | `si.sync` | `InlySICoreHooks.syncFields()` to publish, `syncApplied(fields:)` after applying | Fields are `si.core.fact:<uuid>`, only with "Copy confirmed notes to my paired devices" on. Add `si.core.` handling to `InlySyncCore` (relay copy must stay byte-identical). |
| Calm map | `si.calm-map` | `InlySICoreHooks.calmMapOpened(found:)` | One line in `CompanionSession` after `InlyCalmMap.find` (shared file; keep it inside `#if INLY_ADMIN`). |
| Whispered voice | `si.calm-whisper` | `InlySICoreHooks.whisperPlayed(lines:)` | In `CalmWhisper` when a run finishes. |
| Calm Live Activity | `si.live-activity` | — | Widget process can't reach the core; covered by `calm.session`. |
| Music and Shazam | `si.music` | `InlySICoreHooks.musicMood(_:)` | From `MusicMoodEngine` result; recognized song titles stay out until a privacy review. |
| Daily | `si.daily` | `InlySICoreHooks.dailyOpened(kind:)` | In `DailyHubView.onAppear`. |
| RR choices | `rr.world` | `InlySICoreHooks.rrChoice(_:)` | Living worlds already records RR choices through the bus. |
| Apple Health | `si.health` | — | Stays on the chat's own Health switch; the live picture is the wellbeing producer. |
| For you (reader) | `si.for-you` | `InlySICoreRuntime.shared.context(for: .forYou)` | Use to rank cards during the app refresh. |
| Three brains (public) | `si.three-brains` | `ThreeBrains(model:)` in InlySICore + a `ThreeBrainsCompanion`-style wrapper | Public InlyHub can adopt after the big push by linking InlySICore; logic needs no change. |
| Public app | — | — | Not linked. Adopt in the app refresh by adding the same local package to `InlyHub.xcodeproj` and moving the `#if INLY_ADMIN` hook to `#if canImport(InlySICore)`. |

## Coordination notes for other workers

- Use the one shared instance: `InlySICoreRuntime.shared`. Never construct a second `InlySICore()`.
- Declare a new kind in `CapabilityRegistry.standard` before recording it, or `record` throws `undeclaredKind`.
- Keep events content-free: summaries ≤ 160 chars a person can read, values ≤ 280 chars, no chat/journal/audio/transcripts/coordinates.
- The `InlySICore.event` bus stays supported as a shim; prefer the hooks for new work.
