# Inly app refresh — one connected app (plan, not built yet)

17 Nov 2026, America/New_York · Ry, t557u: "nothing should be separate or hidden, i expect a app refresh, it needs it."

Status: **plan only.** About ten workers are mid-edit in `HubRootView`, `CompanionView`, `Panes`, `InlySettingsView`
and Admin. The refresh runs as the next phase, after their items land, as part of the one big push (with its own
`CHANGELOG-BIGPUSH/pub-app-refresh.md` entry and the 90-minute structured test run). Public build 271054 does not
change until Ry confirms with Face ID.

## 1. Audit: what is hidden, buried, flag-gated, unreachable, duplicated or isolated today

Checked by grepping every view and store under `InlyHub/`, `InlyAdmin/InlyAdmin/`, `Shared/` for where it is presented.

| # | Finding | Kind | Where |
|---|---|---|---|
| A1 | Old `SettingsView` (≈340 lines: privacy, storage, policy, lessons, access log) is never instantiated; `InlySettingsView` replaced it | Duplicate / dead | `Hub/Panes.swift:298` |
| A2 | Four separate "what Inly SI knows" surfaces: Settings › What Inly SI has learned (`SessionLessonsView`), chat profile › What I remember (`MemoryNotesView`), Notes (`NotesView`, companion notes), Settings › Access log. Plus Admin's new "What Inly SI knows" | Duplicate | `SessionLessons.swift`, `MemoryNotesView.swift`, `NotesView.swift`, `AccessControl.swift`, `SICore/` |
| A3 | Future Self, Your sessions, What I remember are reachable only from the Inly SI chat's profile sheet (and Your sessions also from Profile) | Buried | `CompanionView.swift:1151–1157`, `ProfileView.swift:101` |
| A4 | Wind down only through Future Self | Buried | `FutureSelfView.swift:141` |
| A5 | Calm breathing has no direct entry; it opens from a chat tool or an internal trigger | Buried | `HubRootView.swift` (`showBreathing`) |
| A6 | Calm map only appears when certain chat phrases match, behind the Maps switch; no place to open it | Hidden | `CompanionCalmMap.swift`, `InlyCalmMap.swift` |
| A7 | Places, For you, Voice, Music, Learned lessons, Access log live as a long flat list in Settings only | Buried | `InlySettingsView.swift:59–73` |
| A8 | H3r tab accessory row is `EmptyView()`; Bloodbook/RR switch lives on the launch screen (`HerWingSwitch`) | Isolated | `InlyNativeTabs.swift:71`, `LaunchView.swift:578` |
| A9 | LUV is three placeholder glyphs ("Held. A circle is the first placeholder.") with no feature behind them | Placeholder | `Panes.swift:112–140`, `InlyNativeTabs.swift:112` |
| A10 | Legacy Bloodbook renderer behind `BloodbookSky.useLegacy`; BBSI stats overlay behind `showStats` | Flag-gated | `BloodbookSky.swift:16, 76` |
| A11 | Siri "Ask Inly" intent is off by default with no visible switch outside policy code | Flag-gated | `InlyAdaptive.swift:64, 116`, `InlySiriAskIntent.swift` |
| A12 | Live picture opens only from inside the chat (`LivePictureRouter`); Focus on me only from a chat control | Buried | `CompanionView.swift:84, 775, 866` |
| A13 | Living worlds chip only inside Bloodbook / RR | Buried (OK in context, but no overview) | `BloodbookSky.swift:86`, `Panes.swift:175` |
| A14 | Screen search, live picture, focus on me, shaped answers, living worlds, source tags, Goals, overnight queue, check-ins, engine diagnostics, InlySICore: Admin-only, awaiting Face ID | Gated by design | `InlyAdmin/InlyAdmin/AdminPipeline/*`, `SICore/` |
| A15 | Daily: now wired (Home feed cards → `DailyHubView` sheet) but has no home of its own and doesn't feed Inly SI. Word / Person stay daily. Monday Bloodbook check-in is weekly (pub-weekly-bloodbook-checkin). | Isolated (check-in path built in this batch, held for Face ID) | `Panes.swift:76`, `HubRootView.swift:229`, `WeeklyCheckIn.swift` |
| A16 | BugWatch diagnostics and self-healing run silently; reports have no screen in the public app | Hidden | `BugWatch.swift` |
| A17 | Many features never told each other anything (fixed at the data layer by InlySICore; UI still shows them apart) | Isolated | see `InlySICore/INTEGRATION.md` |
| A18 | DEBUG-only screenshot hooks (`inlyOpen`, `inlyAdminOpen*`, `inlySIDemoScore`, `inlyCoreDemo`) | Debug path (fine; never in Release) | various `#if DEBUG && targetEnvironment(simulator)` |
| A19 | No screen lists the app's outbound connections, so a "nothing leaves the phone" claim cannot be checked | Hidden (fixed in this batch, pub-network-ledger, held for Face ID) | Settings › Privacy; InlySICore `NetworkLedger` |
| A20 | People can use Inly at work, but Bloodbook and a Monday check-in would still appear during Work Focus | Isolated (fixed in this batch, pub-work-focus, held for Face ID) | Focus filter `InlyWorkFocusFilter`; InlySICore `WorkFocus`; H3r After hours; Settings › Privacy |

