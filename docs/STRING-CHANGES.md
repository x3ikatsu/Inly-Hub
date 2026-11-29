# User-visible string changes

## H3r tab redo (draft PR, Nov 29 2026)

Rule (Ry, Nov 29): logos only. Users see "Bloodbook" and "REDROOM" as text only in the onboarding tutorial.
Everywhere else Hub shows the mark, and the name lives on as a VoiceOver label.

### Visible text removed (now a mark; the name is VoiceOver-only)

| Where (after) | Before (visible) | After (visible) | VoiceOver |
|---|---|---|---|
| Hub/TabHoldMenu.swift:178 (H3r hold card) | rows "Bloodbook" / "RR" with subtitles "Story, sky and check-ins" / "The other wing" | two marks, no text | "Bloodbook" / "REDROOM" / "H3r" (the two worlds you're not in) |
| Hub/TabHoldMenu.swift (glyph, removed) | "BB" / "RR" text glyph | — | — |
| Hub/Panes.swift (H3r wing switch, removed) | "BB" / "RR" pill labels | — | — |
| Hub/Panes.swift (REDROOM page, removed) | "RR is the other wing." body text | REDROOM mark (CalmHouses.swift CalmRRPage) | "REDROOM is the other wing." |
| Daily/DailyViews.swift:504 (Monday check-in card) | title "Bloodbook" | Bloodbook mark | "This week's check-in. Bloodbook. A short check-in…" (unchanged) |
| Hub/WeeklyCheckIn.swift:715 (check-in sheet) | navigation title "Bloodbook" | Bloodbook mark in the title spot | "Bloodbook", header |
| Hub/InlySessionsView.swift:352 (sessions legend) | "Bloodbook 12" | mark + "12" | "Bloodbook 12" |
| Hub/InlySessionsView.swift:585 (session detail card) | "Bloodbook" | mark | "Bloodbook" |
| InlyHubWidgets/CalmSessionLiveActivity.swift:161 (lock-screen check-in) | "Bloodbook" | mark | "Bloodbook" |

### VoiceOver-only changes

| Where | Before | After |
|---|---|---|
| Hub/InlyMiniTabBar.swift:375 (H3r tab hold action) | "Bloodbook or RR" | the two other worlds, e.g. "Bloodbook or REDROOM" |
| Hub/InlyMiniTabBar.swift:146 (H3r tab value) | — | current world name when not on H3r |
| Hub/CalmHouses.swift:127 | "RR is the other wing." | "REDROOM is the other wing." |
| Hub/H3rTitleView.swift:124 (H3r empty state) | — | "Nothing on H3r yet." |

### New strings, H3r title screen (shown only when a real title exists)

Hub/H3rTitleView.swift:125-135: "Preview", "Read more", "Show less", "Read", "Close", "Slide up for details".
"Share", "Download", "Notify me", "Buy" are compiled out unless INLY_H3R_SHARE / _DOWNLOAD / _NOTIFY / _BUY is set; none ships.
Title, price and length come from the catalog only; there is no placeholder text, and with no title Hub shows the mark-only empty state.

### Approved by Ry, Nov 29 2026 (applied)

Ry's yes (card t107s726): "Yes, apply all three Bloodbook text changes". These were the three places that still
showed the name "Bloodbook" outside the tutorial. Applied exactly as proposed below.

**1. Lock-screen notification title** (approved: becomes "Inly")

| Where | Before | After |
|---|---|---|
| Hub/WeeklyCheckIn.swift:357 `content.title` (now WeeklyCheckInCopy.notificationTitle, :14; was WeeklyCheckInCopy.title, :13) | "Bloodbook" | "Inly" |
| Hub/COMSEC/InlyComsecShield.swift:197, approved lock-screen titles | "Bloodbook" is on the list | "Bloodbook" is off the list ("Inly" is already on it); TESTING/unit/InlyComsecShieldTests.swift checks both |

The body stays "A short check-in for this week, when you have a minute." WeeklyCheckInCopy.title stays "Bloodbook"
because VoiceOver reads it on the check-in sheet's mark.

**2. Privacy policy section** (approved: keeps the name; legal text has to name the feature plainly)

| Where | Before | After |
|---|---|---|
| Hub/PrivacyPolicyView.swift:123 section title | "Bloodbook" | "Bloodbook" (unchanged) |
| Hub/PrivacyPolicyView.swift:125 paragraph | "Bloodbook is the app’s calm-down mode. A small on-device model may keep session state on your iPhone so Bloodbook can work better over time. That state stays on the device." | unchanged |

**3. Settings › Music lines** (approved: reworded to drop the name)

| Where | Before | After |
|---|---|---|
| Hub/MusicViews.swift:40 dialog title | "Clear the kept Bloodbook sky?" | "Clear the kept sky?" |
| Hub/MusicViews.swift:44 dialog message | "Next time, Bloodbook starts a new sky." | "Next time, a new sky starts." |
| Hub/MusicViews.swift:221 Room mic note | "Only while Bloodbook or Calm is open. The mic hears music playing out loud and turns the bass into light on this iPhone. Audio is never recorded or saved. It works through speakers, not headphones." | "Only while the sky or Calm is open. The mic hears music playing out loud and turns the bass into light on this iPhone. Audio is never recorded or saved. It works through speakers, not headphones." |
| Hub/MusicViews.swift:245 card line | "Bloodbook's weather leans toward the song." | "The weather leans toward the song." |
| Hub/MusicViews.swift:249 card note | "The weather leans toward the song's mood. With Mic mode, rain swells with the bass and strong hits bring lightning, never more than once every 4 seconds. Reduce flashing, Dim Flashing Lights and Reduce Motion keep lightning soft and slow. With everything off, Bloodbook plays its own sky. A kept sky (Stay) is saved only on this iPhone." | "The weather leans toward the song's mood. With Mic mode, rain swells with the bass and strong hits bring lightning, never more than once every 4 seconds. Reduce flashing, Dim Flashing Lights and Reduce Motion keep lightning soft and slow. With everything off, the sky plays on its own. A kept sky (Stay) is saved only on this iPhone." |
| Hub/MusicViews.swift:250 button | "Clear kept Bloodbook sky" | "Clear kept sky" |
| Hub/MusicViews.swift:284 mic ask sheet | "While Bloodbook or Calm is open, Inly listens for music playing out loud and turns the bass into light. Nothing is recorded or saved, and nothing leaves this iPhone." | "While the sky or Calm is open, Inly listens for music playing out loud and turns the bass into light. Nothing is recorded or saved, and nothing leaves this iPhone." |
| Hub/MusicViews.swift:285 Shazam ask sheet | "While Mic mode listens, Shazam turns a few seconds of the music into a fingerprint on this iPhone and sends only that fingerprint to Apple to identify the song. No audio is sent or saved. Bloodbook's sky then follows that song." | "While Mic mode listens, Shazam turns a few seconds of the music into a fingerprint on this iPhone and sends only that fingerprint to Apple to identify the song. No audio is sent or saved. The sky then follows that song." |

Admin's legacy Music form (MusicViews.swift:138-148, `#if INLY_ADMIN`) isn't in the public app and is left as is.
### First H3r title: "Wanhope" (approved by Ry, Nov 29 2026)

Ry picked it in Inly All Hands on Nov 29 2026 ("The title winner is \"Wanhope\""). It stays up until the new year,
doesn't overlap another title, and the price is TBD.

| Where | Before | After |
|---|---|---|
| Hub/H3rTitleView.swift H3rCatalog.wanhope, title name (drawn as the title, in its own face once Marketing sets one) | none (no title) | "Wanhope" |
| H3rTitle.availableUntil (the time limit) | none | 00:00 Jan 1 2027, phone's local time (last day Dec 31 2026) |
| Price | none | none: stays out of the data and off screen until Ry sets it (Buy stays compiled out) |

H3r keeps its mark-only empty state until Wanhope's preview is live on Inly's own server: `H3rCatalog.current`
only returns a title that is inside its window and has a playable preview from an Inly-owned host.

### Wanhope title card (Ry's thumbs-up on Marketing's card, relayed by Marketing, Nov 29 2026)

Marketing reported Ry's thumbs-up on the Wanhope title card. It sits on draft PR 19 for Ry to see; nothing merges.

| Where | Before | After |
|---|---|---|
| Hub/H3rTitleView.swift H3rTitleCard (full-screen card before the preview) | none (no card) | "WANHOPE": the name "Wanhope" shown in caps, Aboreto Regular, #690008 on true black, tracking +110/1000 em, 45 pt (Dynamic Type up to 72 pt) |
| H3rTitleCard VoiceOver label | none | "Wanhope" |
| Title in the preview heading | "Wanhope" in SF Semibold | "Wanhope" in Aboreto Regular (same 34 pt, #690008) |

Aboreto Regular (SIL Open Font License 1.1, copyright 2022 The Aboreto Project Authors) is bundled in the Hub target
only, with its licence beside it: InlyHub/Fonts/OFL-Aboreto.txt. It is used for this title only; the UI stays SF.
Like the rest of the title, the card only shows once Wanhope's preview is live on an Inly-owned host.

### H3r action strings compiled out (Security, PR 19 review)

"Share", "Download", "Notify me" and "Buy" (Hub/H3rTitleView.swift H3rCopy) and their views now exist only when
INLY_H3R_SHARE / _DOWNLOAD / _NOTIFY / _BUY is set, so the shipped binary carries none of them.

Swift Charts series names in InlySessionsView aren't visible (the legend is hidden); Audio Graphs speak them.

## Hub SI header fix (draft PR 21, Nov 29 2026)

### Approved by Ry, Nov 29 2026 (applied)

Ry's yes ("clear", 11:29 AM ET, t114u) to both pairs below. Public Hub only; Admin keeps its wording
(`#if INLY_ADMIN`). The title "Inly SI" is not renamed, and the back arrow stays #690008.

| Where | Before | After |
|---|---|---|
| Hub/Theme.swift InlyModelCopy.line (public), shown on the Inly SI info page (CompanionView.swift CompanionProfileView, gated behind INLY_ZOEY_CHAT) and the About sheet (Panes.swift AboutView, not gated) | "Inly SI runs entirely on your iPhone using Inly’s own built-in replies. Inly is building its own model." | "Inly is building Zoey’s own model." |
| Hub/ProfileView.swift public Profile › Journal empty state (nativeBody) | "Hold or double-tap a line in the chat to keep it here, or start a new one." | "Start a new entry." |

Admin's Profile (legacyBody, ProfileView.swift:205) and PublicFrozenNav-20261119 keep the old lines.

### Approved by Ry, Nov 29 2026 (applied): Maps disclosure

Ry's yes ("clear", 11:51 AM ET, t120u) to the revised pair below. It replaces the first proposal (approved at 11:49 AM
ET, t118u, and briefly pushed as 4a0faf7c), which missed that saving a place sends the typed address to Apple, so
"Nothing else leaves this iPhone" would not have been true.

| Where | Before | After |
|---|---|---|
| Hub/InlyMaps.swift:18 InlyMapsPrefs.disclosure (Settings › Apple Maps travel times footer) | "Route start and destination go to Apple to get travel times. Nearby place searches send only a place type, like \"park\", and your rough location. Nothing else leaves this iPhone." | "Route start and destination, and the address of a place you save, go to Apple. Nearby place searches send what you type, like \"park\", and your rough location. Nothing else leaves this iPhone." |

### Approved by Ry, Nov 29 2026 (applied): location prompt

Ry's yes ("clear", 12:06 PM ET, t120s823) to the new NSLocationWhenInUseUsageDescription. It matches the Maps
footer: saving a place sends the typed address to Apple, and a nearby place search sends what you type, not
only a place type.

| Where | Before | After |
|---|---|---|
| InlyHub/Info.plist NSLocationWhenInUseUsageDescription | "Only if you turn on Apple Maps travel times, Inly uses your location while you're using the app to time trips to places like work and to show quiet places nearby. To get a travel time, the route's start and destination go to Apple. Nearby place searches send only a place type, like \"park\", and your rough location. Nothing else leaves this iPhone, and your location is never saved or used for ads." | "Only if you turn on Apple Maps travel times, Inly uses your location while you're using the app to time trips to places like work and to show quiet places nearby. To get a travel time, the route's start and destination go to Apple, and so does the address of a place you save. Nearby place searches send what you type, like \"park\", and your rough location. Nothing else leaves this iPhone, and your location is never saved or used for ads." |

### Follow-up (not applied): VoiceOver note on a failed save

Security (PR 21 at 73602e3a, non-blocker): when a save fails in Save address or Use where I am, add a text note
next to the haptic, like at :462 and :475, so VoiceOver users know. This is a string change and needs Ry's
before/after before it is applied.
