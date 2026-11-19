# pub-her-look-around — Look around Bloodbook and RR, find the pins

Item id: `pub-her-look-around`  
Title in Admin: Look around Bloodbook and RR, find the pins  
State: awaiting confirm in `PublicUpdateStore.swift` (inserted right after `pub-her-living-worlds`)  
Public app: unchanged (still 271054) until Ry confirms this item with Face ID as part of the one big push  
Admin on phone: **not installed**; held for the combined push  
Date: 17 Nov 2026, America/New_York (code finished about 8:05 PM ET)

Ry's words:

- t567u: "In BB and RR, using a toggle switch, you can either drag the screen or use you phone to look around. And if your using BB, using the 'Deeper' method you can look around and find thoes pins your we're talking about."
- t568u: "its always dynamic, even the world it builds each time."
- t569u: "lighting fills the seen, you suddenly get 'glitch' to a different location, (Inly SI's voice) 'Suck it up buttercup, someone else is gonna get it'"

## Merged with (voice-call merge rule)

This item builds on two earlier items and overrides neither:

- **pub-her-living-art** (camera, ink, Deeper zoom 1.36× / 1.76×, Enough ease-out, Reduce Motion crossfade, offscreen and Low Power pauses): kept exactly. This item adds a camera *focus* (x and y) and a zoom *floor* to the same `LivingArtLook.State`, eased on the same display clock, plus a one-flash glitch input. All new inputs default to "no change", so with look-around off (always, in the public app) every frame is identical to pub-her-living-art.
- **pub-her-living-worlds** (reports, in-story sources and reliability, Believe / Doubt, Stay / Deeper / Enough on the world, weather lean): kept exactly. Pins are living-worlds reports; a found pin is added to the world's record through a new `LivingWorlds.plant`, and Believe / Doubt goes through the existing `LivingWorlds.believe`, so tension reacts the same way and the board shows found pins too. The world's seed, step, tension and past beliefs feed this item's world seed.
- **pub-her-bb-rr** (the BB/RR switch) is untouched.

Merge candidates before the push (README cross-item notes): living-art + living-worlds + look-around are one H3r story now and could ship as one confirm if Ry prefers.

## What changed and why

Ry wants to explore Bloodbook and RR, not just watch them: look around by finger or by moving the phone, hunt for the in-story pins in Deeper, and have every visit feel like a new place. Then, rarely, lightning takes the place away.

## User-visible behavior

**Look-around switch (Bloodbook and RR).** A small black capsule at the top right, level with the Bloodbook title (RR: level with the date), with two icons: Drag (hand) and Motion (gyroscope). Haptic on change. The choice is remembered (`inly.lookAround.mode`) and shared by Bloodbook and RR.

- **Drag:** the picture follows the finger exactly (the ink stays under your finger), then holds where you left it.
- **Motion:** turning the iPhone right looks right; tilting its top away looks up. It starts from however you were holding the phone when Motion was turned on (or when Bloodbook came back on screen), is smoothed, and about 26° reaches the edge. It never shows past the edge of the artwork.
- To leave room to look, the camera sits at a minimum zoom of 1.14×; Deeper still goes to 1.36× and 1.76×.
- Only the picture moves. The Bloodbook title, weather caption, music tag, living-world chip, Stay / Deeper / Enough, RR's date, R mark and copy, and the BB/RR switch stay where they are.
- **Reduce Motion:** Motion becomes a subtle shift (about a fifth of the travel, heavily smoothed); Drag still works fully, in either mode.
- **Low Power Mode, offscreen, background:** motion updates stop (no gyro use). Drag still works.

**A world built fresh each visit (t568u).** Nothing is fixed. Each visit builds a new world on this iPhone: a new camera framing within the artwork, new pin positions and counts, new reports and a new reliability mix, and (when there is no kept Stay) a new Bloodbook sky. It's seeded from:

- the local hour; the weather (only with the existing weather opt-in; otherwise "unknown"); the moon's age (computed on the phone);
- the living world's own seed, step and tension; minutes since the last visit;
- past Believe / Doubt: how often wrong-on-purpose reports were believed (credulity) and reliable ones doubted (skepticism);
- a per-world visit counter, so two visits never repeat.

The world evolves rather than being random: a reader who believes too easily gets more wrong-on-purpose pins; a storm adds a pin at the second Deeper and raises the glitch odds; a tense world hides more pins at the first Deeper. Within one session the world holds still while you look around. It's rebuilt on the next visit (back after more than 10 minutes away), and after Enough-then-return. Switching BB → RR → BB in between keeps it. A kept Stay keeps its own sky; only framing and pins are new.

