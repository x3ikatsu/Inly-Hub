# pub-source-confidence — Where it came from, how sure Inly is

Status: built into Inly Admin source, awaiting Ry's Face ID. **Not installed on the iPhone** (one big push). Public build 271054 unchanged.

## What changed and why
"Every screen tells you what it knows, how it knows it, and how sure it is" (t551u, "Build all of it"). One shared component instead of per-screen badges, so it stays quiet and consistent.

## User-visible behavior
- `SourceTag`: four thin red ticks (filled = confidence, brighter glow when something changed) + one caption line, e.g. "Calendar · Sure", "Apple Health +1 · Fairly sure". Tap → small popover: sources (icon, name, detail, how long ago), how sure (Not sure / Somewhat sure / Fairly sure / Sure, plain explanation), why, and "Worked out on this iPhone." Stories read "Unreliable … Reliable" and "Fiction. Nothing in this report is real."
- Where it appears: For you cards, Daily feed cards (Word / Person of the Day), calm map card, Goals morning report (Inly Admin), every Live picture observation, every Bloodbook/RR report.
- **Inly SI answers:** a tag appears under a reply only when it (a) came through the "I'm unsure" gate (low confidence, "It's better to ask than to guess"), (b) is plain math from your numbers (Sure), (c) is a leave-by/travel answer (saved places, Apple Maps if on), (d) echoes a memory note, or (e) mentions Health numbers while Health is allowed. Ordinary chat gets no tag. Crisis notices, the racism rule line and "Opening Bloodbook." never get one.

## Files touched
- NEW `InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/SourceConfidence.swift` (`InlyConfidence`, `InlySource`, `SourceConfidence`, `SourceTag`, `SourceDetail`, `ConfidenceTicks`, `GlowRule`, `SourceTags` presets)
- NEW `.../LivePicture/AnswerProvenance.swift` (rules + store of the last 300 reply tags, `AnswerSourceFootnote`)
- EDIT `InlyHub/Hub/CompanionView.swift` (`#if INLY_ADMIN` footnote modifier on reply rows)
- EDIT `InlyHub/Hub/CompanionSession.swift` (`#if INLY_ADMIN` one call in `run`'s defer)
- EDIT `InlyHub/Hub/InlyForYouView.swift`, `InlyHub/Hub/InlyCalmMap.swift`, `InlyHub/Daily/DailyViews.swift` (`#if INLY_ADMIN` one tag each)
- EDIT `InlyAdmin/InlyAdmin/AdminPipeline/GoalsMorningReport.swift` (one tag line)
- EDIT `PublicUpdateStore.swift` (review item)

## Permissions and privacy
None new. Computed on device from data already in the app. Reply tags stored in UserDefaults `inly.admin.answerProvenance.v1` (300 max). Diff §6.

## InlySICore
Posts `answerSource` (reply id + summary only) via `InlySICoreBridge`. When the core lands, its context assembly should hand `AnswerProvenance` the actual context items used, replacing the text heuristics.

## Risks
- Heuristic provenance (text matching) can miss a source or, rarely, attribute one that wasn't used; the confidence is capped at "Fairly sure" for context answers and "Somewhat sure" in Basic mode for that reason.
- A tag inside a card button uses a high-priority tap so it opens the popover instead of the card; verify on device.

## How to test
1. Simulator Home: For you (`-inlyForYouSeed 1`) and Daily cards show tags; tap one → popover.
2. Inly SI: ask "I have work at 9, it's a 20 minute walk, when should I leave?" → tag with places. Ask something vague with the gate demo (`-inlySIDemoScore 0.2`) → "“I'm unsure” check · Not sure".
3. Crisis phrase → crisis card only, no tag.
