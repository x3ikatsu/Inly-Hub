# The big push — changelog index

Ry, 17 Nov 2026 (America/New_York):
- t558u: "don't send anything out to the admin app yet, have it all be one big push from now on"
- t559u: "detailed in its changes"
- t560u–t562u: every item gets a ~90-minute structured test run before the push, with disgustingly detailed per-step traces and a live feed in Inly Admin.

**Rules for this push**

1. Nothing is installed on the iPhone and nothing is pushed to Inly Admin until the whole batch ships together, after the app refresh (`../APP-REFRESH-PLAN.md`).
2. Every item has one entry here, `<item-id>.md`, using the same id as its review item in `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift`.
3. Each entry covers: what changed and why, user-visible behavior, every file touched, permissions or privacy changes, risks, and how to test.
4. Public build 271054 does not change. Each item reaches the public app only after Ry confirms that specific item with Face ID in Inly Admin.
5. Overlapping items are merged into one before the push (voice-call rule), and the merged entry says what it absorbed.

## Items

| Item id | Title | Entry |
|---|---|---|
| pub-refresh-logo | Home refresh logo | [pub-refresh-logo.md](pub-refresh-logo.md) |
| pub-headline-checkins | Headline check-ins | [pub-headline-checkins.md](pub-headline-checkins.md) |
| pub-memory-tidy | Nightly memory tidy | [pub-memory-tidy.md](pub-memory-tidy.md) |
| pub-checkin-tracking | Check-in follow-through | [pub-checkin-tracking.md](pub-checkin-tracking.md) |
| pub-sheet-grabber | Sheet handle and Close button | [pub-sheet-grabber.md](pub-sheet-grabber.md) |
| pub-her-living-art | Living Bloodbook and RR art (Deeper zoom) | [pub-her-living-art.md](pub-her-living-art.md) |
| pub-screen-search | Find on this screen | [pub-screen-search.md](pub-screen-search.md) |
| pub-inlysi-live-picture | Live picture in Inly SI | [pub-inlysi-live-picture.md](pub-inlysi-live-picture.md) |
| pub-her-living-worlds | Living Bloodbook and RR worlds | [pub-her-living-worlds.md](pub-her-living-worlds.md) |
| pub-her-look-around | Look around Bloodbook and RR (Drag or Motion), a fresh world every visit, the Deeper pin hunt and the lightning glitch | [pub-her-look-around.md](pub-her-look-around.md) |
| pub-source-confidence | Where it came from, how sure Inly is | [pub-source-confidence.md](pub-source-confidence.md) |
| pub-inlysi-focus-on-me | Focus on me time | [pub-inlysi-focus-on-me.md](pub-inlysi-focus-on-me.md) |
| pub-inlysi-core | Inly SI Core: one shared memory for every part of Inly SI | [pub-inlysi-core.md](pub-inlysi-core.md) |
| [pub-sync-nearby](pub-sync-nearby.md) / [pub-sync-icloud](pub-sync-icloud.md) / [pub-sync-web](pub-sync-web.md) | Devices act as one (nearby, iCloud private sync, web pre-build for Android) | entries written · iCloud held for the developer account |
| pub-shaped-answers | Answers that shape themselves | awaiting entry |
| admin-inlysi-test-runner | Inly SI test runner, step-by-step traces and live feed (Admin) | [admin-inlysi-test-runner.md](admin-inlysi-test-runner.md) |
| pub-inlysi-adaptive-red | Brighter reds in the dark | [pub-inlysi-adaptive-red.md](pub-inlysi-adaptive-red.md) |
| pub-network-ledger | What left your phone (live alerts, thin red loading bar) | [pub-network-ledger.md](pub-network-ledger.md) |
| admin-inly-doctor | Inly Doctor (Admin health checks) | [admin-inly-doctor.md](admin-inly-doctor.md) |
| pub-weekly-bloodbook-checkin | Weekly Bloodbook check-in (Mondays, Live Activity) | [pub-weekly-bloodbook-checkin.md](pub-weekly-bloodbook-checkin.md) |
| pub-work-focus | Work Focus mode (practical Inly SI, Bloodbook after hours) | [pub-work-focus.md](pub-work-focus.md) |
| admin-test-run-live-activity | Test run ETA, Live Activity, finish alert and row screenshots (Admin) | [admin-test-run-live-activity.md](admin-test-run-live-activity.md) |
| fixes-20261118-rigorous | Fixes from rigorous run 20261117-231252 (racism ranking, Dynamic Type, ledger routing, screen search, hit areas, tests) | [fixes-20261118-rigorous.md](fixes-20261118-rigorous.md) |
| admin-inlysi-three-brains | Three brains: Inly SI drafts, InlySICore's Brain A and Brain B must both approve or "I'm unsure" goes out (Admin only) | [admin-inlysi-three-brains.md](admin-inlysi-three-brains.md) |
| pub-we-the-people | We The People principles (offline step, honest hope, practical first, provable privacy, fewer features, never confined to religion) — plan only | [pub-we-the-people.md](pub-we-the-people.md) |
| pub-overthinking-loops | Overthinking-loop detection (one-line cures, reassurance hand-back) — plan only | [pub-overthinking-loops.md](pub-overthinking-loops.md) |
| pub-app-refresh | The app refresh (runs last; plan in `../APP-REFRESH-PLAN.md`) | awaiting entry |

Workers: add your row here when you write your entry. Keep ids identical to `PublicUpdateStore.swift`.

## Cross-item notes

- **InlySICore** is the shared layer under the Inly SI items. Live picture, living worlds, source tags, focus on me and shaped answers already reach it (bus or hooks); headline check-ins, screen search, sync, calm map, whisper, music and Daily have one-line hooks waiting. Status table: `../InlySICore/INTEGRATION.md`.
- **Merge candidates before the push:** pub-her-living-art + pub-her-living-worlds + pub-her-look-around (same Bloodbook/RR surfaces; look-around already builds on both); pub-source-confidence + pub-inlysi-core (every core fact already carries source and confidence); the four memory screens become one "What Inly SI knows" in the refresh.
