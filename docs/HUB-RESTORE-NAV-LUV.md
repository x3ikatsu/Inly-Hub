# Hub restore: nav + LUV (branch cursor/hub-restore-nav-luv, off 2129cd87)

Ry, 29 Nov 2026: TestFlight 1.0.0 (271081) from 2129cd87 was missing the X-style nav and LUV content ("day 0 problem").

## Nav
- Brought in the 12:59 PM ET nav branch as rebased onto 2129cd87 (pr22-plan-rebased-onto-2129cd87, 8 commits,
  cherry-picked clean, no conflicts). 2129cd87's Ry-approved location prompt (Info.plist) is unchanged.
- That branch had made the public hold LUV-only, which dropped the H3r world switch already at 2129cd87. Restored:
  holding H3r opens the world switch again (H3r, Bloodbook, REDROOM, logos only, #690008 splash; H3rWorlds.swift and
  TabHoldMenu.swift unchanged). VoiceOver gets the same hold. Home still has no hold (profile is the in-screen button).
- Hold is 0.30 s (LUV and H3r look-specs); the branch had 0.45 s.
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
