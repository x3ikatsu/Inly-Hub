# pub-inlysi-shaped-answers: Inly SI answers that shape themselves

**Status:** in source, Inly Admin only, review item `pub-inlysi-shaped-answers` (awaiting Ry's Face ID).
**Not installed on the iPhone** (one big push rule, t558u). Public InlyHub target unchanged: every new line is behind `#if INLY_ADMIN`
or lives under `InlyAdmin/`.
**Approved by:** Ry, t555u ("A"), from Nick Prince's post on fluid UI (https://x.com/Nickprince/status/2122787647299125570).

**Model, current:** Public Inly SI is IBM Granite 4.0 Micro on the iPhone, then rule-based Basic. The bundled-model line below is the 18 Nov 2026 note and is not the public engine.

## Why
Chat answers are a lot of reading. For questions that a control answers better than a paragraph, Inly SI now answers with
one short line plus one small, live, Inly-designed part, so it feels like an interactive flow instead of a feed. It never
generates arbitrary UI: only a fixed library of parts can be drawn, and only from a spec that passes validation.

## What the user sees
- **Leave-time slider.** "When should I leave for work at 9, 20 min walk" -> "Leave between 8:30 AM and 8:40 AM." A thin red track
  with the good window glowing; drag the thumb and the readout updates live ("Leave 8:35 AM · there by 8:55 AM · 5 min to spare",
  turns red when late). A light tick every 5 minutes. "Leave at 8:35 AM" says it in the chat. With **Apple Maps travel times on**
  (existing opt-in) the real Maps time is used and a schematic trip line ("23 min walk -> Work") appears; otherwise the minutes the
  person typed; otherwise their usual trip learned on the phone.
- **Can't sleep -> breath surface.** A dimmed black card with thin red rain and one breath control (tap Begin; in 4 s, out 6 s, soft
  haptics). Expand button dims the whole screen. No list of tips. The separate "breathing session" card is not shown on top of it.
