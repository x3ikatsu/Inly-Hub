# Bloodbook online: design note for Inly Security (PLANNED, off)

Status: client scaffolding only, behind a flag that is off in every public build. No networking, no location,
no nearby radio and no server code exist yet. Nothing below runs until Security has tested it end to end.

## What it is
- **Synced lightning:** people in the same area see the same lightning strike at the same moment.
- **Posts:** an anonymous Post travels further the closer you were to another player.
- **The line:** a thin Inly Red (#690008) Liquid Glass line floats just above the Hub nav while Bloodbook is
  open; that is where a Post would arrive.

## Flag
- Compile-time: `INLY_BB_ONLINE` (not set in any scheme).
- Runtime, DEBUG builds only: `-inlyBBOnline YES`.
- `BloodbookOnline.enabled` is `false` unless both are set. Release builds always read `false`.
- Code: `InlyHub/Hub/BloodbookOnlineCore.swift` (types), `InlyHub/Hub/BloodbookPostLine.swift` (the line),
  placed by `BloodbookSkyView` above the dock, so no nav file changes.

## Data that would leave the phone (all of it)
| Field | What | Kept by server |
|---|---|---|
| `square` | Location rounded **on the phone** to a 3 km x 3 km square (`BBOnlineSquare`, integer x/y only) | Wiped within minutes |
| `session` | Random 128-bit ID, new every Bloodbook session, never stored on the phone, not tied to the person, account, device or username (`BBOnlineSessionID`) | Wiped within minutes |
| A Post | `id`, `square`, `rings` (reach), short text. No name, account, device ID or coordinate (`BBOnlinePost`) | Until it expires; anonymous |

That is the whole `BBOnlineHello`: `{square, session}`. A unit test checks the encoded hello has exactly those
two keys. Exact location never leaves the phone. No IP address is stored (server logging must drop it; Security to
confirm at the edge). Nothing per user is stored: no account, no history, no list of squares visited.

## Proximity method
1. **Same area (coarse):** the phone rounds its location to a square (rows are fixed latitude bands; columns use the
   row's centre latitude so every point in a square maps to the same pair). Only the square is sent.
2. **Lightning:** the server picks a seed and a server time and fires `BBOnlineStrike{square, fireAt, seed, power}`
   to everyone in that square. Each phone converts `fireAt` with its measured clock offset and drops the bolt into
   its own sky, so everyone sees the same strike at the same moment.
3. **Right next to each other:** confirmed **only by the two phones** over Apple short-range radio (Nearby
   Interaction for distance, MultipeerConnectivity to exchange a one-time token). The server never decides who is
   next to whom.
4. **Post reach** (`BBPostReach.rings`): same square only = 0 rings (just your square); confirmed within 10 m = 1 ring
   (3x3 squares); within 3 m = 2 rings (5x5); within 1 m = 3 rings (7x7).

## Safety
- Posts are anonymous, with **block** and **report** on every Post (`BBOnlineTransport.block/report`), as Apple
  requires for content between users.
- Opt in once on the single consent screen; off by default. Stay saves, the hunt, the body and Zoey stay on the phone
  and are never part of online.
- Location permission: "When In Use" only, reduced accuracy is enough for a 3 km square.

## Open questions for Security
- **Reach claims:** the radio proof happens phone to phone, so the server must not just trust a phone saying "I was
  1 m away". Proposal: both phones sign the same one-time token over MultipeerConnectivity; the server accepts a
  higher reach only with both signatures, then forgets the token. Your call on the scheme.
- Square edges: two people across a square border share no strikes. Option: also fire to the 8 neighbours at lower
  power. Your call on whether that leaks more than it is worth.
- Clock offset: measured from the strike channel's own timestamps; no extra request.
- Abuse rate limits per session ID without storing anything longer than the wipe window.

## Security review answers (Dec 1 2026, 7:24 AM ET) — approved to build behind the flag
- Reach claims: two signatures. Each phone makes a throwaway per-session signing key; both sign {both session IDs, square, server nonce (~60 s expiry)}. Server accepts once, then forgets. Two-phone faking is accepted risk (only buys farther anonymous Post reach). Cap: one reach upgrade per session every few minutes. No App Attest / device ID unless real abuse appears.
- Square edges: fire to the 8 neighbouring squares at lower power.
- Rate limits: in memory for the wipe window only, never on disk.
- Before live: confirm IPs dropped at the edge; consent screen must mention Nearby Interaction (iOS shows its own prompt).
- Send Security the online code when written for end-to-end test.
