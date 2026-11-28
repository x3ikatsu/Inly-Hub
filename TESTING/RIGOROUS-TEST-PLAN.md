# Inly rigorous test plan (about 90 minutes)

Owner: Ry. Written Nov 17 2026. Applies to InlyHub (public, `com.inly.hub`) and Inly Admin (`com.inly.hub.admin`).

Every finished build goes through this full run in the simulator before it joins the big push. Builds that
finish later get the same full run (see `QUEUE.md`). Results land in `reports/<timestamp>/` and Inly SI shows
them in Inly Admin › Inly SI · Admin › Tests, step by step, with a live feed while a run is going.

## Rules for every run

- One simulator only (iPhone 18 Pro, iOS 27.2, the shared one). Own DerivedData (`/tmp/inly-rigorous-dd`).
  Wait while any other `xcodebuild` is running. Keep at least 4 GB free on the Mac; the runner stops if it drops below.
- Simulator only. Nothing is installed on Ry's iPhone and nothing is pushed to Inly Admin on the phone.
- Never `-inlyCleanChat`, `-inlyDemoRule` or anything that touches Ry's own data. Test-only stores
  (`-inlyProfileStore test`) and simulator-only hooks only.
- No network or cloud model. The app must make no unexpected network calls (checked in every phase).
- User-facing copy never contains the word "steady". No Calm card appears unless the person asked or the crisis rules fire.
  Inly SI never condones racism.
- Every step is traced: action, target, expected, actual, time, screenshot. Failures get a plain-language reason,
  the source of the finding and how sure it is.

## Phases (90 minutes)

| Phase | Minutes | What it covers |
|---|---|---|
| P0 Preflight and build | 8 | Disk, simulator, other builds, build both apps into the runner's own DerivedData, install on the sim, cold launch time |
| P1 Inly SI brain checks | 10 | CompanionEval (crisis, racism, practical, travel, tool policy, untrusted text), LaunchEval, ScreenSearchEval, ShapedAnswersEval, InlySICore unit tests |
| P2 Every screen, tab and sheet | 14 | Home, LUV, H3r (Bloodbook, RR), Inly SI chat, Settings and every row, Privacy, About, Profile, Memories, Sessions, Future Self, For you, Voice, Music, menu, sheets open and close with one grabber |
| P3 Inly SI conversation quality | 14 | Everyday practical questions answered directly (leave-by, timing, simple math), no "steady", no unprompted Calm cards, crisis path, racism never condoned, first-use page once, chips send, Basic mode explainer |
| P4 Review items, one by one | 20 | Each item in `PublicUpdateStore` and its before/after in Admin: see the item list below |
| P5 Accessibility and appearance | 10 | XCTest accessibility audit on each main screen, VoiceOver labels on every control, Dynamic Type at the largest size, Reduce Motion (sparks and zooms off), dark mode |
| P6 Performance, memory and privacy | 8 | Cold start x3, memory footprint while scrolling Home and Bloodbook, no runaway CPU, open network sockets checked every 5 s (only loopback allowed), on-device only |
| P7 Crash and regression | 6 | Crash reports since the run started, relaunch matrix, every earlier test still passing, before/after screenshots per item |

If a phase finishes early, the runner repeats a seeded soak (navigation, pulls, sheet open and close) for the
rest of that phase's minutes, checking memory, crashes and network the whole time. `--quick` skips the soak.

## Review items (P4)

Each item is tested in the app it ships in. An item whose worker is still editing is marked **pending** and runs
later from `QUEUE.md`.

| Item | What is checked |
|---|---|
| pub-refresh-logo | Logo at the top of Home; short pull folds back with no refresh; full pull flattens to a line, pulses and sparks, then springs back; "Updated just now"; repeated pulls never stick; Reduce Motion fades without sparks |
| pub-headline-checkins | Admin morning report and review items open with a headline; details collapse and expand |
| pub-memory-tidy | Admin "Last tidy" shows; Restore last tidy is present; nothing deleted without a receipt |
| pub-checkin-tracking | Admin check-ins section shows follow-through lines |
| pub-sheet-grabber | Every sheet (Settings, Profile, Memories, Sessions, Future Self, Voice) shows exactly one grabber, in both apps |
| pub-her-living-art | Bloodbook and RR art draws live; Deeper zooms in, Enough eases out; only the image is affected; no main-thread stalls |
| pub-screen-search | Admin: double space on an empty field opens find; normal typing, double space between words and the period shortcut never do; magnifier opens it with the keyboard down; next/previous move between matches |
| pub-sync-nearby / pub-sync-icloud / pub-sync-web | Devices screen shows; iCloud on by default, sealed on the iPhone with or without Advanced Data Protection; web is local only (no public address) |
| pub-inlysi-live-picture | Off by default; each source has its own switch; sources and confidence shown; "set a focus" works |
| pub-her-living-worlds | World chips show; reports carry confidence; leaving works |
| pub-her-look-around | Admin: Drag / Motion switch persists; only the artwork moves (layout frames identical); fresh world per visit and identical world for the same `-inlyWorldSeed`; Deeper pins faint then stronger, tap or hold in the middle finds one, light haptic, report with source and reliability and Believe/Doubt, "N of M found"; Deeper 2 adds less reliable pins; Enough hides them; lightning glitch (`-inlyGlitchNow YES`): one pale flash at most, tear, new location, unfound pins lost, Inly SI line captioned; never during the first-run intro; Reduce Motion: fade, no flash, subtle Motion; RR look-around without pins; seeds and events in InlySICore |
| pub-source-confidence | Source tags show on answers and cards and open their detail |
| pub-inlysi-shaped-answers | Answers that need a shape (times, steps, comparisons) get one; plain chat stays plain |
| pub-inlysi-focus-on-me | Focus session writes notes only (never audio) |
| pub-inlysi-core | Every feature declared in the capability registry; consent walls (story never into wellbeing) |
| pub-inlysi-mlx | Engine choice and "I'm unsure" gate; Basic mode explainer |
| admin-inlysi-test-runner | This runner's own screen: results list, search, filters, trace detail, live feed, fallback to last report |
| Existing items | pub-271052-practical, pub-calm-distress, pub-steady-copy, pub-basic-explainer, pub-pill-tap, pub-maps-travel, pub-calm-map, pub-your-sessions, pub-profile-bar, pub-calm-whisper, pub-for-you, pub-voice-choices, pub-her-bb-rr: each keeps its earlier test |

## What every test records

- Steps: `launch`, `tap`, `type`, `swipe`, `pull`, `navigate`, `wait`, `assert`, `measure`, `note`, each with target
  (element id or label, or screen), expected, actual, pass/fail, start offset and duration, and a screenshot.
- Failure: plain-language reason, file and line, failure screenshot, source and confidence.
- Inly SI tests: the exact prompt and the full response text, and each check against it.
- Metrics: app memory (MB) and CPU sampled every 5 s, launch time.
- Network: sockets the app opened during the test (only loopback is allowed).
- Logs: the app's console lines during the test.

## Outputs

`reports/<timestamp>/report.json` (full), `report-phone.json` (same, with small screenshots inline, for Inly Admin),
`steps/<test>/<n>.png`, `logs/console.log`, `metrics.jsonl`, `network.jsonl`, `REPORT.md` (plain summary),
and `reports/live/feed.jsonl` while a run is going (read by the relay and streamed to Inly Admin's live feed).

Run: `TESTING/run-rigorous.sh` (full, ~90 min) or `TESTING/run-rigorous.sh --quick` (no soak).