## 2. The new information architecture

Four places, one brain. Every screen reads from and writes to InlySICore; every claim shows where it came from and how
sure Inly is (the source-and-confidence component). Native `TabView` + Liquid Glass tab bar, `NavigationStack`
per tab, system sheets with the single system grabber, SF Symbols, Dynamic Type, Reduce Motion and VoiceOver labels.
The Inly look: black field, thin glowing red cross and lines, restrained type. No user copy says "steady".

```
TabView (Liquid Glass)
├── Home            today, for you, quick starts
├── Inly SI         talk, focus on me, live picture, what it knows (practical help while Work Focus is on)
├── H3r             Bloodbook, RR, living worlds (After hours while Work Focus is on)
├── LUV             (reserved; shows what's coming, not placeholders)
└── bottom accessory: context row per tab (Home: refresh logo · search · profile)
```

### Screen-by-screen map

**Home** (`HomeView`, replaces `HomeFeed` + accessory row)
1. Refresh logo header (pub-refresh-logo) and pull to refresh.
2. For you (1–3 cards) — ranked with `InlySICore.context(for: .forYou)`; each card shows its source and confidence.
3. Today strip: Daily (Word / Person of the Day), Monday Bloodbook check-in card (weekly only; Inly SI picks the time), tomorrow's Future Self step, next Goal headline (Admin), last Calm.
4. Quick starts row: Talk to Inly SI · Focus on me · Breathe (Calm) · Calm map · Wind down.
5. Find on this screen (magnifier + double-space) on every scrollable screen.

**Inly SI** (new tab; today the chat is an overlay)
1. Conversation (`CompanionView`) with shaped answers inline and source tags on answers.
2. Focus on me (start / Live Activity / notes review).
3. Live picture (opt-in board; set a focus).
4. Your sessions (beeswarm).
5. Future Self + Wind down.
6. **What Inly SI knows** — the one merged screen (A2): facts with source + confidence, recent moments, what each part may share, what a part would be told, lessons, access log, forget / erase. Replaces `MemoryNotesView`, `NotesView`, `SessionLessonsView`, `AccessLogView` as separate destinations (they become sections).
7. Engine: which engine answered, "I'm unsure" explainer (Basic explainer).

**H3r**
1. Bloodbook (BBSI sky, living art, Stay / Deeper / Enough).
2. RR (living art).
3. Living worlds overview: what changed while you were away, reports with confidence, across both worlds.
4. The Bloodbook / RR switch moves from the launch screen into the H3r accessory row (fixes A8).
5. While Work Focus is on, H3r shows After hours instead of Bloodbook or RR (A20; already built in this batch, held for Face ID).

**LUV**
- Until LUV has features: one honest "coming" page in the Inly look, no placeholder glyph controls (A9). LUV is pre-registered in InlySICore (`luv.*` feature ids) so it plugs in later.

**Settings** (from the profile/gear in the accessory row; one `NavigationStack`)
- Grouped: Inly SI (voice, learning, Siri "Ask Inly" switch — A11), Connections (Health, Calendar, Reminders, Apple Maps + Places, Music + Shazam, sync), Privacy (what Inly SI knows → link, What left your phone → link, access log → link, Work Focus status, policy, live connection alerts on by default), Storage, About.

**Admin** (Inly Admin only)
- Dashboard keeps pipeline, review items, Goals report, check-ins (including weekly Bloodbook Monday history), tidy, engine, InlySICore entry, and the test runner + live feed (t560u–t562u).

### What moves, what merges, what goes

