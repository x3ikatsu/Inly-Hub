# pub-inlysi-live-picture — Live picture in Inly SI

Status: built into Inly Admin source, awaiting Ry's Face ID in Inly Admin. **Not installed on the iPhone** (one big push rule, t558u). Public build 271054 unchanged.

## What changed and why
Ry asked (t551u, "Build all of it") for the broader idea behind Cheyenne: one live picture pulled together from many signals, every claim with a source and confidence, a time scrubber and a focus. This is the Inly SI version: a live picture of *you*, on the phone only.

## User-visible behavior
- Inly SI → More (…) → **Live picture** opens a full-screen black board with thin glowing red lines.
- Header, then crisis help first if any user message in the last 72 h matched the crisis detector (CrisisResourceCard + "This comes first").
- **Set a focus**: Everything, Sleep, Tension signs (explicitly "signs, not a measure of stress"), or a goal word (racism-guarded, 40 chars max). Focus filters observations and is remembered.
- A one or two sentence summary (rules). With Apple Intelligence or the bundled model, **Say it simply** rephrases the changed facts; output passes `InlySIUnsureGate.screen` (no medical words, no racism, no crisis wording, never "steady"), otherwise the rule summary stays.
- **Changing now** (brighter glow, slow pulse unless Reduce Motion) and **Like your usual** sections. Observations: sleep last night vs 14-day median; HRV + resting HR (confidence rises when both agree); today's timed events and late events; which saved place you're near; weather; chat count and heavy-word count; goal mentions. Each has a `SourceTag`.
- **Timeline scrubber** along the bottom: one tick per visit (max one per 30 min, 500 kept), brighter ticks where something changed, haptic per step, VoiceOver adjustable. Scrubbing recomputes the picture against the history before that moment.
- **Sources** sheet (slider icon): five switches, all off by default; turning one on shows the iOS prompt (HealthKit read-only, EventKit full access, Location When In Use). Weather is marked "Off by default. Uses the network." Also "Delete the board's history".
- Footer: observations, not a diagnosis; talk to a doctor; 988.

## Files touched
- NEW `InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/LivePictureSignals.swift` (sources, prefs, `InlyWeather`, `LPCollector`, `LPStore`)
- NEW `.../LivePicture/LivePictureEngine.swift` (`LPFocus`, `LPEngine` rules, summary, model prompt)
- NEW `.../LivePicture/LivePictureView.swift` (router, host, board, scrubber, sources sheet)
- NEW `.../LivePicture/InlySICoreBridge.swift` (adapter, see below)
- EDIT `InlyHub/Hub/CompanionView.swift`: `#if INLY_ADMIN` only — `.modifier(LivePictureHost())`, "Live picture" in the More menu and in the DEBUG popover.
- EDIT `InlyAdmin/InlyAdmin.xcodeproj/project.pbxproj`: "Admin Info.plist additions" phase sets admin-only `NSLocationWhenInUseUsageDescription` and `NSCalendarsFullAccessUsageDescription`.
- NEW `ios/LIVEPICTURE-PRIVACY-POLICY-DIFF.txt`
- EDIT `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` (review item)
- Safety copies: `~/Downloads/InlyHub-pre-livepicture-20261117-1901/`

## Permissions and privacy
- HealthKit read: sleepAnalysis, heartRate, restingHeartRate, heartRateVariabilitySDNN. No writes.
- EventKit full access (existing For you string, admin override adds the Live picture).
- Location When In Use (admin override string). Location is never stored; only the saved-place name or "out".
- **Network exception:** Apple WeatherKit, opt-in, off by default, rough location rounded to ~1 km. Declared in the privacy diff. The WeatherKit entitlement is NOT added (free personal team can't sign it), so on this build weather reports "isn't available in this build yet".
- Storage: `Application Support/LivePicture/timeline.json`, excluded from backup, `.completeFileProtection`. Prefs in UserDefaults (`inly.livePicture.*`).

## InlySICore
`ios/InlySICore` did not exist when this was built. Events go through `InlySICoreBridge` (NotificationCenter `InlySICore.event`: livePictureSnapshot, livePictureObservation, livePictureFocus) with reduced fields only; `InlySICoreBridge.contextProvider` lets the core feed extra lines into "Say it simply". Adapter notes are in the file header.

## Risks
- On the iPhone 14 the board runs rules only unless the bundled model is loaded; "Say it simply" loads the model (memory) — it's behind a tap and falls back silently.
- HealthKit on the free personal team may be refused at signing for some setups; the board then shows Health as unavailable.
- Baselines need 3+ days before confidence leaves "Not sure"; early days show "not enough history yet".
- Chat word lists are crude (English only); copy says it's a rough sign.

## How to test
1. Simulator: launch Inly Admin with `-inlyLivePictureDemo YES` (opens the board with a demo timeline). Add `-inlyLivePictureFocus sleep|stress|goal`, `-inlyLivePictureCrisis YES`, `-inlyLivePictureScrub 5`.
2. Real data: More → Live picture → Sources → turn on each; confirm each iOS prompt appears once; close and reopen to add a moment.
3. Turn weather on: expect the "isn't available in this build yet" note (until WeatherKit entitlement).
4. Delete history: board empties; chats/Health/calendar untouched.
5. VoiceOver: scrubber adjustable; source tags read "Source: …, Fairly sure".

## Update — 8:01 PM ET, Nov 17 2026: WeatherKit entitlement added (Admin only)

* `com.apple.developer.weatherkit = true` is now in the new Admin-only `InlyAdmin/InlyAdmin/InlyAdmin.entitlements` (the Admin target's `CODE_SIGN_ENTITLEMENTS` now points there; the public app's entitlements are unchanged). Safety copy: `ios/.safety-icloud-weatherkit-20261117-200119/`.
* Provisioning: the `-allowProvisioningUpdates` device build (no install) refreshed the `com.inly.hub.admin` profile on paid team `PSX3PDT778` at 8:02 PM ET and it **includes WeatherKit**, so no portal step is needed for WeatherKit. The same build stopped on the separate iCloud container error (see pub-sync-icloud.md), so the app has not been code-signed end to end yet; a full signed build follows once the container exists.
* No code change: weather is still opt-in and off by default (`LPPrefs.isOn(.weather)`), rough location only (~1 km). Once signed on a device, turning weather on should show real conditions instead of "isn't available in this build yet". That message still appears in the simulator if WeatherKit can't authenticate there.
* If Apple ever reports WeatherKit as missing: developer.apple.com › Identifiers › `com.inly.hub.admin` › Capabilities **and App Services** › tick **WeatherKit** › Save. WeatherKit includes 500,000 calls a month on the paid membership.
* Queued in `TESTING/QUEUE.md`: weather stays off by default; on a device, turning it on shows a real condition with an "Apple WeatherKit · …" source tag.