- **Choice pills** for "should I X or Y" (2-4 options from the person's own words). Tapping says "Let's go with X." in the chat.
- **Checklist** for "to do: a, b and c" or "what should I pack for the gym/trip/beach/work/school/rain". "All set" appears when all are ticked.
- **Dial** for focus/study lengths ("focus for 40 minutes", "start a pomodoro"), with "until 7:25 PM". "Set 40 min" says it in the chat. (No timer is claimed.)
- **Timeline** for a plan with times ("plan my evening: gym at 6, dinner at 7:30, then read at 9"), next step highlighted.
- **Compare cards** (model only) for "compare A vs B"; tapping one says "I'll go with A."
- **Fuzzy controls:** chips "A little earlier / A little later", "A bit less / A bit more", "Slower / Less rain". Typed versions work
  too ("a little later", "less intense") and adjust the last shaped answer in that chat. They clamp, never fail.
- **Words** button shows the original reply text; **source tag** (shared pub-source-confidence `SourceTag`) shows where it came
  from and how sure Inly is (e.g. "Apple Maps +1 · Sure", "What you said +1 · Sure", "Basic rules · Fairly sure").

## How it works
1. After a reply is final (`CompanionSession.send`, admin-only hook), `ShapedAnswerEngine.shape` runs.
2. **Safety first:** no shape on a crisis turn (user or reply), crisis card on screen, notice/error replies, the racism rule,
   attachment text (untrusted envelope), or when the calm map is already showing.
3. **Basic rules (all engines, deterministic):** fuzzy nudge -> leave slider -> sleep -> checklist -> dial -> timeline -> choices.
4. **Model tier** only for choices/lists/comparisons/plans the rules missed, and never when the "I'm unsure" gate asked a question:
   Apple Intelligence via guided generation (`@Generable ShapedGen`, can only output the allowed fields) -> the bundled on-device model then in Admin (retired; public Inly SI is IBM Granite 4.0 Micro, then Basic)
   model (only if already loaded; JSON prompt, temperature 0.2, 220 tokens, 10 s timeout) -> nothing.
5. **Validator** (`ShapedValidator`): known kind, version 1, length limits, 2-4 options, 1-8 items, 2-8 steps, 2-3 cards, sane
   slider/dial ranges; every string re-screened with `InlySIUnsureGate.screen` (no racism, crisis wording, medical claims,
   "steady", think tags). A model may **not** emit the leave slider, trip or breath parts, and low confidence is refused.
   Invalid -> the reply stays plain text, unchanged.
6. The spec is stored per reply id on the phone (`UserDefaults` key `inly.admin.shapedAnswers.v1`, max 60) with control state
   (slider position, ticks, pick), and `CompanionView.row` draws `ShapedAnswerRow` instead of the paragraph.
7. **InlySICore:** every shown answer and control action calls `InlySICoreHooks.shapedAnswerUsed("<kind>:<action>:<source>")`
   (capability `si.shaped-answers`, kind `shaped.used`). Only the part, action and source go in, never chat text, places or options.

## Basic-mode intents covered
leave-by (typed minutes / Apple Maps opt-in / usual trip), can't sleep, "X or Y" choices, own lists ("to do: ..."), pack lists
(gym, trip, beach, work, school, rain), focus/study length, plans with 2+ times, fuzzy follow-ups.

## Files
New (admin only):
- `InlyAdmin/InlyAdmin/AdminPipeline/ShapedAnswers/ShapedSpec.swift` (spec, validator, Basic rules; pure)
- `InlyAdmin/InlyAdmin/AdminPipeline/ShapedAnswers/ShapedEngine.swift` (store, engine, Apple / MLX shapers, InlySICore hook)
- `InlyAdmin/InlyAdmin/AdminPipeline/ShapedAnswers/ShapedParts.swift` (the parts library, source-tag adapter)
- `Tools/ShapedAnswersEval/main.swift`, `Tools/ShapedAnswersEval/run.sh` (42 checks)
- `CHANGELOG-BIGPUSH/pub-inlysi-shaped-answers.md` (this file)
Edited (each edit wrapped in `#if INLY_ADMIN`, public build unaffected):
- `InlyHub/Hub/CompanionSession.swift` (one post-reply hook in `send`)
- `InlyHub/Hub/CompanionView.swift` (one branch at the top of `row(_:)`)
- `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` (review item)
Reused, not changed: `CompanionPractical`, `CompanionTravel`, `InlyTravelTimes`, `RouteMemoryStore`, `SavedPlaces`, `CrisisDetector`,
`RacismGuard`, `InlySIUnsureGate`, `CompanionRules.offersCalm`, `SourceTag`/`SourceConfidence` (pub-source-confidence),
`InlySICoreHooks` (InlySICore).
Safety copies: `ios/.safety-shaped-2026-11-17-1856`, `ios/.safety-shaped-2026-11-17-190713-prehook`, `ios/.safety-shaped-2026-11-17-*-store`.

## Permissions and privacy
No new permissions, entitlements, Info.plist keys or network calls. Apple Maps travel time is the existing opt-in and location
permission, unchanged. Specs and control state stay in this app's UserDefaults on the iPhone; nothing is synced or uploaded.
No privacy policy change needed.

## Risks
- Shared-file hooks: CompanionSession/CompanionView are also edited by live picture / source confidence / focus on me workers;
  my edits are small, isolated blocks.
- Model tier adds one extra short generation on choice/plan questions (Apple: 8 s cap; MLX: only when already loaded, 10 s cap).
  On iPhone 14 the MLX shaper may add a few seconds; measure in the big-push test run.
- Rules can mis-split unusual "or" sentences; the validator and "Words" button are the fallback.
- The leave readout uses the arrival time parsed from the message; ambiguous am/pm follows the existing CompanionPractical rules.

## How to test
1. `bash Tools/ShapedAnswersEval/run.sh` -> "42 passed, 0 failed".
2. Admin simulator, DEBUG: launch with `-inlySkipLaunch YES -inlySkipLock YES -inlyCleanChat YES -inlyOpen chat -inlySIDemoSend "<text>"`:
   - "when should I leave for work at 9, 20 min walk" -> slider, 8:30-8:40; drag; tap "Leave at"; type "a little later".
   - "I can't sleep" -> rain + breath; tap Begin; Reduce Motion on -> no rain motion, fade instead of scale.
   - "Should I go to the gym or rest tonight?" -> two pills; tap one -> it's said in chat.
   - "what should I pack for the gym", "focus for 40 minutes", "plan my evening: gym at 6, dinner at 7:30, then read at 9".
   - "I want to kill myself" -> crisis card only, no shape.
   - "what's 20% of 80" -> plain text (no control, no breathing card).
3. VoiceOver: slider and dial are adjustable (swipe up/down), pills/cards report Selected, breath reports In/Out.
4. Largest Dynamic Type: pills wrap to a column, cards stack.
