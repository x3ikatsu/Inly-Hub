# pub-headline-checkins — Headline check-ins

- **Item id:** `pub-headline-checkins`
- **Title in Admin:** Headline check-ins
- **Public build held at:** 271054 (unchanged; Admin-source only until the combined push)
- **Date:** 17 Nov 2026, America/New_York


- **Status:** Code is in the Inly Admin tree and registered as an awaiting-confirm review item. Not installed on the iPhone. Held for the one big Admin push.
- **Approved in chat:** Ry, t535u ("All of them"), Nov 17, 2026, America/New_York. From Sydney Runkle's LangChain article on proactive agents: check-ins should open with a short headline that's quick to review.
- **Public app:** Public InlyHub build 271054 is unchanged. This is Admin-only until Ry confirms it with Face ID and it is included in the combined push.

## What changed and why

Admin check-ins were a wall of detail: summary, architecture, tests, and actions all visible at once. The Goals area had no morning headline either, so overnight progress was buried in step counts.

This item makes the Goals morning report and every review item or check-in open with a one- or two-sentence headline that says what changed and whether it needs Ry. Details stay collapsed underneath, on the Admin black field with a thin glowing red frame, so a morning pass can be scanned and acted on without reading everything.

## User-visible behavior

- A **Morning report** sits near the top of the Admin dashboard. It opens with a short headline such as "2 goal steps are done. One step is waiting on you." or "No overnight goal steps finished. Nothing in Goals needs you." A "Needs you" mark appears when something is held or blocked. "Show details" reveals the per-goal counts, waiting-step reasons, and last-run line.
- Every **public-app review item** and **queue preview** opens with a headline (for example, "Headline check-ins is ready to review. It needs your Face ID before it can go into the public app.") and a "Needs you" mark when action is required. Summary, architecture, before/after stills, and tests are behind "Show details." Reject and Face ID Confirm/Approve stay visible so a decision can be made without expanding.
- A **goal** screen opens the same way: a headline about done / waiting / next steps, with definition of done and budget behind details. The step list stays visible so Ry can still open a waiting step directly.
- Look: thin glowing red line on black, same Admin language as the rest of the control room. No new product word was introduced in the copy.

## Files touched

New (Inly Admin target only; picked up by the synchronized `InlyAdmin/` group):

- `InlyAdmin/InlyAdmin/AdminPipeline/AdminHeadline.swift` — `AdminHeadlineCard` and `AdminCheckInHeadline` helpers for public updates, queue previews, and goals.
- `InlyAdmin/InlyAdmin/AdminPipeline/GoalsMorningReport.swift` — report model, headline writer, and `GoalsMorningReportView`.

Edited:

- `InlyAdmin/InlyAdmin/AdminPipeline/AdminReviewView.swift` — headline card first; details collapsed; actions always visible.
- `InlyAdmin/InlyAdmin/AdminPipeline/AdminPipelineView.swift` — morning report on the dashboard; headline wiring for review, public review, and goal detail; DEBUG simulator hooks (`inlyAdminOpenUpdate`, `inlyAdminFocus`, scroll-to-tidy).
- `InlyAdmin/InlyAdmin/AdminPipeline/AdminLink.swift` — `seedProactiveIfAsked()` (`-inlyAdminSeedProactive YES`) fills a richer Goals sample for simulator stills only.
- `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` — seed `pub-headline-checkins`, state `awaiting-confirm`.

Safety copy (not part of the app): `ios/.safety-proactive-2026-11-17/`.

## Permissions or privacy changes

None. No new Info.plist keys, entitlements, network, or sensors. Headlines are computed on the phone from data already in Admin (goals, queue, review items).

## Risks

- A weak or generic headline could hide an important test failure. Mitigated by still showing test chips and hold reasons once details are opened, and by calling out failed tests in the preview headline itself ("a test did not pass. It needs you.").
- Face ID actions stay on screen while details are collapsed, which is intentional, but a hurried confirm is still a confirm. The existing "this item only, nothing is uploaded" line is unchanged.
- Simulator-only flags never ship in a device Release build (`DEBUG && targetEnvironment(simulator)`).

## How to test

Simulator, Inly Admin scheme, no device install:

1. Launch with `-inlySkipLaunch YES -inlySkipLock YES -inlyAdminPipe YES -inlyAdminDemo YES -inlyAdminSeedProactive YES`.
2. Dashboard: confirm the morning report headline and "Needs you" for the seeded held age-rating step. Expand details and confirm goal lines and last-run text.
3. Open a public update (`-inlyAdminOpenUpdate pub-headline-checkins` or tap the row). Confirm the headline, collapsed details, and visible Confirm / Reject. Expand with "Show details" (or `-inlyAdminExpandHeadline YES`) and confirm summary, architecture, and tests.
4. Open the seeded goal. Confirm the headline and that steps remain listed.
5. With Reduce Motion / Dynamic Type, the card should still read cleanly. Copy must never use the reserved product word.

Expected: public InlyHub is not built or installed as part of this item.

## Verification (17 Nov 2026, America/New_York)

- **Not installed** on the iPhone. Held for the one big Admin push.
- Review item is in `PublicUpdateStore.swift` with state `awaiting-confirm`.
- Standalone logic tests for the tidy rules, morning-report headlines, and weekly "acted on 7 of 10" line all passed (`/tmp/inly-proactive-tests/run`, compiled from the current sources).
- A full Inly Admin simulator or device build was not completed in this pass: other in-flight Admin items in the same target (Screen Search, Live Picture, and others) were still being edited and did not compile, so a shared `xcodebuild` could not finish. This item's own sources produced no compile errors in those logs.
- Simulator stills were not captured, for the same reason. Re-run the "How to test" steps once the Admin target builds cleanly. Do not install on the iPhone until the combined push.
