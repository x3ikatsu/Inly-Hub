# pub-screen-search — Find on this screen

**Status:** Code and review item are in the Admin sources, awaiting the one big push. **Not installed** on the iPhone, and nothing was pushed to Inly Admin on the phone.

**Public app:** Unchanged. Public build 271054 is untouched. The feature is Admin-only (`INLY_ADMIN`) until Ry confirms this item with Face ID as part of the combined push.

**Inspiration:** Lens 1.2's "double-tap space to search inside a website" (Ry, t543u = B), with the later rule "make it intuitive, no false inputs" (t544u).

---

## What changed and why

Inly had no way to find a word on the current screen. Ry asked for a Lens-style shortcut: when the keyboard is up, a double-tap of the space bar opens find-in-screen (Memories, Inly SI chat, a Bloodbook chapter, Goals, and any other visible screen). When the keyboard is down, there should be an easy, Apple-native control.

The hard requirement was **no false inputs**. Normal typing must never open find. iOS turns a double space after a word into a period (`hello  ` → `hello. `), so hijacking every double space would fight that shortcut and typo-correct people's sentences.

The design therefore:

1. **Never intercepts space** while a text field is focused and already has text. Fast typing, a double space between words, and the iOS period shortcut cannot open find.
2. **Only treats a space gesture as find** when both taps land in a tight window (250 ms or less), with no other key in between, and only if the field was empty beforehand or no composing field is focused.
3. If that empty-field double-tap does open find, **any spaces that were just inserted are removed**, a **light haptic** plays, VoiceOver announces "Find on this screen," and a **clear find bar** slides in so it is obvious what happened.
4. Because Home already uses pull-to-refresh for the logo, a second "pull down to search" on Home would clash. The always-visible control is a **magnifying glass** in the top trailing corner (shifted left of a trailing nav-bar button when one is present). Tapping it opens the same find bar, with no risk of a false input.

Software-keyboard space events are not delivered as `UIPress` on iOS; they only show up as text changes in the focused field. That is why the space shortcut is implemented from `UITextField` / `UITextView` text-change notifications, and why it is **not** armed inside a field the person is already composing in. In those fields, the magnifier is the reliable path.

Find itself is a local, case- and diacritic-insensitive scan of visible text on this iPhone. Nothing is sent off the device. There is no network, no new permission, and no change to the public target.

---

## User-visible behavior

All of this is visible only in **Inly Admin**, after the combined push. The look is Admin's thin glowing red on black.

- A circular **magnifying glass** sits in the top trailing area of the current window (including sheets). Accessibility label: "Find on this screen".
- Tapping it opens a find bar at the top: field placeholder **"Find on this screen"**, a match count (`1 of 12` or `No matches`), previous/next chevrons, and a Close (x) button.
- Matches on the current screen are ringed with a thin glowing red highlight. The current match is brighter. Previous/Next jump between them and scroll the match into view, with a light selection haptic.
- When the keyboard is up on an **empty** field (or no composing field is focused), a deliberate double-tap of the space bar (≤ 250 ms, no other key in between) opens the same find bar, undoes the inserted spaces, and plays a light impact haptic. A single space, a slow second space, or any letter in between does nothing special.
- While typing in a field that already has text, the space bar behaves exactly as iOS usually does, including the period shortcut. Find does not open.
- The find field itself is ignored by the space detector, so typing a query cannot retrigger find.
- Reduce Motion replaces the find bar's slide with a fade.
- Home's pull-to-refresh is unchanged. The magnifier is the no-keyboard control there.

User-facing strings: "Find on this screen", "No matches", "1 of N", "Previous match", "Next match", "Close find". The reserved product word is not used in this copy.

---

## Files touched

### New (Admin-only; not in the public InlyHub target)

