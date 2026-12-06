# Bloodbook: invisible pins, the book, the body, Stay's hidden save, Zoey

Ry, 30 Nov 2026. Public Hub only (`#if !INLY_ADMIN`); Inly Admin is unchanged.

## What is on screen
Only Stay, Deeper, Enough and the look control (motion or drag). No pin marks, no "N of M found", no pin hold
menu (BloodbookPinViews.swift is gone). Believe/Doubt is kept only as engine API, with no UI.

## Rules (BBSIHunt.swift, identical in Hub/BBSI/Sources/BBSI and InlyHub/Hub/BBSI)
- Pins are directions in the world that drift all the time and reshuffle on every Deeper and every 23 s.
- Proximity 0...1 from where you look (75 degree cone) and how deep you are. It drives the sky synth's tension
  (pitch up to about +85 cents, a closing low-pass, a low-mid push, a throb), a soft world flash under 3 Hz (2.5 Hz
  cap, 0.5 Hz and quarter strength with Reduce Motion or Reduce Flashing) and Zoey's distance.
- The first pin comes at a per-player seeded lifetime Deeper count in 67...186. Before it, proximity is capped below
  the book; tension builds over the last 30 Deepers. At the count, the first pin finds you wherever you look.
- After the first pin, a find needs near-perfect alignment with a drifting pin: rare but real.
- A find opens a book in the world (projected with the sky camera, not a sheet), shows a report, closes after 12 s
  or on any button.
- The body (point-cloud hands) appears with the first pin and stays for good (`inly.bb.hunt.body` in UserDefaults).
  No text says so.
- Stay: first press saves how close you are (hidden, on the phone). The next press resumes from it (a fading
  carry, never enough to open the book alone). Haptic only: saved = soft double pulse, resumed = two rigid taps.
- Zoey: far / close / super close / in your ear from proximity (and depth, up to "far"). Spatial HRTF voice from
  existing clips only; see BB-ZOEY-LINES.md.

## Look control flag
`BBSIHuntRules.lookControlOnlyWhenSuperClose` (default `false`): the look control is always there. Ry's wording
could also mean it appears only when super close to a pin; set it to `true` for that.

## DEBUG simulator scripts
Launch arguments (DEBUG builds only):
- `-inlyBBHuntReset YES` forgets the hunt at launch (body, lifetime Deepers, Stay save).
- `-inlyBBFirstPinAt N` makes the first pin come at lifetime Deeper N.
- `-inlyBBScript "..."` steps: `wait:S`, `deeper*N`, `stay`, `enough`, `touch`, `face` (the view tracks the nearest
  pin), `unface`, `look:YAW:PITCH`, `huntreset`. Each step logs `BBSCRIPT ... hunt p .. live .. carry .. tier ..
  deepers .. first .. body .. book .. save .. found ..`.

## Proposal for Research (not built)
The @radiofun8 reference (a depth model plus a Metal shader) could turn the sky into a point cloud with real depth.
That model is an outside model, so nothing like it is in the app. If Research OKs a small, open-licence, on-device
version listed in what ships, it could feed the volumetric pass; until then the look stays Inly's own shaders.