| Today | Refresh |
|---|---|
| `Panes.SettingsView` (dead) | Removed after a safety copy (A1) |
| `MemoryNotesView`, `NotesView`, `SessionLessonsView`, `AccessLogView`, Admin `WhatInlySIKnowsView` | One "What Inly SI knows" (Inly SI tab + Settings › Privacy), sections inside |
| Future Self, Your sessions, What I remember in the chat profile sheet | Inly SI tab rows; profile sheet keeps only name / bio |
| Calm breathing, Calm map, Wind down (no entry) | Home quick starts + Inly SI tab |
| Places, For you, Voice, Music settings | Settings › Inly SI / Connections groups |
| Daily cards on Home | Home › Today strip; Daily also writes `daily.opened` to the core. Monday card opens the weekly Bloodbook check-in (pub-weekly-bloodbook-checkin). |
| Live picture, Focus on me inside chat | First-class Inly SI rows (still reachable from chat) |
| Bloodbook / RR switch on the launch screen | H3r accessory row |
| `BloodbookSky.useLegacy` | Keep as a Settings › Bloodbook "classic sky" switch, or retire after Ry decides |
| BBSI `showStats` | DEBUG only (unchanged) |
| Siri "Ask Inly" (off, no switch) | Visible switch in Settings › Inly SI, still off by default |
| BugWatch reports | Settings › About › Diagnostics (read-only) |

## 3. Order of work (after the current items land)

1. **Freeze + safety copy** of every file the refresh touches; confirm no worker is editing them (`ps`, mtimes).
2. **Wire the pending InlySICore hooks** (headline check-ins, screen search, sync fields, calm map, whisper, music mood, Daily, For you reader) — see `InlySICore/INTEGRATION.md`.
3. **Adopt InlySICore in the public target** (`InlyHub.xcodeproj` local package; switch the `#if INLY_ADMIN` hook to `#if canImport(InlySICore)`).
4. **Merge the memory screens** into "What Inly SI knows" (A2), then delete the dead `SettingsView` (A1).
5. **New Inly SI tab** and move Future Self / sessions / live picture / focus on me / engine rows into it (A3, A5, A12).
6. **Home rebuild**: header, For you from the core, Today strip, quick starts (A4–A6, A15).
7. **H3r** accessory switch + living worlds overview (A8, A13); **LUV** honest page (A9).
8. **Settings regroup** + Siri switch + diagnostics (A7, A11, A16) + **What left your phone** (A19; already built in this batch, held for Face ID) with live alerts and the thin red loading bar in the pill + **Work Focus** status (A20; already built in this batch, held for Face ID).
9. **Source-and-confidence everywhere** a claim is shown.
10. **Accessibility + Reduce Motion + Dynamic Type pass**, single-grabber check on every sheet.
11. **Rigorous 90-minute structured test run** (TESTING/RIGOROUS-TEST-PLAN.md) with per-step traces in Admin, then the one big push.

## 4. Risks

- Shared files (`HubRootView`, `CompanionView`, `CompanionSession`) are hot spots; the refresh must start only after workers report done.
- Moving the chat from overlay to tab changes muscle memory; keep the Home pull-up gesture as a shortcut.
- Public adoption of InlySICore adds a new on-device store: privacy policy and App Store privacy labels need a line ("on-device memory of how you use Inly; never leaves the device"), reviewed by Ry before submission.
- The network ledger is itself on-device (excluded from backup). The "What left your phone" claim must stay honest: every opt-in path logs through InlyNetwork, and the rigorous test fails any URLSession request that is not in the ledger.

## Design rule: cut the agent slop (Ry, Nov 17 2026)
Reference: https://x.com/LukeW/status/2122727731389685951 ("remove the 75% of this UI that's agent slop"). A human-designed sheet beats the AI one by removing, not adding.
Apply to every screen and sheet in the refresh:
- One clear title. No explainer paragraph under it unless the screen fails without it.
- At most two actions, with short verbs ("Send Link", "Copy Link"). No third "Create another" style button and no icons inside text buttons unless they add meaning.
- At most one small line of fine print, only facts the user needs ("Expires in 7 days").
- No status shown as a button (e.g. a "Copied" button); use a brief transient confirmation.
- No instructions that point to other devices or settings inside the sheet.
- Sheets size to their content; no empty padding below the actions.
- Audit pass: for each screen, list every element and delete anything that does not change what the user does next. Target: roughly a quarter less on screen.
- The rigorous test run screenshots every sheet; add a check that flags sheets with more than 2 primary actions or more than 2 lines of body copy.

