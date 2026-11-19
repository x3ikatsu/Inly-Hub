# pub-sheet-grabber — Sheet handle and Close button

Item id: `pub-sheet-grabber`  
State: awaiting confirm in `PublicUpdateStore.swift`  
Public app: unchanged (still 271054) until this item is confirmed as part of the one big push  
Admin on phone: not installed; this change is held for the combined push

## What changed and why

Sheets such as Future Self were showing two stacked grabber bars at the top. The longer gray line is Apple's system drag indicator. Underneath it sat a shorter custom `Capsule` (36×5, white at 28% opacity) drawn in the sheet's own header. Ry reported this on Future Self (t520u) and later said it was still visible in both the public app (271054) and Inly Admin 19 (t538u).

An earlier source change (17 Nov 2026, 3:19 PM ET) already removed that custom capsule from `FutureSelfView` and moved Close into the leading corner with a 44-point target, with the title centered. `MemoryNotesView` got the same Close layout. Simulator after-shots from that pass show a single system handle. That compiled fix never made it into the Admin 19 binary on the iPhone (19 was built and later reinstalled after the Mac's disk filled, without a rebuild from the 3:19 PM sources). Public 271054 was built earlier the same day for the on-device model and was correctly left unchanged pending Face ID, so it still contains the custom capsule.

This follow-up does two things:

1. Keeps the earlier Future Self / What I remember header fix.
2. Standardizes every Inly sheet on one shared modifier, `hubSheetChrome()`, so a custom handle cannot come back on some screens and be missed on others.

`hubSheetChrome()` applies the system `.presentationDragIndicator(.visible)` only, plus Inly's existing sheet background (Liquid Glass on iOS 26+, opaque Inly black on older iOS) and dark color scheme. There is no custom bar in the header.

## User-visible behavior

- One Apple-style handle at the top of a sheet. No second, shorter bar under it.
- Future Self and What I remember: Close (x) stays in the leading corner with a 44-point hit target; the title stays centered.
- The same system handle is used on Notes, Your sessions, Settings, About, Profile, journal editor, profile edit, Daily, Music permission sheets, Maps add-place, Calm sound, Inly SI About and privacy, and Admin pair and goal sheets.
- Full-screen covers (Calm breathing, Wind down, camera) are unchanged and have no handle, as before.
- The system share sheet is unchanged.
- Nothing about this item leaves the iPhone. No new network, Health, microphone, or location use.

## Files touched

Shared chrome:

- `InlyHub/Hub/Theme.swift` — added `hubSheetChrome()` next to `hubSheetBackground()`.

Presentation sites now call `hubSheetChrome()` instead of repeating background + indicator + dark scheme (or only a background):

- `InlyHub/Hub/HubRootView.swift` — Settings / About / Profile (`homeSheet`), Daily, Notes, What I remember, Future Self, Your sessions
- `InlyHub/Hub/ProfileView.swift` — Your sessions (from Profile), profile edit, journal editor
- `InlyHub/Hub/MusicViews.swift` — Music permission sheet
- `InlyHub/Hub/InlyMaps.swift` — add-place sheet
- `InlyHub/Hub/CalmBreathingView.swift` and `InlyHub/Hub/CalmWhisper.swift` — Calm sound sheet (modifier is also on `CalmSoundSettings` itself)
- `InlyHub/Hub/InlyVoiceSettings.swift` — Calm sound from Voice
- `InlyHub/Hub/InlySIFirstUse.swift` — About Inly SI and privacy policy sheets
- `InlyAdmin/InlyAdmin/AdminPipeline/AdminPipelineView.swift` — pair-with-Mac and edit-goal sheets

Already fixed earlier in this item, not re-edited in this pass:

- `InlyHub/Hub/FutureSelfView.swift` — custom capsule removed; Close 44 pt, title centered
- `InlyHub/Hub/MemoryNotesView.swift` — same Close / title layout (it did not have its own custom capsule)

Catalog:

- `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` — existing item `pub-sheet-grabber` updated in place (not a second item)

Safety copies (not compiled):

- `ios/.safety-grabber-v2-2026-11-17/`

## Permissions or privacy changes

None. No new Info.plist keys, entitlements, PrivacyInfo entries, or policy text. The change is layout only.

## Risks

- iOS 26/27 Liquid Glass already draws a sheet handle. Forcing `.presentationDragIndicator(.visible)` is the documented way to show the one system indicator; it should not add a second one. If a particular OS build ever doubled it, the fix would be to hide the indicator and keep only the system chrome, still through `hubSheetChrome()`.
- Settings, About, and Daily previously had no explicit drag indicator. They now show the system handle, which matches Apple's style for a sheet.
- Nested sheets (for example Future Self opened from Settings) can still show the underlying sheet's top edge. That is system behavior, not a second custom handle.
- Other in-progress items also edit `HubRootView.swift` and `PublicUpdateStore.swift`. The sheet-chrome block and this catalog item must be preserved when those land.

## How to test

Simulator hooks (Admin Debug, `-inlySkipLaunch YES` is a screenshot hook only; do not use SkipLock / CleanChat / DemoRule on a device install):

- `-inlyOpen futureself` — Future Self: one handle, Close in the leading corner, title centered. Compare with public 271054, which still has the shorter custom bar under the system handle.
- `-inlyOpen memories` — What I remember: one handle, same Close / title layout.
- `-inlyOpen sessions` — Your sessions: one handle.
- `-inlyOpen settings` — Settings: one handle; from here open Notes and Future Self and confirm each presented sheet still has only one handle.
- `-inlyOpen about` — About: one handle.
- `-inlyOpen profile` — Profile: one handle; open the journal editor and profile edit and confirm one handle each.
- Voice → Calm sound, Maps → add a place, Music permission, Inly SI About / privacy, and Admin pair / edit goal: one handle each.

Confirm there is no 36×5 custom capsule in any sheet header, and that full-screen Calm / Wind down still have no handle.

Screenshots from this pass (when captured) belong in `/workspace/inly/ui/grabber/v2/`.

## Build notes

- Build Admin for device with `ARCHS=arm64` and `DEVELOPMENT_TEAM=PSX3PDT778`. Do not pass a quoted `ARCHS[sdk=iphoneos*]` on the command line; the project already sets that, and quoting it has made architecture parsing fail.
- This item was not installed on the iPhone and was not pushed to Inly Admin on the phone. It waits for the one combined push.

## Verification status (17 Nov 2026, 7:05 PM ET)

- Source and this changelog are in the tree. The review item `pub-sheet-grabber` is updated in place in `PublicUpdateStore.swift`.
- Not installed on the iPhone, and not pushed to Inly Admin on the phone, per the one-big-push rule (t558u, t559u).
- A fresh simulator screenshot pass and a successful device build of this tree were not completed in this pass. The Mac was at about 4.5 GB free, with roughly 7 GB already held in other agents' DerivedData folders (`/tmp/inly-living-art-dd`, `/tmp/inly-screensearch-dd`, `/tmp/inly-proactive-dd`, `/tmp/inly-livepicture-dd`), and sibling xcodebuilds were running or failing for unrelated files (for example `LivingArt.swift` actor isolation). Starting another DerivedData folder would have gone under the 4 GB free floor.
- Earlier simulator after-shots from the 3:19 PM ET header fix (custom capsule removed) already showed a single system handle on Future Self and What I remember. Those shots are under `ios/ui-shots/after_futureself.png` and `after_memories.png`. The shared `hubSheetChrome()` modifier still needs a fresh screenshot pass of every sheet, and a device `arm64` build, as part of the combined push.
