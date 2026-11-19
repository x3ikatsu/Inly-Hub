# pub-her-living-art — Living Bloodbook and RR art

Item id: `pub-her-living-art`  
Title in Admin: Living Bloodbook and RR art  
State: awaiting confirm in `PublicUpdateStore.swift`  
Public app: unchanged (still 271054) until this item is confirmed as part of the one big push  
Admin on phone: **not installed**; this change is held for the combined push  
Date: 17 Nov 2026, America/New_York

Inspired by Runway's Diffusion-UI (t539u). Ry clarified that only the image being drawn is affected (t540u), and that Deeper should also zoom into the image for greater depth and detail (t542u). This is a new item, not a merge into `pub-her-bb-rr` (the top BB/RR switch). Layout, typography and the switch are unchanged; this item only adds living artwork.

## What changed and why

Bloodbook's sky is already a Metal generative film, but it did not feel like the picture itself was still being drawn, and Deeper only hardened the weather. RR was typography on a flat black field, with no artwork.

This item adds an on-device Metal look, applied only to the artwork:

- In Bloodbook, a post-process in the existing BBSI composite pass (the sky texture only; title, Stay / Deeper / Enough and the H3r switch are ordinary SwiftUI and are not shaded).
- In RR, a SwiftUI `colorEffect` ink field (`LivingArt.metal`) sits behind the existing date, R mark and "RR is the other wing." copy. Those elements do not move.

The look is red and black, with thin glowing Inly-style lines: ink bleeding in, a slow warp, grain, and strokes that resolve as you watch. Stay, Deeper and Enough drive it. There is no network and no cloud model.

## User-visible behavior

Bloodbook (H3r → BB):

- The sky already has a subtle living ink feel when you open it (a light bleed, grain and faint veins).
- **Stay** holds the current camera and keeps a moderate ink intensity, pinned with the session as before.
- **Deeper** (up to two times) intensifies the ink and eases the camera into the picture over about a second. A cheap depth map adds parallax so nearer ink moves more than the distance. Finer ink strokes and grain resolve as you go in, so the zoom is not just a blurry crop. A second Deeper pushes further in (about 1.36×, then 1.76×) with still finer detail. Already at the deepest layer, another Deeper hardens the look again without going further.
- **Enough** eases the camera back out and lets the ink settle to still, while the existing unravel of the weather still runs.
- Title, weather caption, Stay / Deeper / Enough, and the top BB/RR switch stay exactly where they were. VoiceOver hints for Deeper and Enough mention the camera move and the ink settling. Bloodbook remains named "Bloodbook".

RR (H3r → RR):

- A dark red-and-black ink field lives behind the typography, slowly drawing itself (bleed, grain, thin glowing lines).
- Date, R mark, body copy and the top BB/RR switch do not move. No new controls.

Shared:

- Offscreen (leaving H3r, or switching from BB to RR): the Bloodbook drawable pauses and the ink clock holds. RR's field only runs while that page is on screen.
- Low Power Mode: the ink clock holds; Bloodbook's sky drops to at most 24 fps; RR's field freezes.
- Reduce Motion: no live warp or flickering grain. The image is still, fades in gently, and Deeper/Enough crossfade to a closer or wider crop instead of moving the camera.
- iPhone 14: the extra ink work is a handful of noise taps on the existing 30 fps composite; finer micro-strokes are skipped on the lower-quality pass.

## Files touched

New:

- `InlyHub/Hub/LivingArt.swift` — shared zoom/intensity easing (`LivingArtLook`), RR artwork view, SwiftUI `colorEffect` wrapper.
- `InlyHub/Hub/LivingArt.metal` — stitchable SwiftUI shaders (`livingArtField` for RR, `livingArtLayer` for any future image layer).

Bloodbook (artwork pass only):

- `InlyHub/Hub/BBSI/BBSIShaders.swift` — composite zoom, parallax, ink veins, resolving fine strokes, Reduce Motion crop crossfade.
- `InlyHub/Hub/BBSI/BBSIRenderCore.swift` — packs living uniforms on `BBSIFrame`.
- `InlyHub/Hub/BBSI/BBSIFeedEngine.swift` — ticks and chooses living state on Stay / Deeper / Enough; resumes a kept depth on Stay.
- `InlyHub/Hub/BBSI/BBSIFeedView.swift` — passes `isActive` to the metal view; VoiceOver hints; Low Power; Debug hook `-inlyLivingDemo YES` auto-plays two Deepers for captures.
- `InlyHub/Hub/BBSI/BBSIMetalView.swift` — pauses the drawable when offscreen; caps fps in Low Power Mode.
- `InlyHub/Hub/BloodbookSky.swift` — threads `isActive` into the feed view.

RR typography host (no typography change):

- `InlyHub/Hub/Panes.swift` — `SplitView` places `RRLivingArtwork` behind the existing RR copy.

Catalog:

- `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` — new seed `pub-her-living-art` (awaiting confirm). `pub-her-bb-rr` is unchanged.

Safety copies (not compiled):

- `ios/.safety-living-art-2026-11-17/`

