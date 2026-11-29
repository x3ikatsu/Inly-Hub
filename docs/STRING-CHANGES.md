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

### Left as is (needs Ry's call)

These still name Bloodbook in prose or outside the Hub screens. They aren't labels, so they weren't changed here:
- Lock-screen notification title "Bloodbook" (WeeklyCheckIn.swift:13, approved list in COMSEC/InlyComsecShield.swift:197). A notification can't show a mark.
- Privacy policy section "Bloodbook" (PrivacyPolicyView.swift:123), a legal text.
- Settings > Music toggles "Bloodbook sky follows the song" / "Clear kept Bloodbook sky" and footer prose (public calmForm).
- Swift Charts series names in InlySessionsView (legend hidden, so not visible; spoken by Audio Graphs).
