# pub-refresh-logo — Home refresh logo

Item id: `pub-refresh-logo`
Title in Admin: Home refresh logo
Public build held at: 271054 (unchanged; this is Admin-source only until the combined push)
Status: code and simulator verification done; device build attempted; **not installed on the iPhone**; held for the one big push
Date: 17 Nov 2026, America/New_York

This is one combined item. It replaces (does not stack) this morning's refresh fix, the earlier incomplete `pub-refresh-logo` work in Admin 19, and the flatten-line animation Ry asked for in the evening.

## Why

On the home feed, the Inly logo was pinned to the screen rather than feeling tied to a refresh, its glow was not driven by pull distance, and it could keep pulsing after the refresh ended. This morning's fix made the logo ride the feed's rubber band and tried to stop the pulse, but it never reconnected the existing flatten-and-spark animation in `HomeMarkView`. A later Admin-only pass hid the logo at rest and moved it into the scroll content, which fought Ry's request that the crossed logo stay at the top of Home (as in his Admin screenshot) with a custom flatten-to-line refresh.

The merged behavior: the crossed logo stays at the top of Home in both Admin and public source. Pull distance flattens the two strokes into one horizontal glowing red line. While the feed refreshes, that line pulses and emits small red sparks (the old particle effect, refined). When the refresh finishes, the line springs back into the crossed logo and the pulse stops. Nothing is installed until the combined push.

## User-visible behavior

- At rest, the two-stroke Inly logo (thin glowing red lines, one vertical, one diagonal, on black) sits at the top of the main Home page, on the same center line as Inly Admin's Admin chip.
- Public Home source is wired the same way, so it will match Admin when this item is confirmed and shipped. The installed public app (271054) is not changed by this work.
- As you pull down, flatten amount follows pull distance (threshold 72pt). The two strokes rotate onto the horizontal and meet as one line.
- Crossing the threshold gives a light haptic. Pulling back above 60pt before release cancels, and the logo folds back into the cross without refreshing.
- On release past the threshold, the feed refreshes (Daily and For you re-pick via `refreshedAt`). The line holds flat, pulses, and throws small red sparks for at least 900ms.
- When the refresh finishes, sparks stop immediately and the line springs back into the crossed logo. The pulse cannot linger on the resting mark.
- Repeated pulls during an in-flight refresh are ignored so two refreshes cannot overlap. A new pull during the spring-back starts fresh.
- The logo stays visible during the pull (it is not hidden by scroll-away).
- Reduce Motion: no flatten, no sparks, no scale. The crossed logo stays put and a simple fade marks the refresh.
- Short pulls retract without a refresh.

## What was kept from each overlapping version

From this morning's refresh fix:
- Native overscroll tracking (`onScrollGeometryChange`) instead of the unused `HubModel.pullRefresh` path, so the pull follows the feed's own rubber band.
- `refreshedAt` so Daily and For you cards re-pick on a real refresh.
- A pulse that actually ends (the original `HubModel.fireRefreshPulse` could leave `refreshPulse` true if its task was cancelled; the new state machine leaves `.refreshing` before the fold-back, so sparks cannot sit on the crossed logo).
- Threshold haptic, short-pull cancel, and Reduce Motion as a simple fade.

From the earlier Admin `pub-refresh-logo` pass (the incomplete 17:35 work):
- The phase machine: idle, pulling, armed, refreshing, ending.
- Cancel band (`cancelBelow` 60pt), `minRefresh` so a fast refresh still reads, and ignoring overlapping pulls during a refresh.
- Light haptic at the arm threshold, via `HomePullMark`.
- Not kept: hiding the logo at rest, moving it into the scroll content, or the "no logo remains at rest" copy. Ry asked for the crossed logo to stay at the top.

From the flatten-line request and the older `HomeMarkView`:
- Logo stays at the top of Home in Admin and public source.
- Existing flatten math (vertical and diagonal strokes rotate to horizontal; the diagonal fades out as they meet so the refresh state is one line, not a doubled bar).
- Old spark/particle idea from `HomeMarkView` / `SparkDrift`, rewritten as time-driven `LineSparks` so particles loop only while pulsing and vanish the instant the pulse stops. The original `SparkDrift` had a bug (opacity was always 0), which is why the old particles often never showed.
- Spring back into the crossed logo when ending.
- Reduce Motion skips particles and flatten, and uses a fade.