- `InlyAdmin/InlyAdmin/AdminPipeline/ScreenSearch/SpaceSearchDetector.swift` — Pure Foundation rules and text-edit classifier. Testable without UIKit.
- `InlyAdmin/InlyAdmin/AdminPipeline/ScreenSearch/ScreenSearchSession.swift` — Session, window indexer, text-field hook, undo, haptics, highlight targets, magnifier placement.
- `InlyAdmin/InlyAdmin/AdminPipeline/ScreenSearch/ScreenSearchChrome.swift` — Passthrough overlay window, magnifier, find bar, highlight rings. `ScreenSearchHost` view modifier.
- `Tools/ScreenSearchEval/SpaceSearchDetectorTests.swift` — Command-line tests for false-positive and trigger cases. Not part of the app target.

### Edited

- `InlyHub/Hub/HubRootView.swift` — One `#if INLY_ADMIN` hook only: `.modifier(ScreenSearchHost())` next to the existing SI · Admin chip. Compiled out of the public app.
- `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` — New seed `pub-screen-search`, state `awaiting-confirm`. No overlap with an existing item; appended, not merged over another id.

### Safety copy (not shipped)

- `ios/.safety-screensearch-2026-11-17/` — Copies of `PublicUpdateStore.swift` and `HubRootView.swift` taken before those edits.

### This changelog

- `ios/CHANGELOG-BIGPUSH/pub-screen-search.md`

---

## Permissions or privacy changes

- **None.** No new Info.plist keys, entitlements, camera, microphone, location, or network usage.
- Find walks the on-screen view tree for already-visible text (labels, text views, accessibility labels) and keeps the query and matches in memory only. Nothing is written to disk, logged, or sent off the iPhone.
- The find chrome window is excluded from the index so the find bar does not match itself.
- Privacy policy: no change required for this item.

---

## Risks

- **False inputs (mitigated, tested).** The detector refuses any space event while a composing field already has text, refuses the period shortcut even if mis-classified timing is tight, and only fires on two spaces in ≤ 250 ms with no other key in between. Unit tests cover fast typing, double spaces between words, the period shortcut, a letter between spaces, a slow second space, and the 250 ms boundary.
- **Software-keyboard limits.** iOS does not deliver software-keyboard space as a press event. The hook watches text changes and then undoes. If a future iOS version inserts the two spaces and the period in an unexpected single edit on an empty field, the classifier treats `. ` from an empty field as a period shortcut and will **not** open find (the magnifier remains available).
- **SwiftUI binding after undo.** Clearing an empty field back to `""` goes through `editingChanged` / `textDidChange` with an undo re-entry guard. A rare SwiftUI field could flash a space before it is removed; the find bar still opens and the field is resigned.
- **Highlight frames.** Hits are reindexed while find is open (about 10 fps) so scrolling stays roughly aligned. Fast flings may lag by a frame. Off-screen matches in a scroll view are included and are scrolled into view on Previous/Next.
- **Magnifier vs. trailing controls.** Placement moves left of a visible navigation-bar trailing item (about 58 pt inset). On Home, where that bar is hidden, it sits at a 16 pt trailing inset on the logo row. A custom trailing control that is not a `UINavigationBar` button could still overlap; it is a pass-through window and can be closed or ignored.
- **Home pull-to-refresh.** This item deliberately does **not** add a global pull-down-to-search, so it cannot steal Home's refresh gesture.
- **Shared project.** Other workers are editing the same Admin project (refresh logo, grabber, living artwork, and later features). The Hub hook is a two-line addition inside the existing `#if INLY_ADMIN` block to reduce merge risk. If that hook is lost in a later edit, the feature will not appear until it is restored. The review item must stay in `PublicUpdateStore.swift` for the combined push.
- **Disk / install.** This work was not installed on the iPhone, per the one-big-push rule.

---

## How to test

### Unit tests (no simulator)

From the project, compile the detector and the test main (this is not an `xcodebuild`):

```
swiftc -parse-as-library \
  InlyAdmin/InlyAdmin/AdminPipeline/ScreenSearch/SpaceSearchDetector.swift \
  Tools/ScreenSearchEval/SpaceSearchDetectorTests.swift \
  -o /tmp/inly-screensearch-eval/SpaceSearchDetectorTests \
  && /tmp/inly-screensearch-eval/SpaceSearchDetectorTests
```

Expected line: `SpaceSearchDetectorTests: all false-positive and trigger cases passed.`

