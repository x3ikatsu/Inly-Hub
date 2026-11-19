# pub-her-living-worlds — Living Bloodbook and RR worlds

Status: built into Inly Admin source, awaiting Ry's Face ID. **Not installed on the iPhone** (one big push). Public build 271054 unchanged.

## What changed and why
From the Cheyenne idea (t551u, "Build all of it"): Bloodbook and RR worlds tied to the real world and alive while you're away, with reports that carry sources and reliability, some wrong on purpose, so the reader decides what to believe.

## User-visible behavior
- **Bloodbook** (H3r → BB): a thin red-outlined chip under the title/music tag: "3 reports while you were away", or the chapter title when there's nothing new. Tap → board.
- **RR** (H3r → RR): the same chip under "RR is the other wing."
- **Board**: world name (Bloodbook stays "Bloodbook"), chapter title (serif), conditions line (time · moon phase · weather · Home/Out · City/Rural as allowed), and "Fiction. Nothing in these reports is real. Some sources are wrong on purpose. You decide what to believe."
- Reports (latest 12 at your depth): headline, body, an in-story `SourceTag` (reliability: Reliable / Fairly reliable / Doubtful / Unreliable), and Believe / Doubt. Believing a misleading report quietly raises tension; doubting it lowers it.
- **Stay** keeps the world exactly as it is. **Deeper** (up to 2) reveals deeper, less reliable evidence and raises tension. **Enough** always calms the world (tension 0.08, depth 0, "Chapter: The house rests") and shows "It's quiet now. You can leave whenever you like." with **Leave**.
- Bloodbook's own Stay/Deeper/Enough buttons (BBSIFeedView) also drive the world through the existing `onChoice` callback (Bloodbook RSI notes still recorded first).
- **Real world:** local hour (night = 9 PM–5 AM), moon phase computed locally (mean synodic month from 6 Jan 2000 new moon), weather via the same opt-in as the live picture, and home/out (+ city/rural only when Apple Maps is on) behind its own switch on the board (`inly.livingWorlds.locationType`, off by default). A storm outside changes the chapter and leans Bloodbook's sky stormier (`BBSIBias.mood = -0.85`) — only if the song's mood (music opt-in) hasn't set it.
- **While away:** on each visit a seeded SplitMix64 simulation catches up every 20-minute step since the last visit (max 7 days). No background task, no network, deterministic per seed.

## Merge with pub-her-living-art
No renderer, shader or LivingArt file is touched. Bloodbook gets (a) a bias lean before `BBSIFeedEngine` is created and (b) a chained `onChoice`. The living art reacts to Stay/Deeper/Enough exactly as before; the world reacts alongside it.

## Files touched
- NEW `InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/LivingWorlds.swift`
- EDIT `InlyHub/Hub/BloodbookSky.swift` (`#if INLY_ADMIN`: chip overlay, bias lean, chained onChoice; `#else` keeps the exact public code)
- EDIT `InlyHub/Hub/Panes.swift` (`#if INLY_ADMIN`: RR chip in SplitView)
- Shared with live picture: `LivePictureSignals.swift` (`InlyWeather`, `LPPrefs.locationTypeOn`), `SourceConfidence.swift`, `InlySICoreBridge.swift`
- EDIT `PublicUpdateStore.swift` (review item)

## Permissions and privacy
Weather (WeatherKit, opt-in) and location (When In Use, opt-in) as declared in `LIVEPICTURE-PRIVACY-POLICY-DIFF.txt` §2, §3, §7. City/rural uses one CLGeocoder reverse lookup at Apple at most every 6 h, only when Apple Maps travel times is already on; only the word is kept. Story state in UserDefaults `inly.livingWorld.<world>.v1`. Health data is never used.

## InlySICore
Events: livingWorldVisit, livingWorldChoice, livingWorldBelief — all tagged `fiction=true` so the core keeps them out of health insights unless Ry links them.

## Risks
- Home/out is a switch on each world's board ("Let the story know if you're home or out"), off by default; turning it on shows the iOS location prompt. Home/out needs a saved place named Home.
- The RR chip sits inside SplitView; if the H3r host disables hit-testing on that layer the chip won't open (verified in simulator below).
- Template copy is a first set (8 Bloodbook, 7 RR); it repeats over long absences.

## How to test
1. Simulator: `-inlyLivingWorldDemo YES -inlyWeatherDemo storm -inlyLivingWorldOpen bloodbook` (or `rr`); `-inlyLivingWorldMoon full` for the moon chapter.
2. Tap Deeper twice: deeper reports with brighter lines appear. Tap Enough: calm chapter and Leave.
3. Believe/Doubt toggles; reopen: choices kept.
4. In Bloodbook with weather demo "storm" and no song: the sky session starts stormier.

## Update — 8:01 PM ET, Nov 17 2026: WeatherKit entitlement added (Admin only)

* `com.apple.developer.weatherkit = true` is now in the new Admin-only `InlyAdmin/InlyAdmin/InlyAdmin.entitlements` (the Admin target's `CODE_SIGN_ENTITLEMENTS` now points there; the public app's entitlements are unchanged). Safety copy: `ios/.safety-icloud-weatherkit-20261117-200119/`.
* Provisioning: the `-allowProvisioningUpdates` device build (no install) refreshed the `com.inly.hub.admin` profile on paid team `PSX3PDT778` at 8:02 PM ET and it **includes WeatherKit**, so no portal step is needed for WeatherKit. The same build stopped on the separate iCloud container error (see pub-sync-icloud.md), so the app has not been code-signed end to end yet; a full signed build follows once the container exists.
* No code change: weather is still opt-in and off by default (`LPPrefs.isOn(.weather)`), rough location only (~1 km). Once signed on a device, turning weather on should show real conditions instead of "isn't available in this build yet". That message still appears in the simulator if WeatherKit can't authenticate there.
* If Apple ever reports WeatherKit as missing: developer.apple.com › Identifiers › `com.inly.hub.admin` › Capabilities **and App Services** › tick **WeatherKit** › Save. WeatherKit includes 500,000 calls a month on the paid membership.
* Queued in `TESTING/QUEUE.md`: weather stays off by default; on a device, turning it on shows a real condition with an "Apple WeatherKit · …" source tag.
