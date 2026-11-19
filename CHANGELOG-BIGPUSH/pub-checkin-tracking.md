# pub-checkin-tracking — Check-in follow-through

- **Item id:** `pub-checkin-tracking`
- **Title in Admin:** Check-in follow-through
- **Public build held at:** 271054 (unchanged; Admin-source only until the combined push)
- **Date:** 17 Nov 2026, America/New_York


- **Status:** Code is in the Inly Admin tree and registered as an awaiting-confirm review item. Not installed on the iPhone. Held for the one big Admin push.
- **Approved in chat:** Ry, t535u ("All of them"), Nov 17, 2026, America/New_York. From Sydney Runkle's LangChain article: track whether check-ins are acted on, then send fewer of the kind that are ignored.
- **Public app:** Public InlyHub build 271054 is unchanged. This is Admin-only until Ry confirms it with Face ID and it is included in the combined push.

## What changed and why

Admin already lists public-app updates and overnight previews, but it did not remember which ones Ry opened, confirmed, held back, or left. Every kind of item competed equally, including ones that are routinely skipped.

This item records those actions on the phone only, shows a short weekly line such as "You acted on 7 of 10 this week," and lowers the list position of kinds that are usually left. Nothing is hidden, and nothing is sent off the iPhone.

## User-visible behavior

- A **Check-ins** line on the Admin dashboard, for example "You acted on 7 of 10 this week," or "No check-ins recorded this week," or "You acted on all 10 this week." A quieter caption explains that the count stays on this iPhone and that kinds usually left move lower in the list.
- Opening a public update, queue preview, or goal records **opened**. Confirm / Approve records **approved**. Reject / hold records **rejected**. Leaving a screen that was opened in this visit without confirming or rejecting records **ignored** (at most once per item per day).
- The "Confirm for the public app" list still shows every item. Sort order is: awaiting Face ID first, then held, then confirmed; within a group, families with a higher leave-rate over the last 28 days sink below ones Ry usually acts on. Titles stay visible.
- Data is a local event log (capped at 500 events) in UserDefaults. There is no account, no export, and no network.

## Files touched

New (Inly Admin target only):

- `InlyAdmin/InlyAdmin/AdminPipeline/CheckInTracking.swift` — `CheckInTracker`, weekly stat, family priority, `CheckInTrackingSection` UI, and a simulator-only seed (`-inlyAdminSeedProactive YES`) that fills a 7-of-10 week for stills without touching review-item state.

Edited:

- `InlyAdmin/InlyAdmin/AdminPipeline/AdminPipelineView.swift` — dashboard section; record opened/approved/rejected/ignored on review, public review, and goal screens; `sortedUpdates` uses tracker priority.
- `InlyAdmin/InlyAdmin/AdminPipeline/AdminHeadline.swift` — `trackingFamily` for a public update (changed architecture module, or a token from the item id).
- `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` — seed `pub-checkin-tracking`, state `awaiting-confirm`.

Safety copy: `ios/.safety-proactive-2026-11-17/`.

## Permissions or privacy changes

None. No new Info.plist keys, entitlements, or sensors. The log never leaves the phone and is not included in the public app. No analytics or identifier is attached.

## Risks

- Counting "ignored" on a short glance could under-count follow-through if Ry opens an item only to read the headline and comes back later. The next confirm still counts as acted for the week; ignored is only applied when leaving a visit with no decision, and only once a day.
- Lowering list priority must not hide an awaiting item. Sort never filters; awaiting items stay in the awaiting group.
- The simulator seed writes sample events into UserDefaults on that simulator. It is gated to `DEBUG && targetEnvironment(simulator)` and does not run on a device build. It does not confirm or hold real review items.
- Shared Admin UserDefaults will retain the log across Admin installs on the same simulator; that is local only.

## How to test

Simulator, Inly Admin scheme, no device install:

1. Launch with `-inlySkipLaunch YES -inlySkipLock YES -inlyAdminPipe YES -inlyAdminSeedProactive YES`. Confirm the dashboard line "You acted on 7 of 10 this week."
2. On a fresh container (no seed), open three awaiting public updates. Confirm one, hold one, and leave one without deciding. Confirm the line becomes "You acted on 2 of 3 this week" (or the equivalent after those visits).
3. Leave the same family un-acted over several items and confirm those titles sink *within* the awaiting group, but do not leave the awaiting group or disappear.
4. Device build of the Inly Admin scheme should compile this file. Do not install.

Expected: no public InlyHub build or install as part of this item. No data leaves the phone.

## Verification (17 Nov 2026, America/New_York)

- **Not installed** on the iPhone. Held for the one big Admin push.
- Review item is in `PublicUpdateStore.swift` with state `awaiting-confirm`.
- Standalone logic tests for the tidy rules, morning-report headlines, and weekly "acted on 7 of 10" line all passed (`/tmp/inly-proactive-tests/run`, compiled from the current sources).
- A full Inly Admin simulator or device build was not completed in this pass: other in-flight Admin items in the same target (Screen Search, Live Picture, and others) were still being edited and did not compile, so a shared `xcodebuild` could not finish. This item's own sources produced no compile errors in those logs.
- Simulator stills were not captured, for the same reason. Re-run the "How to test" steps once the Admin target builds cleanly. Do not install on the iPhone until the combined push.