## Files touched

Source (ship in the combined Admin push):
- `InlyHub/Hub/HomePull.swift` — unified `HomePull` state machine (no `#if INLY_ADMIN` split). Exposes `flat`, `live`, `pulse`, `active`. Slim `HomePullMark` is haptic only (no hide, no offset).
- `InlyHub/Hub/HomeMarkView.swift` — wires flatten to pull progress; pulse glow and `LineSparks` while refreshing; spring back when `flat` returns to 0; Reduce Motion path; fixed invisible sparks.
- `InlyHub/Hub/HubRootView.swift` — removed the Admin-only scroll-content logo overlay and the `#if !INLY_ADMIN` wrapper around the top overlay, so both Admin and public source show `HomeMarkView` at the top, passed `flat` / `live` / `pulse`. Keeps the logo visible during a pull (`logoHidden = false` on overscroll). Also removed a duplicate `case "sessions"` that the earlier refresh pass had introduced.
- `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` — single `pub-refresh-logo` item (replaced the older wording; no second item).
- `InlyAdmin/InlyAdmin.xcodeproj/project.pbxproj` — Admin project version was bumped 18 → 20 for this work; later same-day Admin work from other items moved it to 21. Public `InlyHub.xcodeproj` stays at 271054.

Safety copies (not shipped):
- `ios/.safety-refresh-2026-11-17/` — tree from before the incomplete 17:35 Admin pass.
- `ios/.safety-refresh-v2-2026-11-17/` — tree from before the flatten merge, including that earlier pass.

Related one-line compile fix (not part of the refresh behavior, needed so Admin would build while other items landed):
- `InlyAdmin/InlyAdmin/AdminPipeline/MemoryTidy.swift` — added an explicit `Equatable` on `MemoryTidyPlan` (tuple array would not synthesize). Do not treat this as part of the refresh item.

Not changed:
- `InlyHub/Hub/HubModel.swift` still has unused `refreshN` / `pullRefresh` / `fireRefreshPulse` helpers. They are not called from `HubRootView`. Left in place to avoid a drive-by deletion.
- Public InlyHub build 271054 was not rebuilt or installed.
- No git commits.

## Permissions and privacy

- No new permissions, entitlements, or Info.plist usage strings.
- No network, no new data collection, no Health, no microphone, no tracking.
- Refresh only re-picks on-device Daily / For you cards via a local `Date` (`refreshedAt`).
- The only new feedback is a light haptic at the arm threshold, using SwiftUI `sensoryFeedback`.
- Reduce Motion is honored as described above.

## Risks

- The flattened line shares a row with Inly Admin's Admin chip and can pass behind or through that chip at full width. Visual only; the chip still works.
- Sparks in the first simulator recording were too faint to see in stills. Source was then strengthened (larger, brighter, shorter travel so they stay in the 56pt header). A follow-up simulator rebuild collided with other same-day Admin builds, so the after-video stills show flatten, pulse glow, and spring-back clearly, but not the brighter sparks. Re-record sparks as part of the combined push QA if needed.
- `HubModel`'s unused refresh fields could confuse a later change if someone wires them again in parallel with `HomePull`. Prefer `HomePull` only.
- Several agents were editing this tree at once (headline check-ins, memory tidy, living art, and others). `HubRootView` and `PublicUpdateStore` were re-checked after those landed: the logo overlay and the single `pub-refresh-logo` item were still present.
- Disk on the Mac was tight (often just above 4 GB free). Simulator derived data at `/tmp/inly-refresh-sim` was deleted after the after-video was captured. Do not delete project files.

## How to test

Do not install to the phone until the combined push. Use a Debug Inly Admin (or public) build, one simulator only.