**Pin hunt in Bloodbook's Deeper.** Pins are placed in the artwork (world space), so they stay put while you look around and zoom.

- First Deeper reveals 2–4 pins; the second Deeper adds 2–4 more that are less reliable (a broken stroke). On average, first-layer pins read 0.58 reliable and second-layer pins 0.20 (eval over 400 worlds).
- Thin glowing red marks on black (Inly red core with a soft hot-red glow, a short crossbar). Faint at first, stronger the deeper you are and the nearer the middle of the view. A gentle shimmer, off under Reduce Motion.
- Find one by tapping it, or by holding it in the middle of the view for 0.7 s (works in Motion mode). Light haptic, a VoiceOver announcement, and the report opens in a sheet: "Bloodbook · found in Deeper 1/2", headline, body, the shared `SourceTag` (in-story source, reliability, why, marked fictional), Believe / Doubt, and "Fiction. Nothing here is real. Some sources are wrong on purpose. You decide what to believe."
- Count under the chip: "2 of 5 found" (only while Deeper).
- Enough eases the camera out (pub-her-living-art), fades the pins and count away, and marks the world for rebuilding.
- RR gets look-around and a fresh framing each visit, but **no pins**. RR has no Deeper control or zoom of its own, so pins there would have nothing to reveal them; adding them would need an RR Deeper, which is a design change for Ry to decide.
- Bloodbook is still named Bloodbook, and everything is labelled fiction.

**Lightning glitch (t569u).** Rare, only in Bloodbook, only in Deeper:

- Triggers: a 5-second seeded check (from the world's seed, so a run is reproducible) with a chance built from the world's own per-minute odds (2–11%), plus more in a storm outside, after 2 minutes Deeper, and more after 5 minutes. Never in the first 20 s of Deeper, never within 3 minutes of the last glitch, never on a kept Stay, never while unraveling, and never before the first-run intro has been shown (`inly.seenOpen`).
- What you see: a strong haptic (heavy impact + warning), lightning floods the scene with one pale flash, a few horizontal bands tear sideways, and you're cut to a freshly generated location (new world seed derived from the old one, new framing, new sky, same depth). Pins you hadn't found are lost. Then Inly SI says "Suck it up buttercup, someone else is gonna get it.", with the line captioned on screen for about 4 seconds.
- Image only: the flash and tear are in the Bloodbook composite shader. The title, chip, controls and switch don't move or flash.
- **Photosensitivity (WCAG 2.3.1):** at most one flash per glitch, glitches at least 3 minutes apart (far under three flashes a second). The flash goes toward a pale, low-saturation white (1.0, 0.95, 0.93) and never toward saturated red. The tear pattern changes at most every 0.4 s and only desaturates and shifts bands. With Bloodbook's "Reduce flashing" or the system's Dim Flashing Lights, the flash is capped at a quarter of its strength.
- **Reduce Motion:** no flash and no tear; a soft fade through black (0.5 s out, 0.6 s back).
- **Voice:** the bundled on-device Inly SI voice (the same tiny-voca F2 voice as the Calm lines, rendered on Ry's own machines and checked by on-device speech recognition as "Suck it up, Buttercup. Someone else is gonna get it."). It plays only when the Inly SI voice is on (`CalmAudioPrefs.voiceAudible`, the existing voice level settings), at that volume. It uses the ambient audio category, which the silent switch mutes, unless Bloodbook's audio is already in another category (Mic mode). With VoiceOver on, the line is announced instead of played. Captions always show.

## InlySICore (not an isolated feature)

Every event is recorded straight into `InlySICoreRuntime.shared` under the existing living-worlds capability (`bb.living-worlds`), with `fiction=true`, `item=pub-her-look-around` and an `event` field, using kinds the core already declares (so no core package edits while the core worker is fixing the shared build):

| event | core kind | fields |
|---|---|---|
| `world.generated` | `world.visit` | world, seed, reason (first-open, return, after-enough, glitch), framing x/y, pins, pinsLayer2, meanReliability, skySeed, glitchPerMinute, the full input set as JSON |
| `look.mode` | `world.choice` | world, mode, reduceMotion, lowPower |
| `look.pin.found` | `world.report` | world, seed, pin id, layer, reliability, how (tap, dwell, debug), found, total, mode |
| `look.pin.belief` | `world.belief` | world, seed, pin id, belief, layer (LivingWorlds also posts its own livingWorldBelief) |
| `look.glitch` | `world.choice` | world, seed, nextSeed, reason (storm, deeper-long, seeded, debug), lost, depth, reduceMotion |

Wrong-on-purpose flags are never logged per pin (the UI never reveals them). The core worker may later declare dedicated `look.*` kinds; the `event` field makes that a one-line change.

**Reproducing a world:** read `seed` from `world.generated` and launch Admin (Debug, simulator) with `-inlyWorldSeed <seed>`: framing, pins, reports and sky seed are rebuilt exactly. A glitch's `nextSeed` reproduces where it cut to.

## Files touched

New (Admin only, `InlyAdmin/InlyAdmin/AdminPipeline/LookAround/`):

- `HerLookAround.swift` — `LookAroundController` (Drag, Motion with CMMotionManager attitude, clamp, pauses), `LookModeToggle`, `HerLookGestures` (with the RR scroll lock, `HerScrollLock`), `HerCore` (core logging).
- `HerExplore.swift` — one explorer per world: visits, world rebuilds, pins, dwell and tap finding, Believe / Doubt, the glitch (trigger, flash/tear timing, relocation, voice, caption).
- `HerWorldGenesis.swift` — `HerWorldInputs` (seed), `HerWorld.build` (framing, pins, reports, reliability, glitch odds, sky seed), `HerWorld.glitchSeed`. Pure and deterministic.
- `HerPinViews.swift` — `HerPinLayer` (pins drawn with the camera), `HerPinCount`, `HerPinReport` (SourceTag + Believe / Doubt), `HerGlitchCaption`.
- `inlysi_buttercup.m4a` — Inly SI's line, 3.5 s, 30 KB.

Shared code (inert unless Admin turns look-around on):

- `InlyHub/Hub/BBSI/BBSILivingArt.swift` (new, also in the package) — `LivingArtLook` (moved out of `LivingArt.swift`, unchanged): `Uniforms` gain focusX, glitch, glitchSeed, flash (defaults change nothing); `State` gains focus / focusTarget (eased), zoomFloor, glitch fields, and `screenPoint(ofArtwork:)`; new `LivingArtCamera` (Bloodbook and RR).
- `InlyHub/Hub/LivingArt.swift` — keeps the RR SwiftUI artwork; RR's field reads the RR camera when enabled.
- `InlyHub/Hub/LivingArt.metal` — `livingArtField` takes focusX (0.5 when unset).
- `InlyHub/Hub/BBSI/BBSIShaders.swift` — `living3` uniform (focusX, glitch, seed, flash), `livingFocus`, `livingTear`, glitch desaturation and single flash / Reduce Motion fade in the composite.
- `InlyHub/Hub/BBSI/BBSIRenderCore.swift` — 11 uniform rows (adds `living3`).
- `InlyHub/Hub/BBSI/BBSIFeedEngine.swift` — optional `camera` read once per frame when enabled.
- `Hub/BBSI/Sources/BBSI/` (the package) — same BBSI files as the app copy (`BBSIFeedEngine`, `BBSIFeedView`, `BBSIMetalView`, `BBSIRenderCore`, `BBSIShaders`, new `BBSILivingArt`), so `Tools/sync-bbsi.sh --check` is clean.
- `InlyHub/Hub/BloodbookSky.swift` — `#if INLY_ADMIN`: explorer, gestures, pin layer, count, switch, caption, world-seeded sky, relocation on glitch (`.id(engineGeneration)`). `#else` keeps the exact public code.
- `InlyHub/Hub/Panes.swift` — `#if INLY_ADMIN`: RR switch, gestures, visit/pause.
- `InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/LivingWorlds.swift` — `plant(_:_:)` (adds a found pin's report to the world).
- `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` — new review item `pub-her-look-around` (awaiting confirm).

Tests and tools:

- `Tools/LookAroundEval/` — `run.sh` builds a macOS test binary from the real source text (via `gen.py`) and runs 31 checks; `gen_inlysi_buttercup.py` re-renders the voice line.
- `TESTING/QUEUE.md`, `TESTING/RIGOROUS-TEST-PLAN.md`, `TESTING/pending-items.txt` — item queued for the full rigorous run.

Safety copies (not compiled): `ios/.safety-look-around-2026-11-17/`.

## Permissions or privacy changes

None new.

- **Motion:** `CMMotionManager` device-motion attitude needs no permission prompt and no Info.plist key. `NSMotionUsageDescription` is only for motion activity and fitness data (`CMMotionActivityManager`, `CMPedometer`), which this item does not use. No privacy policy diff is needed. Attitude is used live to move the camera and is never stored or logged.
- **Weather:** read from the existing living-worlds conditions, only when the existing weather opt-in is on (already declared in `LIVEPICTURE-PRIVACY-POLICY-DIFF.txt`). Only "storm", "rain", "clear" or "unknown" goes into the seed.
- **Audio:** playback of a bundled file only. No microphone, no network, no speech service.
- Stored on the phone: `inly.lookAround.mode`, per-world visit count and last visit time; found pins join the living-world state (`inly.livingWorld.bloodbook.v1`). Core records stay on the phone like every other core record.

## Risks

- **No simulator build or screenshots yet.** Admin and public InlyHub both typecheck cleanly with every change (full `swiftc -typecheck` of the exact Admin file list plus the new files, and of the public file list), both Metal shaders compile, and the logic eval passes 27 of 27. A new DerivedData would have dropped the Mac under 4 GB (4.3 GB free at 8:00 PM ET, an Admin build is about 2 GB), and the rigorous runner was using the simulator and the shared DerivedData. The first simulator build is the queued rigorous run.
- **BBSI package drift: fixed (follow-up, 8:10–8:25 PM ET).** The package now holds the same living-art and look-around code as the app, and `sync-bbsi.sh --check` reports "BBSI app copy in sync". The package tests (`BBSITests`) have not been *run* yet, only typechecked; the composite now has 11 uniform rows, so the capture tests' pixels can shift slightly only when a camera is attached (none is in the tests).
- **RR drag inside a ScrollView: fixed (follow-up).** In Drag mode, once a touch on RR's artwork travels 8 pt the page scroll is locked for that drag and put back where the touch began; it unlocks when the finger lifts. The lock finds the enclosing `UIScrollView` through a zero-size UIKit anchor, so if a future iOS stops backing SwiftUI's `ScrollView` with one, the lock does nothing and the old small nudge returns (nothing breaks). Needs a simulator and device look.
- **Motion direction and feel** can't be tested in the simulator (no gyro). Signs follow Core Motion's axes (yaw for left/right, pitch for up/down); a device check in the big push is needed.
- **Glitch relocation** replaces the sky engine (a new BBSI session at the same depth). Stay is protected (no glitch on a kept Stay). The old session's sound is stopped first.
- **Drag in Bloodbook** is simultaneous with the sky's tap-for-a-gust and the buttons. A drag that starts on Stay / Deeper / Enough pans and cancels the button, which is standard iOS behavior.
- The pin overlay redraws every frame only while Deeper and pins are showing. The 10 Hz watch (dwell and glitch checks) runs only while Bloodbook is on screen.
- User copy never uses the word "steady".

## How to test

Simulator only (iPhone 18 Pro, iOS 27.2). Do not install on the iPhone until the combined push. Use `-inlySkipLaunch YES` for screenshots only.

1. `-inlyOpen bb`: the switch is at the top right; the title, chip and controls are unchanged. Drag: the picture pans under your finger and nothing else moves.
2. Pick Motion, relaunch: it's still Motion. Open RR: it's also Motion there.
3. `-inlyLivingDemo YES` (two automatic Deepers): faint pins appear, stronger toward the middle and at Deeper 2; the count reads "0 of N found". Tap a pin: light haptic, the report with SourceTag and Believe / Doubt. Reopen it: the choice is kept. The world board lists the found pin.
4. `-inlyPinFindDemo YES` with `-inlyLivingDemo YES` finds the first pin automatically (for screenshots).
5. Tap Enough: the camera eases out and the pins and count fade. Return: a new framing and new pins (InlySICore `world.generated` with reason `after-enough`).
6. `-inlyWorldSeed 271070` twice: identical framing and pins. Without it: different each visit.
7. `-inlyGlitchNow YES` (needs a seen intro; 4 s after the first Deeper): one pale flash, tear, a new location, the count resets, unfound pins are gone, and the caption shows "Suck it up buttercup, someone else is gonna get it." InlySICore gets `look.glitch` with seed and nextSeed.
8. Reduce Motion on: the glitch is a soft fade with no flash and no tear; Motion is a subtle shift; Drag works.
9. VoiceOver: the pins element reads "Hidden pins. 0 of N found. Fiction." and has the action "Look toward the next pin". A found pin is announced.
10. `Tools/LookAroundEval/run.sh`: 31 checks (scroll-lock decision, seed determinism and sensitivity, pin counts and bounds, reliability by layer, credulity, finger-locked drag, motion direction and clamp, Reduce Motion subtlety, window never leaving the artwork, pin strength, glitch rarity and cap).

### Verification in this pass (17 Nov 2026, America/New_York)

- Admin typecheck (`swiftc -typecheck`, Swift 6, MainActor default isolation, `DEBUG INLY_ADMIN`, the 176-file Admin list from the 7:42 PM build plus the 4 new files, modules read from `/tmp/inly-living-art-dd`): **0 errors** at about 7:58 PM ET. The only warnings in touched files were already there (CLGeocoder, UIScreen.main).
- Public InlyHub typecheck (123 files, `DEBUG`): **0 errors**.
- Metal: `BBSIShaders` source and `LivingArt.metal` compile with `xcrun metal` (only the existing unused `H0` warning).
- `Tools/LookAroundEval/run.sh`: **27/27 passed**. The first run caught a drag-gain bug (the picture moved at 74% of finger speed), which was fixed and re-run.
- Simulator build, screenshots and the rigorous run: **queued** (see Risks).
- Nothing was installed on the iPhone. Inly Admin on the phone was not updated. Public 271054 is unchanged.

### Follow-up pass (17 Nov 2026, 8:10–8:25 PM ET)

**BBSI package parity.** The living-art and look-around edits are now in both copies of BBSI.
- `LivingArtLook` and `LivingArtCamera` moved from `InlyHub/Hub/LivingArt.swift` into a new `BBSILivingArt.swift`. The file is identical in `InlyHub/Hub/BBSI/` and `Hub/BBSI/Sources/BBSI/`. The code moved unchanged, so the app has the same module and the same types. `LivingArt.swift` keeps the RR SwiftUI views.
- The app versions of `BBSIFeedEngine`, `BBSIFeedView`, `BBSIMetalView`, `BBSIRenderCore` and `BBSIShaders` were copied into the package. The package's lines were the older pre-living-art versions, and the app copies already contained everything the package had.
- The sync script was only run as `Tools/sync-bbsi.sh --check`, and it reports **"BBSI app copy in sync"**.

**RR scroll overlap.** `HerLookGestures` now locks the page's ScrollView for the length of a look-around drag. A drag counts once a touch on the artwork moves 8 pt in Drag mode (`HerLookGestures.shouldLock`). When the lock starts, the page goes back to the scroll position where the touch began. The lock is released when the finger lifts or the view disappears. Scrolling still works normally:
- outside the artwork, below RR's art,
- everywhere in Motion mode,
- for tap-size touches,
- and in public builds, where none of this is compiled.

Bloodbook has no ScrollView, so the lock does nothing there. `HubRootView.swift` was not touched because another worker is editing it.

**Verification:**
- BBSI package (`Hub/BBSI/Sources/BBSI`, iOS 26 simulator, Swift 6, MainActor default isolation, `-enable-testing`) builds its module with **0 errors**. `BBSITests` (5 files, Swift Testing) typecheck against it with **0 errors**.
- Admin typecheck (183 files including the new `BBSILivingArt.swift`, `DEBUG INLY_ADMIN`): **0 errors** at 8:21 PM ET. The first attempt hit 8 errors, all `CoreFeature.adaptiveRed` in another worker's in-flight adaptive-red code. They came from the stale prebuilt InlySICore module in `/tmp/inly-living-art-dd`. Rebuilding that module from the current `InlySICore/Sources` into a temporary folder cleared them, so nothing in this item caused them.
- Public InlyHub typecheck (123 files plus `BBSILivingArt.swift`, `DEBUG`): **0 errors**.
- `Tools/LookAroundEval/run.sh`: **31/31 passed**, including 4 new scroll-lock checks.
- The shaders were not changed in this pass.
- No simulator build was run, because disk was at 3.8–4.8 GB free with other workers' xcodebuilds running. Temporary folders (about 160 MB) were deleted. Nothing was installed or pushed.
- Safety copies are in `ios/.safety-look-around-2026-11-17/followup-2026-11-17-2015/`.

## Not in this item

- RR pins, which would need an RR Deeper.
- A glitch in RR.
- Dedicated `look.*` kinds in the InlySICore capability registry, which are the core worker's call.
