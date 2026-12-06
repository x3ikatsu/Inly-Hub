# pub-inlysi-adaptive-red — Brighter reds in the dark

Status: built into Inly Admin source, awaiting Ry's Face ID. **Not installed on the iPhone** (one big push). Public build 271054 unchanged.

## What changed and why

Ry, 17 Nov 2026, 8:03 PM ET (America/New_York): "Inly SI can also detect if your in a dark enviroment and brighten the red's in the app." Then, 8:04 PM ET: "make sure it looks professional tho."

In a dim room the Inly crimson can sink into the black. This update slightly brightens those reds, the way a display quietly adapts at night, and leaves everything else alone.

## How it looks professional

The lift is a display calibration, not a new paint job.

- Luminance only, in linear light, with chromaticity held so the hue stays #8B0D16 crimson. Nothing is oversaturated, and nothing blows out to neon or candy-red.
- Caps are small: about 22% relative luminance on `mark`, less on `hot`, almost none on `core` (already a highlight). An absolute cap sits on top of that.
- Glow is a slight rise in bloom *opacity* only. The blur radius never grows, so there are no halos or banding.
- The fade is a 1.8-second ease-in-out, in the 1.5–2 second range Ry asked for. Auto-Brightness jitter is smoothed (~0.8 s) and a Schmitt latch stops flicker.
- Reduce Transparency and Increase Contrast skip the extra glow and keep the luminance lift. White and core on the lifted mark stay at or above WCAG AA (4.5:1) at every boost step; that is checked in AdaptiveRedEval.
- Before-and-after swatches were compared side by side on black (see `../ui-shots/adaptivered/before-after-side-by-side.png`). Mark moves from #8B0D16 (139, 13, 22) to about #980F19 (152, 15, 25). That is a quiet step in the same crimson; it did not look garish, so the cap was left as designed. Simulator stills were not taken: the Mac was at about 4.3 GB free, and a new DerivedData would have gone below the 4 GB floor.

## User-visible behavior

- Settings, on by default: "Brighter reds in the dark." Footer: "When this iPhone's screen is dim and it's after sunset, Inly slightly brightens its reds so they stay visible. It uses the screen brightness and the time, never the camera. The change is small and fades in slowly."
- Color only. Layout, spacing, type and chrome do not move.
- Every red goes through the same tokens (`InlyPalette` / `HubTheme` / the glowing mark strokes), so Home, Inly SI, sheets and Bloodbook stay consistent.
- No new permission, no camera, no network, no private ambient-light API. Darkness is inferred from `UIScreen.main.brightness` and `UIScreen.brightnessDidChangeNotification`, local time, and the civil sunset estimate (the same kind of on-device sun used to decide night for living worlds; living worlds' own night flag is read when it is available).
- Other Inly SI features can read a context signal with its source and how sure Inly is, for example "Screen brightness · Likely" or "Screen brightness + local time · Fairly sure."

## Files touched

- NEW `InlyAdmin/InlyAdmin/AdminPipeline/AdaptiveRed/InlyAdaptiveRedMath.swift` (estimator, sunset, color science, hysteresis)
- NEW `InlyAdmin/InlyAdmin/AdminPipeline/AdaptiveRed/InlyAdaptiveRed.swift` (observer, 1.8 s fade, custom `UITraitDefinition` with `affectsColorAppearance`, settings, core hook)
- NEW `Tools/AdaptiveRedEval/main.swift`, `Tools/AdaptiveRedEval/run.sh`
- EDIT `Shared/CalmSession/CalmSessionAttributes.swift` (`InlyPaletteResolver`; tokens are computed so Admin can swap in the dynamic color; public app leaves the resolver unset)
- EDIT `InlyHub/Hub/Theme.swift` (computed `HubTheme` reds)
- EDIT `InlyHub/Hub/Marks.swift` (computed palette; bloom opacity may rise slightly, radius never does)
- EDIT `InlyHub/Hub/InlySettingsView.swift` (Admin-only switch and footer)
- EDIT `InlyHub/InlyHubApp.swift`, `InlyHub/Hub/HubRootView.swift` (install + host, `#if INLY_ADMIN`)
- EDIT `InlySICore` schema + `CapabilityRegistry` (`si.adaptive-red`, `ambient.darkness`, device domain)
- EDIT `InlyAdmin/InlyAdmin/SICore/InlySICoreHooks.swift` (`adaptiveRedAmbient`)
- EDIT `InlySICore/INTEGRATION.md`, `InlySICore/Tests/InlySICoreTests/InlySICoreTests.swift`
- EDIT `PublicUpdateStore.swift` (review item `pub-inlysi-adaptive-red`, awaiting Face ID)

## Permissions and privacy

None new. No camera, no location, no network. Screen brightness and the clock stay on this iPhone. The core stores only "The room looks dark" plus a source line such as "Screen brightness · Likely," never the brightness number. The fact is removed when the room is no longer dark. Not syncable.

## InlySICore

Wired. `InlyAdaptiveRed` calls `InlySICoreHooks.adaptiveRedAmbient`. Kind `ambient.darkness`, domain `.device`, one current fact with `replacesRef`. Living worlds already consumes `.device`. Registered in `CapabilityRegistry.standard`.

## Risks

- `UIScreen.brightness` is a proxy, not a light meter. A person who turns the screen down in daylight can still get the lift (confidence then reads "Screen brightness · Likely"). The Settings switch turns it off.
- The sunset estimate uses the time zone's meridian and a mid-latitude (38° N for America/New_York). It can be off by a few minutes, and more at the edge of a time zone. Living worlds' night flag is used when it is already available.
- The iOS Simulator often does not change screen brightness. Debug launch argument `-inlyAdaptiveRed dark` or `light` forces a preview in DEBUG builds.
- A custom `UITraitDefinition` retriggers color appearance. If a future iOS build stopped honoring `affectsColorAppearance`, some screens would keep the last color until they next refreshed. The tokens still resolve through one path.

## How to test

1. Logic: `ios/Tools/AdaptiveRedEval/run.sh` and `InlySICore` tests (`testAdaptiveRedDarknessIsADeviceSignalLivingWorldsCanRead`).
2. Simulator (when disk allows): build Inly Admin with `-inlySkipLaunch YES -inlyAdaptiveRed light`, screenshot Home, Settings, Inly SI and a Bloodbook mark; then `-inlyAdaptiveRed dark` and compare side by side. The dark set should be a small, even lift in the same crimson, with no bloom halo and no layout shift. The fade should take about 1.8 seconds.
3. Settings: the switch is on by default; turning it off fades back to the usual reds.
4. Accessibility: Reduce Transparency and Increase Contrast — luminance still lifts, glow does not.
5. Queued for the next full 90-minute rigorous run: Settings row and footer, token consistency on Home / Inly SI / Bloodbook / a sheet, no layout change, no camera permission prompt, core fact appears and clears, no use of the word "steady" in user copy.

## Debug

`-inlyAdaptiveRed dark` or `-inlyAdaptiveRed light` (DEBUG). Not for the public build.
