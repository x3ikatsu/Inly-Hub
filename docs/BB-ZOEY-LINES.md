# Zoey in Bloodbook: lines for her four distances

For Inly Marketing & Content. Mix each from Zoey's real voice (Phonon 31M Zoey). Never time-stretched, never
pitch-shifted. The app places her in space itself (HRTF spatial audio on the phone), so please deliver dry, mono
clips; distance and room come from the app.

## What ships now (existing, approved lines only)
There are no Bloodbook-specific Zoey lines in the repo. Until there are, Bloodbook reuses four approved Calm clips
from `InlyHub/CalmVoice/`, played exactly as bundled (`BloodbookZoeyVoice.lines`):

| Distance | Existing clip | Line | How it is placed |
|---|---|---|---|
| Far | `calmvoice_rain.m4a` | "Just listen to the rain." | 30 m away, where her figure stands, more room |
| Close | `calmvoice_thunder.m4a` | "Let the thunder roll by." | 8 m away |
| Super close | `calmvoice_nofix.m4a` | "Nothing to fix right now." | 2 m away, little room |
| In your ear | `calmvoice_open.m4a` | "Hey, I'm here. Just breathe with me." | 8 cm from one ear, dry, alternating sides |

Each distance speaks at most once every 45 s, with at least 14 s between any two lines, and only when she comes a
step closer. Calm's voice switches (Silence, voice off, volume 0) also silence her in Bloodbook.

## PROPOSED Bloodbook lines (not recorded, not approved)
These are proposals only. Nothing here is in the app. Ry and Marketing decide the words.

| Distance | PROPOSED line |
|---|---|
| Far | PROPOSED: "I'm out here." |
| Far (alt) | PROPOSED: "Keep going. I'll wait." |
| Close | PROPOSED: "You're getting closer." |
| Close (alt) | PROPOSED: "Listen. Can you hear it?" |
| Super close | PROPOSED: "It's right here." |
| Super close (alt) | PROPOSED: "Don't look away." |
| In your ear | PROPOSED: "I'm right here with you." |
| In your ear (alt) | PROPOSED: "Open it." |

Delivery note (proposed): far lines a little louder and plainer, in-ear lines soft and close like her Calm lines,
same even level (speech around -24 dBFS), same pauses. File names when ready: `bbvoice_far.m4a`, `bbvoice_close.m4a`,
`bbvoice_superclose.m4a`, `bbvoice_ear.m4a`; swapping them in is a one-line change in `BloodbookZoeyVoice.lines`.