Cases covered:

- Fast typing (`the cat`) never opens find.
- A double space between words never opens find.
- The iOS period shortcut (`hello ` → `hello. `) never opens find.
- A letter between two spaces, even inside 250 ms, never opens find.
- An empty field, two spaces 100 ms apart, opens find and requests undo of two spaces.
- An empty field, two spaces 400 ms apart, does not open find.
- A single space on an empty field is kept; a later letter does not open find.
- Exactly 250 ms still counts; 251 ms does not.
- With no field focused, a tight double-tap still opens find (hardware-style).

### Simulator (Admin only)

1. Build Inly Admin for the simulator with a **separate** DerivedData folder (for example `/tmp/inly-screensearch-dd`). Do not run this `xcodebuild` while another one is already running.
2. Launch Inly Admin in **one** simulator (do not install to the physical iPhone).
3. On Home, confirm the magnifying glass is in the top trailing corner and that pull-to-refresh still drives the logo, not find.
4. Tap the magnifier: the find bar should slide in (or fade, if Reduce Motion is on). Type a word that appears on the feed; matches should highlight; up/down should move between them; Close should dismiss the bar.
5. Open Inly SI. In the empty composer, type a quick double-tap of space: the composer should stay empty, a light haptic should fire, and the find bar should open. Type a query that appears in the thread; confirm highlights and next/previous.
6. In the same composer, type `hello` then two spaces: you should get `hello. ` (or `hello  ` if the shortcut is off), and find must **not** open.
7. Type quickly with spaces between words; find must not open.
8. Repeat the magnifier path on Memories (What I remember), a Bloodbook chapter, and Goals / Future Self.
9. Confirm the review item **Find on this screen** (`pub-screen-search`) is listed in Inly Admin as awaiting Face ID, and that the public InlyHub target still compiles without `INLY_ADMIN` and without these Admin files.

### Device build (no install)

Build Inly Admin for generic iOS / `iphoneos` with `ARCHS=arm64` and a separate DerivedData folder, then **stop**. Do not `devicectl device install`, and do not launch on the iPhone. The combined push will install later.

---

## Build and verification log

Times below are America/New_York, 17 Nov 2026.

- Unit tests: **passed**, 6:44 PM. `SpaceSearchDetectorTests: all false-positive and trigger cases passed.` Covers fast typing, double spaces between words, the iOS period shortcut, a letter between spaces, empty-field timing, and the 250 ms boundary.
- Full Inly Admin simulator build: **failed**, 7:04 PM, 16 errors. Four were in this item (Swift 6 `sending 'note'` on notification hops, plus a later CADisplayLink isolation error). Those are fixed in `ScreenSearchSession.swift`. The rest were from other in-progress work in the same project (`LivingWorldChip`, `LivingWorlds`, `LivePictureHost`, `LivePictureRouter`, a Sync sendability error, and a `CompanionView` type-check timeout). This item cannot be linked into a full Admin app until those compile. The failed Admin DerivedData was deleted afterwards.
- Feature compile / simulator stills: a small Admin-themed preview host (`Tools/ScreenSearchEval/Preview`) compiles the real ScreenSearch sources. **BUILD SUCCEEDED** at 7:06 PM and again at 7:11 PM. First stills (7:07 PM) showed the magnifier and the find bar on a Memories-like screen. Two bugs showed up and were fixed in source: the find bar sat under the status bar, and SwiftUI text was not indexed so "rain" reported "No matches." A visited-set was also added so the indexer cannot recurse. A second stills pass on the shared simulator (7:12 PM) captured a blank/transition frame because other work was using the same simulator and the Mac was below the 4 GB floor; those frames should not be treated as product shots. Re-recording was held until disk and the simulator are free.
- Device build of Inly Admin: **not run**. It would have failed on the same foreign errors and would have dropped the Mac under 4 GB free. No install was performed.
- Install to iPhone / push to Inly Admin on the phone: **not done**, by instruction (one big push).
- Mac free space after cleanup of this item's failed Admin DerivedData: later dipped again as other builds ran (around 2.4–4.8 GB during the evening).