1. Launch with `-inlySkipLaunch YES -inlySkipLock YES` so Home appears directly. Confirm the crossed logo is at the top of Home, not missing and not sitting in the feed.
2. Rest: two thin glowing red strokes, one vertical, one diagonal. No pulse, no sparks, no horizontal line.
3. Short pull (under 72pt) and release: the strokes start to flatten with the pull, then fold back to the cross. Daily / For you do not refresh. No lingering pulse.
4. Full pull past 72pt, hold, release: light haptic at the threshold; logo is a single horizontal glowing line; while refreshing the line pulses and emits small red sparks; feed may show "Updated just now" on For you; then the line springs back into the cross and all pulse/sparks stop.
5. During a refresh, further pulls do not start a second refresh.
6. A new pull during the spring-back should track again.
7. Settings → Accessibility → Reduce Motion on: no flatten, no sparks; crossed logo stays; a simple fade during refresh; then it returns to full opacity.
8. Scroll the feed down and back: the logo may hide on scroll down (existing behavior) and must reappear at the top, still the crossed mark. Pull-to-refresh must keep it visible while you are pulling.
9. Leave Home (H3r or LUV) and return: logo is the crossed mark at rest, not stuck as a line or pulsing.
10. Confirm public project version is still 271054 and that this item in `PublicUpdateStore` is the only `pub-refresh-logo` row.

UI test already in the tree: `Tools/InlyUITests` / `InlySIUITests.testHomePullSequence`, run with `TEST_RUNNER_INLY_BUNDLE_ID=com.inly.hub.admin` and `-only-testing:InlyUITests/InlySIUITests/testHomePullSequence`. Passed on 17 Nov 2026 at 18:34 ET against Inly Admin in the iPhone 18 Pro simulator (iOS 27.2).

## Verification already done (17 Nov 2026, America/New_York)

- Simulator Inly Admin Debug build succeeded (18:29 ET). `testHomePullSequence` passed (76.4s).
- After stills and a trimmed after-video show: crossed logo at rest at the top; flatten to one horizontal red line on a full pull; line holds during refresh; crossed logo returns, with "Updated just now" on For you. No stuck pulsing.
- Before media: Ry's own evening recording plus this morning's stills (logo not flattening, pulse not tied correctly).
- Device arm64 Admin build was started (team `PSX3PDT778`, destination `generic/platform=iOS`, derived data `/tmp/inly-refresh-device`) and was **not** installed. It failed at 18:55 ET because of compile errors in another in-flight item, `InlyHub/Hub/LivingArt.swift` (main-actor isolation), and because that file was modified during the build. The refresh-logo sources were not the failing files. The device build was not retried so it would not collide with the living-art simulator build still running. Failed device derived data was deleted afterward to free disk.
- Nothing was installed on UDID `00008110-00087966267A401E`. Nothing was pushed to Inly Admin on the phone.

## Media

Box (before):
- `/workspace/inly/ui/refresh/v2/before_ry.mp4` — Ry's evening recording of the bug
- `/workspace/inly/ui/refresh/v2/before_ry_morning.mp4`
- `/workspace/inly/ui/refresh/v2/before_rest.png`
- `/workspace/inly/ui/refresh/v2/before_pull.png` — morning fix, logo rides the feed but does not flatten

Mac (after; also copy into the combined push folder as needed):
- `~/Downloads/oRhyojwQcUFZbx25-grok-workspace/ios/ui-shots/refresh-v2/after.mp4` — trimmed simulator after-video (~34s, 960×540)
- `~/Downloads/oRhyojwQcUFZbx25-grok-workspace/ios/ui-shots/refresh-v2/after_1_rest.jpg`
- `~/Downloads/oRhyojwQcUFZbx25-grok-workspace/ios/ui-shots/refresh-v2/after_2_flatten.jpg`
- `~/Downloads/oRhyojwQcUFZbx25-grok-workspace/ios/ui-shots/refresh-v2/after_3_pulse.jpg`
- `~/Downloads/oRhyojwQcUFZbx25-grok-workspace/ios/ui-shots/refresh-v2/after_4_settled.jpg`
- `/tmp/inly-refresh-media/after_trim.mp4` — same trim on the Mac temp disk