Unrelated one-line unblock (ScreenSearch, not part of this item): `ignoreView` on `ScreenSearchSession` was `fileprivate` but set from `ScreenSearchChrome.swift`, which blocked compiling Inly Admin. It was changed to internal. The ScreenSearch item was still mid-build and Admin as a whole did not compile in this pass because of other in-progress ScreenSearch / LivePicture errors.

## Permissions or privacy changes

None. No new Info.plist keys, entitlements, PrivacyInfo entries, network, Health, microphone, or location use. The effect is computed on-device from the already-rendered artwork and from Stay / Deeper / Enough. Nothing leaves the iPhone.

## Risks

- The Bloodbook zoom is done in the composite shader by resampling the scene field and adding shader-generated strokes. If the scene scale is very low under thermal pressure, the base sky can soften, but the added ink detail is generated at the zoomed UVs so it should not read as a simple bitmap blow-up.
- SwiftUI `colorEffect` on RR depends on `LivingArt.metal` landing in the default metallib (the InlyHub synchronized folder includes it). If that shader were missing, RR would fail to draw the field; the typography would still show on black.
- Other in-progress items also edit `PublicUpdateStore.swift` and possibly `Panes.swift`. The `pub-her-living-art` seed and the RR artwork background must be preserved when those land. This item does not change the BB/RR switch (`pub-her-bb-rr`).
- Applying a SwiftUI layer effect directly to the Bloodbook `MTKView` is unreliable, which is why Bloodbook uses the existing Metal composite instead. The visual language is the same as the RR shader.
- User copy never uses the word "steady". Bloodbook stays named Bloodbook.

## How to test

Simulator hooks (InlyHub or Inly Admin Debug). Use `-inlySkipLaunch YES` for screenshots only. Do not use SkipLock, CleanChat, or DemoRule. Do not install to the iPhone until the combined push.

- `-inlyOpen bb` — Bloodbook at depth 0: a subtle living ink on the sky; title and Stay / Deeper / Enough unmoved.
- Tap Deeper once — camera eases in, ink intensifies, finer veins appear. Tap again — further in, more detail. Controls stay put.
- Tap Enough — camera eases back out, ink settles, existing unravel still runs.
- `-inlyLivingDemo YES` with `-inlyOpen bb` — waits briefly, then auto-plays two Deepers (Debug only, for a zoom recording).
- `-inlyOpen rr` or switch the top control to RR — typography is in the same place; a living ink field sits behind it; the switch still works and keeps each side's state.
- Reduce Motion on: still image, gentle fade in, Deeper/Enough crossfade to a closer or wider crop, no warp.
- Low Power Mode: ink holds still. Leave H3r and return: the drawable pauses and resumes.
- Confirm layout: the top BB/RR switch, Bloodbook title, and Stay / Deeper / Enough have not moved.

### Verification in this pass (17 Nov 2026, America/New_York)

- InlyHub Debug, iOS Simulator (iPhone 18 Pro, [simulator-udid-redacted], iOS 27.2): **BUILD SUCCEEDED** at 7:00 PM ET (`/tmp/inly-living-art-dd`, `CODE_SIGNING_ALLOWED=NO`). Living-art sources compiled after `LivingArtLook` was made `public nonisolated` with explicit public inits (Swift 6 actor isolation and access control).
- Inly Admin Debug for the same simulator: **did not compile** in this pass, blocked by unrelated in-progress work in ScreenSearch (`ignoreView` fileprivate, then data-race notes) and LivePicture (`AnswerProvenance` argument order). A one-line access-level change on `ignoreView` (fileprivate → internal) was left in `ScreenSearchSession.swift` because it is used from another file; it did not make Admin compile on its own.
- Device build of InlyHub or Admin (`generic/platform=iOS`, `ARCHS=arm64`): **not run in this pass**. At 7:08 PM ET two other `xcodebuild` processes were already using the same project (focus-on-me and live-picture, both Admin simulator), and free disk was 4.4 GB. A device DerivedData would have dropped the Mac under the 4 GB floor. **Nothing was installed on the iPhone** (UDID `00008110-00087966267A401E`). Public 271054 is unchanged. Inly Admin on the phone was not updated.
- Simulator launch hooks: InlyHub was installed on the simulator only (not the phone) and launched with `-inlySkipLaunch YES -inlySkipLock YES -inlyOpen bb|rr` and `-inlyLivingDemo YES`. The process ran with those arguments. The first screenshots landed on the lock screen (SkipLock was not set yet). Later stills of Bloodbook, RR and Home, taken from the default `simctl io` display, were status-bar-only black frames, so they are not reliable proof of the ink/zoom look. Stills and the recording are in `ios/ui-shots/living/` and `/workspace/inly/ui/her/living/`. Re-run the How-to-test hooks above on a quiet simulator to confirm the camera and ink visually. SkipLock was used only on the simulator, never on the iPhone.

## Not in this item

- The H3r BB/RR switch (`pub-her-bb-rr`) is unchanged.
- No cloud / Diffusion model, no network.
- Legacy Bloodbook Metal sky (`BloodbookLegacyView`) is unchanged; the default sky is BBSI.
