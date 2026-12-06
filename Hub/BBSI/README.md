# BBSI — Bloodbook SI generative weather feed

Self-contained Swift package (iOS 26, Swift 6, MainActor default isolation). Fully on-device: no network, no keys, no location permission, no cloud models. The existing Bloodbook Metal renderer is untouched; this is a separate layer. On-screen name is always **Bloodbook**.

## What it does
- **Every session is a new sky.** A seeded (SplitMix64) weather state machine — clear → building → storm → breaking → after-rain — drives an 8-value weather vector (near/far coverage, tower height, darkness, rain, haze, light shafts, wind) through critically damped springs. The far sky leads, the overhead deck follows, so fronts roll in from the horizon. Optional bias from local hour + month (Calendar only) and, later, mood/journal signals with consent.
- **Sessions drift calmer.** Storm intensity is capped by `stormMax·(1−0.55·calm)`, with `calm = s/(s+calmHalf)`; transitions favour gentler phases over time.
- **Lightning is photosensitivity-safe.** At least 4 s between bolts, 0.18 s soft rise and 1 s decay, distant only. "Reduce flashing" (title long-press menu, `@AppStorage("bbsi.reduceFlashing")`), Reduce Motion, or the system's Dim Flashing Lights all cap it at 20% with a slower rise.
- **Stay** saves the exact sky *and its momentum* (spring velocities, wind, RNG, audio phases) to `Application Support/BBSI/bbsi-stay.plist`. The file is excluded from backup and uses complete-until-first-auth protection. The next open resumes from that state.
- **Deeper** takes the sky one layer in, twice at most (depth 0→1→2), the same choice as web Bloodbook and the legacy iOS renderer. It logs a `.deeper` event (x = new depth) so Stay and Enough replay the harder weather (more tower, dark and rain). A 520 ms punch + light swipe and a short whoosh play when depth actually rises; they are skipped under Reduce Motion. It never forces a lightning bolt. Stay / Deeper / Enough are also recorded into the app's BBRsi book; the book is rewritten on Enough.
- **Enough** replays the session in reverse with the higher-quality tier (larger scene scale, more light-shaft taps, local contrast). It is stretched over 6–10 min (`BBSIStretch`: 360 s for ≤2 min spent, 600 s for ≥30 min, smoothstep in between, smootherstep easing). It lands bit-exactly on frame 0, holds the first sky for 4 s, fades out, and clears the Stay file. Rain visibly rises during the rewind. The soundscape sinks up to 3 semitones, a low-pass closes, and the gain falls to silence. Stopping midway (✕ → "Stop unraveling?") keeps the time already given back.
- **Deterministic replay.** 60 Hz fixed step with 16 substeps, a snapshot every 2 s plus an event log (touch → wind gust), and `BBSIRewindCache` prefetch so reverse playback never hitches.

## Files
| File | Role |
|---|---|
| `Sources/BBSI/BBSIParams.swift` | RNG, `BBSIBias` (incl. `.local()`), seeded `BBSIParams` |
| `Sources/BBSI/BBSISim.swift` | Weather phases, state, springs, lightning scheduler |
| `Sources/BBSI/BBSITimeline.swift` | Snapshots, event log, `state(atStep:)`, rewind cache |
| `Sources/BBSI/BBSIStretch.swift` | Enough duration and easing math |
| `Sources/BBSI/BBSIRenderCore.swift` | Frame packing, look helpers, quality tiers, `BBSIGPU` (async warm) |
| `Sources/BBSI/BBSIShaders.swift` | Metal: layered cloud decks, horizon towers/anvils, shafts, rain, bloom, grain |
| `Sources/BBSI/BBSISoundscape.swift` | AVAudioEngine procedural drone, heartbeat, rain, wind, thunder, cues |
| `Sources/BBSI/BBSIStems.swift` | Optional bundled stem layers (manifest, seeded pick, crossfade, time/pitch, reverse) |
| `Sources/BBSI/BBSIStore.swift` | Stay persistence |
| `Sources/BBSI/BBSIFeedEngine.swift` | `@Observable` engine: forward / unraveling / resting / closed |
| `Sources/BBSI/BBSIMetalView.swift`, `BBSIFeedView.swift` | MTKView renderer and public SwiftUI `BBSIFeedView(engine:showStats:onClose:)` |
| `Tests/BBSITests/*` | Determinism, weather, stretch, reverse, Stay, audio, perf, captures |
| `PreviewApp/` | Standalone "Bloodbook SI" preview app (`com.inly.bbsi.preview`) |
| `Tools/lookdev/` | Native macOS contact-sheet renderer for fast look iteration |

Preview launch args: `-bbsiSeed N -bbsiFresh -bbsiStats -bbsiMute -bbsiHour H -bbsiDemoSpeed X -bbsiStayAfter S -bbsiEnoughAfter S`.

Tests: `xcodebuild test -scheme BBSI -configuration Release ENABLE_TESTABILITY=YES -destination 'id=<sim>'`; set `TEST_RUNNER_BBSI_OUT=$PWD/artifacts` to also write stills, clips and WAVs.

## Performance tiers
- **Pro:** 60 fps, scene scale 0.5 (0.66 in Enough).
- **iPhone 14:** 30 fps, scene scale 0.42 (0.6 in Enough).
- The tier steps down on `.serious` or `.critical` thermal state. Shaders compile asynchronously (`BBSIGPU.warm()`), and frames stay black until they're ready.

