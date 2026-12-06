# Apple Music / Mic mode / ShazamKit — capability notes (16 Nov 2026)

| Piece | Needs | Free team (PSX3PDT778) | Paid account (~Nov 18) |
|---|---|---|---|
| MusicKit library + now playing (`MusicLibraryRequest`, `SystemMusicPlayer`) | `NSAppleMusicUsageDescription`, user allows Media & Apple Music | Should work on device (local library; no developer token) — **not yet verified on the iPhone** | Same |
| Saving playlists (`MusicLibrary.createPlaylist`) | Sync Library on, Apple Music subscriber | Expected to work; unverified | Same |
| MusicKit catalog / Apple Music API (not used) | MusicKit App Service on the App ID | n/a | Only if we ever add catalog search |
| Mic mode (AVAudioEngine tap, in-memory) | `NSMicrophoneUsageDescription` | Works | Works |
| ShazamKit **Shazam catalog** (`SHSession()`, worldwide) | ShazamKit App Service on the App ID + network | Opt-in, off until turned on. A fingerprint is built on the iPhone and sent to Apple. The recording is not sent. The App Store nutrition label must say that fingerprint goes to Apple. It is not an on-device-only match. | Enable ShazamKit under the App ID’s App Services, then test on device |
| ShazamKit **custom catalog** (`SHSession(catalog:)`) | A bundled `InlyLocalSongs.shazamcatalog` | Works on-device once a catalog is bundled (switch hidden until then) | Same |

Isolation: the app defaults to MainActor. Every framework callback in this feature is nonisolated
(`MusicMicProcessor` tap + `SHSessionDelegate`, `MusicMic.ask()` permission, `MusicTransport` for MusicKit)
and hops back with `Task { @MainActor … }`. Evals `isolation-*` check this.
Simulator: no Music library or ShazamKit service, so screenshots use the DEBUG-only `-inlyMusicDemo YES`
hook (sample song info + fake beat; no mic, no Apple Music). Hooks: `-inlyOpen music`, `-inlyMusicAsk mic|music|worldwide`,
`-inlyMusicConfirm YES`, `-inlyMusicOffer YES`, `-inlyMusicUndo YES`, `-inlyMusicBB YES`.

Shazam worldwide: `MusicConsent.recognizeWorldwide` is its own switch (default off, needs Mic mode, own consent
sheet). `SHSession()` appears exactly once, behind `if worldwide {` in `MusicMicProcessor` (eval
`worldwide-only-behind-flag`). Only the ShazamKit signature leaves the device; buffers are never stored.

## Bloodbook = BBSI sky (16 Nov 2026)
- `BloodbookView` (BloodbookSky.swift) routes to `BloodbookSkyView` (Hub/BBSI polish pass 2, copied into
  InlyHub/Hub/BBSI by `Tools/sync-bbsi.sh`; run `--check` after changing the package). The old renderer is
  `BloodbookLegacyView` (BloodbookView.swift), used when UserDefaults `inly.bloodbook.legacySky` is true,
  DEBUG `-inlyBBLegacy YES`, or no Metal.
- Music: Mic mode bass → `BBSIFeedEngine.musicHit` (≤2 logged/s) → `.bass` timeline events: rain and dark
  swell with the beat, gusts, and hits ≥0.5 strike lightning, never closer than the 4 s gap
  (`BBSISim.minBoltGap`). Song mood → `.mood` events (≤1 per 2 s) and the session bias. Everything is
  in the timeline, so Stay / Enough replay exactly.
- Reduce flashing (Settings › Music, the sky's long-press menu, iOS Dim Flashing Lights, Reduce Motion)
  caps flash ×0.2 with a 0.6 s rise, for music bolts too.
- Sound: BBSI's own soundscape (incl. thunder) plays, muted while Mic mode listens (no feedback).
  Per-strike hook: `BloodbookSky.onStrike(power, position)`; power already capped. Nothing attached yet.
- Location weather: not built. The sky is procedural (seed + local hour and month).
- Perf: shaders unchanged from pass 2; iPhone 14 tier stays 30 fps at scene scale 0.42 (0.60 for Enough).
- Hooks: `-inlyMusicBB YES` (open Bloodbook), `-bbsiStats YES` (fps/GPU overlay).
