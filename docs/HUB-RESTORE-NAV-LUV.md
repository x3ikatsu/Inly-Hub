# Hub restore: nav + LUV (branch cursor/hub-restore-nav-luv, off 2129cd87)

Ry, 29 Nov 2026: TestFlight 1.0.0 (271081) from 2129cd87 was missing the X-style nav and LUV content ("day 0 problem").

## Nav
- Brought in the 12:59 PM ET nav branch as rebased onto 2129cd87 (pr22-plan-rebased-onto-2129cd87, 8 commits,
  cherry-picked clean, no conflicts). 2129cd87's Ry-approved location prompt (Info.plist) is unchanged.
- That branch had made the public hold LUV-only, which dropped the H3r world switch already at 2129cd87. Restored:
  holding H3r opens the world switch again (H3r, Bloodbook, REDROOM, logos only, #690008 splash; H3rWorlds.swift and
  TabHoldMenu.swift unchanged). VoiceOver gets the same hold. Home still has no hold (profile is the in-screen button).
- Hold was 0.30 s (LUV and H3r look-specs; the 12:59 branch had 0.45 s). As of the 2x-quicker nav pass (below), it is 0.15 s.
- Rules live in HubNavPolicy.swift so Linux can test them.
- Not included: the Zoey logo set (origin/cursor/home-logo-zoey, 6aac4ed/c915e03). It is not in 2129cd87, it is behind
  INLY_ZOEY_CHAT (public chat is compiled out), and it is not part of Ry's nav spec.

## LUV
- Marketing's v2 set, 8 JPGs, 2048 px long edge, bytes unchanged (Assets.xcassets/LuvLookbook, checked against
  Tools/LuvLookbookLinux/luv-assets.sha256). No 05 exists.
- LUV page: 09 stair train. Lookbook: 07 void and 09 stair train first (Ry's locked finals), then 01 02 03 04 06 08,
  swiped sideways, every frame whole (never cropped) with a CONCEPT chip. Drops: 07 void + "No drop is out yet."
  Collections: unchanged calm room (no collection is out).
- Fixes from Ry's video: re-tap never blanks LUV; the invisible tap-to-dismiss layer over LUV rooms is gone (it ate the
  first tap, so the menu needed two); pages cross-fade; the room glyph's glow has bleed room; the LUV title sits under
  the top safe area.

## Tests
- Tools/LuvLookbookLinux/run.sh (Linux or Mac): 8 asset hashes + 11 XCTest cases. 20/20 deliberate breaks caught.

## Nav timing, 2x quicker (Ry, 29 Nov 2026, 9:21 PM ET)

Ry: "the nav just needs to be like 2x quicker." Spring `response` is halved and `dampingFraction` is unchanged, so the curve feels the same, just twice as fast. Springs set by stiffness would use 4x stiffness (none in the nav path). Ease/linear durations are halved. Haptics still fire at the same moments (select on a tab change; hold-recognized the instant the hold is recognized; pick-commit when a hold-menu row is chosen). Settings, Music, notes, Bloodbook play, the 1.00 s world splash, the Home mark, and chat motion are unchanged.

| Token / site | Before | After |
|---|---|---|
| `HubNavPolicy.publicHoldDelay` (H3r / LUV hold-to-switch) | 0.30 s | 0.15 s |
| `HubTheme.navEase` (was `ease` on tab / LUV room / re-tap) | duration 0.44 s | 0.22 s |
| `HubTheme.navSpring` (was `spring` on bar hide/show and Home menu) | response 0.46, damping 0.86 | response 0.23, damping 0.86 |
| `HubTheme.navSnappy` (was `snappy` on tab switch and profile chevron) | response 0.28, damping 0.90 | response 0.14, damping 0.90 |
| `HubTheme.navStateIn` (was `stateIn` on H3r world split) | duration 0.64 s | 0.32 s |
| `HubMotion.popIn` (hold menu and profile popover open) | response 0.25, damping 0.74 | response 0.125, damping 0.74 |
| `HubMotion.popOut` (hold menu and profile popover close) | response 0.22, damping 0.95 | response 0.11, damping 0.95 |
| `HubMotion.fadeOut` (those closes under Reduce Motion) | duration 0.16 s | 0.08 s |
| Pill bar hide/show, Reduce Motion | easeOut 0.18 s | 0.09 s |
| Pill pressed spring | response 0.22 / 0.20, damping 0.70 | 0.11 / 0.10, damping 0.70 |
| Pill minimized spring | response 0.34, damping 0.86 | 0.17, damping 0.86 |
| Pill highlight spring | response 0.32, damping 0.78 | 0.16, damping 0.78 |
| Pill highlight, interactive | response 0.18, damping 0.86 | 0.09, damping 0.86 |
| H3r hold-menu row light before commit | 0.15 s | 0.075 s |
| H3r hold-menu card dismiss | easeOut 0.15 s | 0.075 s |