## Integration into the real Bloodbook tab (needs go-ahead; shared files)
1. Add this local package to `InlyHub.xcodeproj` (safety-copy the pbxproj first) and link `BBSI` to the app target.
2. In the Bloodbook tab, present `BBSIFeedView(engine: BBSIFeedEngine(bias: .local()), onClose: { … })` (keep one engine per tab lifetime; it resumes a Stay automatically and otherwise picks a fresh seed) *beside* the existing `BloodbookView` (e.g. a mode switch or a full-screen cover). Do not modify the old renderer.
3. Call `Task { await BBSIGPU.warm() }` from the app's existing MetalWarmup.
4. Settings › Privacy: "Clear saved Bloodbook sky" → `BBSIStore.standard.clear()`; "Reduce flashing" toggle bound to `bbsi.reduceFlashing`.
5. Mood or journal bias only with explicit consent, passed in as `BBSIBias`. Never sent anywhere.
6. Align the Stay file with build 271044's vault/encryption hardening if it requires app-level encryption at rest.
7. Add a line to the privacy policy (on-device weather state file; no location, no network) for Ry's review.

## Stem format (for offline-authored stems, e.g. Lyria/Gemini at authoring time only — never at runtime; check the license)
- 48 kHz, stereo (mono-compatible), 32-bit float or 24-bit PCM, `.caf` or `.wav`.
- Loop points (`loopStart`/`loopEnd`) are in sample frames and must land on zero crossings or include ≥250 ms crossfade-safe tails. Beds 60–180 s, textures 20–60 s, pulses or cues as one-shots.
- About −23 LUFS integrated per stem, −1 dBTP true-peak ceiling. Cues may sit around −20 LUFS-S. No baked reverb tails longer than the loop.
- Avoid strong transients in beds: they are reversed and time-stretched (0.25–2×) and pitched up to −300 cents during Enough.
- List the files in `BBSIStems.json`: `id`, `file`, `role` (bed|texture|pulse|cue|rain|wind|thunder), `loopStart`, `loopEnd`, `gainDB`, optional `follows` (rain|wind|storm|clear), `tags`. With no manifest present, the feed runs procedural-only (the current shipping state).

## Polish pass 1 (Nov 16, 2026)
- Overhead decks: domain-warped broad mass field (~2.2× larger features), edge-only multi-octave erosion, self-shadow tap, silver-crimson rim on thin edges, heavy dark bellies, aerial-depth fade toward the horizon.
- Horizon towers: taller cumulonimbus (height ∝ tower²), columns lean downwind with height, thicker anvils sheared downwind, internal glow driven only by the (already capped) lightning envelope, near-black bases. Known: tower flanks still read a little wall-like; next pass should break the silhouette more.
- After-rain streak: it came from the faint Inly cross mark being drawn as a thin line and then smeared by the shaft gather. The mark is now a broad soft glow; shafts use per-pixel interleaved-gradient jitter, a soft luminance threshold, capped highlights and distance falloff.
- Rain: 4 depth layers (near heavy layer only in strong rain), slant from the sim's wind angle × speed. Wet ground: rippled sun/moon glow column.
- Debug stats: moved above the controls (clear of the caption), full 64-bit seed on its own line.
- Sim, Stay, Enough, lightning timing and the soundscape are unchanged. Before/after harness: `./.pc.sh <srcroot> <tag>` (Tools/polishcompare).

## Polish pass 2 (Nov 16, 2026)
- Horizon towers: the stacked turrets are vertically flattened a little and their crowns are noise-eroded, so the rims read as billowing cumulus rather than smooth circles. Lighting is mottled (lit lumps, dark pockets) with wrinkled normals; the hard, round “bubbly” highlight on some tops is gone. Anvils, rain curtains, far-layer haze and lightning glow are unchanged.
- Sim, Stay, Enough, lightning timing and the soundscape are unchanged. A 1:1 native GPU compare against the pass-2 shader is about 5–6% slower on the storm frame; both still sit inside the 60/30 fps budgets. Before/after still: `.p2out/compare-tops-before-after.png` (seed 8675309, 16:00, storm t=105 s).

## In Inly: Bloodbook (Nov 16, 2026)
- The app compiles a copy of `Sources/BBSI` from `InlyHub/Hub/BBSI` (no package link, so no pbxproj edits). After changing the package run `Tools/sync-bbsi.sh`; `Tools/sync-bbsi.sh --check` reports drift.
- Music events: `BBSIEvent.kind` is `.touch` (default, so old Stay files still decode), `.bass` (x = strength), `.mood` (x = energy, y = valence) or `.deeper` (x = new depth 1...2). They are logged into the timeline like touches, so replay, rewind and Stay stay exact. Bass swells rain/dark and wind; hits ≥ 0.5 strike lightning only when the 4 s gap allows. `BBSIFeedEngine.musicHit` / `musicMood` throttle to 2/s and 1 per 2 s.
- `BBSIFeedEngine.onBolt(power, position)` fires once per new forward bolt (power ×0.2 under Reduce Flashing / Reduce Motion). It's for a future per-strike sound.
- `BBSIFeedView(controlsBottom:titleTop:)` lets a host that ignores the safe area keep the title and Stay / Deeper / Enough clear of its chrome.
- Tests: `BBSIMusicTests.swift` (7). Shaders are unchanged by this integration.