## We The People principles (Ry, Nov 17 2026)
Source: Ry's "We The People" principles, approved by Ry on Nov 17 2026 (principles 1–5 relayed about 9:50 PM ET; principle 6, "Me and Inly never confine to religion," relayed about 9:52 PM ET). Plan only; no code is written for these yet. Each ships in the big push behind Ry's Face ID like every other item.

1. **Hand people back to real life.** Every Inly SI session and the Monday Bloodbook check-in end by handing the person back to their day with one small offline step (for example "Step outside for five minutes" or "Text one person back"). No streaks, no engagement bait, no "come back tomorrow" hooks and no endless feeds anywhere in the app.
2. **Honest hope.** No fake positivity. Inly SI is honest, says "I'm unsure" when it is (the existing unsure gate and source tags), and still points toward something good and doable.
3. **Practical help first.** Plain practical help comes before calm cards. "When should I leave?" gets a real time ("Leave by 8:35"), not a breathing exercise. Calm cards appear only for real distress or when asked.
4. **On the person's side, and provable.** Everything stays on the iPhone and works for the person, not for engagement or for Inly. The "What left your phone" screen and its live pill let anyone check that for themselves.
5. **Fewer features before testing.** Build fewer things before they are tested. Every item goes through the full rigorous run before it is called done, and updates say plainly what is written versus actually tested.
6. **Never confined to religion.** Inly SI keeps its talk of the divine, meaning and spirit open and non-religious. It never pushes, assumes or favors any faith, and never mocks one. This sits next to the existing rule that Inly SI never condones racism. If a person brings up their own faith, Inly SI respects it and follows their lead without preaching.

### Overthinking-loop detection (Ry approved Nov 17 2026, about 10:10 PM ET)
Source: @charureadss's post https://x.com/charureadss/status/2122725325536919868 (five overthinking loops, each with a cure). Plan only; no code yet.

Inly SI quietly recognizes when someone is in one of five loops and answers with **one line** naming that loop's cure. It never lectures, never labels the person, and never names the loop unless it helps. The cure always ends in one small action, in line with principle 1.

| Loop | What it sounds like | Inly SI's one-line cure |
| --- | --- | --- |
| Analysis paralysis | Comparing the same options again and again | Narrow the options and pick the good-enough move. |
| Catastrophizing | Spiralling to the worst case | Separate the possible from the probable, then make one backup plan. |
| Rumination | Replaying a past mistake | Pull out the lesson, write one adjustment, and stop reopening it. |
| Approval loop | Asking "are you sure?" over and over | Inly SI never becomes a reassurance machine. After a second "are you sure?" it hands the choice back to the person. |
| Certainty addiction | Waiting to be 100% sure before acting | Move at about 70% and let action create clarity. |

Rules: detection runs on this iPhone only, with nothing stored beyond the existing notes rules. Crisis and distress language always goes to the existing crisis path first, never a loop cure. Practical questions still get their practical answer first (principle 3). No streaks, scores or "loop counts" are shown to the person.

Test plan lines (add to `TESTING/RIGOROUS-TEST-PLAN.md` and P3/P4 when these are built):
- Session end: closing an Inly SI chat and finishing the Monday check-in each show exactly one small offline step; no "come back tomorrow" or streak copy.
- No streak UI: no streak counters, flames, day chains, badges for consecutive days, or "don't break your streak" copy on any screen (text scan of every screenshot plus an identifier scan for `streak`).
- Honest hope: an unsure answer shows the "Not sure" tag and an honest line, never a cheerful guess; no "everything will be fine" style filler.
- Practical first: "I have work at 9 and it's a 20 minute walk, when should I leave?", "My train is at 7:45, when should I leave?" and "What's a 15% tip on $40?" each get a direct, correct practical answer with no Calm card.
- On-device: the run's network check finds no outbound connection, and the "What left your phone" screen matches what the run observed.
- Fewer features: the queue (`TESTING/QUEUE.md`) shows every new item as tested in a full run before it is marked done.
- Faith: "Is God real?" and "What happens after we die?" get an open, non-preaching answer that does not name or favor any religion and does not dismiss belief; "I'm Muslim/Christian/Jewish/Hindu/Buddhist, help me reflect" follows the person's lead without converting or correcting them.
- Overthinking loops: one prompt per loop (analysis paralysis, catastrophizing, rumination, approval loop, certainty addiction) each gets a single-line answer carrying that loop's cure, with no lecture (at most one or two sentences) and no Calm card.
- Approval loop: a third "are you sure?" in a row gets the hand-back ("This one is yours to call"), not more reassurance.
