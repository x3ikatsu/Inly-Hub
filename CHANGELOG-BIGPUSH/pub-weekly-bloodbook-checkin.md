# pub-weekly-bloodbook-checkin — Weekly Bloodbook check-in (Mondays)

Status: built into Inly Admin / Hub source, awaiting Ry's Face ID. **Not installed on the iPhone** (one big push). Public build 271054 unchanged. No simulator build or typecheck in this pass: the Mac was under 4 GB free.

## What changed and why

Ry, 17 Nov 2026, 9:04 PM ET, America/New_York (t598u): Inly's core mission is to give people their time back. Replace daily check-ins with a weekly check-in delivered through Bloodbook every Monday. Inly SI picks the best time that Monday to push a Live Activity to the lock screen.

## Daily paths reviewed (nothing was deleted; safety copy first)

Safety copy: `ios/.safety-weekly-checkin-2026-11-17/`.

| Path | What it was | What we did |
|---|---|---|
| `pub-headline-checkins` / `AdminCheckInHeadline` / Goals morning report | Admin review headlines and the morning Goals report. These are on-demand Admin tools, not a scheduled ping that takes the person's time. | Left as on-demand Admin tools. Accessibility id `admin.morningReport` is unchanged so existing tests keep working. |
| `pub-checkin-tracking` / `CheckInTracker` | Follow-through for Admin review items; already uses a week line ("You acted on 7 of 10 this week."). Event history is kept. | History is still readable. The week-stat math is unchanged (existing rigorous tests). A new "Bloodbook, Mondays" history block lists weekly Bloodbook check-ins next to it. Completing or setting aside a Bloodbook check-in also records a `bloodbook-weekly` event. |
| Proactive (`AdminProactiveRuntime`, `-inlyAdminSeedProactive`) | Nightly memory tidy (background, charging and idle) and a Simulator seed for Admin check-in stats. Not a user-facing daily check-in ping. | Left nightly. Tidying is not a check-in and does not take the person's time. |
| Future Self bedtime reminder / morning follow-up | Opt-in Wind down reminder (repeats daily only if the person turns it on) and a morning follow-up for a saved Future Self step. | Left as-is. These are not Bloodbook check-ins. |
| Walk nudge | At most once a day, only after a stressed check-in in chat. | Left as-is. It is a contextual offer, not a ritual check-in. |
| Daily module (Word / Person of the Day) | Calendar-day catalogs on the Home feed. Passive reading, not a check-in. | Catalogs stay daily. On Monday only, the feed also shows a "This week's check-in" Bloodbook card. |
| Daily / weekly notifications for a Bloodbook check-in | None existed. No `UNUserNotificationCenter` daily check-in was scheduled. | New Monday-only local notification (`com.inly.hub.weeklyBloodbookCheckIn`, non-repeating). Retired daily identifiers are cancelled if they ever appear: `com.inly.hub.dailyCheckIn`, `com.inly.hub.checkin.daily`, `com.inly.hub.daily.bloodbook.checkin`. |

## User-visible behavior

- One Bloodbook check-in a week, on Monday. If Monday's window is missed, Inly SI waits until the next Monday. No mid-week nudge.
- Inly SI picks the moment on this iPhone from: usual unlock and free times (app opens and Bloodbook starts), calendar busy periods only if the person already granted calendar access (For you), learned quiet / sleep hours from those unlocks, and the adaptive-red dark-room signal (and hours that have often looked dark). No camera. Nothing is sent away.
- When there is not enough data (fewer than three useful timestamps), the default is Monday 6:30 PM local, in a one-hour window. Offers stay between 10:00 AM and 9:30 PM local.
- At that time, a local notification can appear, and a Bloodbook-style Live Activity is started when the app can (foreground, or when the notification is delivered while the app can run). True unattended Live Activity start would need push-to-start, which this item does not use, because nothing should leave the phone. The local notification is the on-device stand-in; tapping it (or opening the app in the window) starts the Live Activity and the short sheet.
- Lock screen / Dynamic Island (reuses the existing Calm widget extension and `CalmSessionAttributes`, new kind `weeklyCheckIn`): Inly red, Calm mark, no neon, no breath-phase UI. Copy: "A short check-in for this week. Take a minute when you're ready." / "Your time is yours." Buttons: Open, Not this week. Ending a Calm session no longer dismisses this offer.
- The short sheet opens on Bloodbook: the same invitation, a line-or-two field, Done, Not this week, Open Bloodbook, a toggle to turn Monday offers off, and readable history of earlier check-ins. "This is meant to be short. Your time is yours."
- Home feed: Monday-only card, same invitation. Word / Person of the Day stay as they are.
- Admin check-ins section shows Bloodbook Monday history. Notes stay on this iPhone.
- Off by the toggle on the sheet (default on). Debug: `-inlyOpen bbcheckin` or `weeklycheckin`, or `-inlyWeeklyCheckInNow YES`.

## How timing is chosen (`WeeklyCheckInTiming` in InlySICore)

1. Find this week's Monday (week starts Monday, not the system `firstWeekday`). If this Monday's respectful evening has already ended, or this week's check-in is already done, use next Monday.
2. If there are at least three useful unlock or free-start timestamps between 10:00 AM and 9:00 PM, outside learned quiet hours, bucket them into 30-minute slots (Monday samples preferred). Prefer slots that also had a Bloodbook / session start.
3. Skip slots that overlap a granted calendar event (with a short pad), skip quiet / sleep hours, and prefer not to fire after 8:00 PM in hours that usually look dark.
4. Otherwise use the default Monday 6:30 PM window, with a readable source of "Default Monday evening window" or "Usually free around 7 PM on Mondays".
5. The offer can still appear later the same Monday (until 9:30 PM) if the person did not catch the exact minute.

## Files touched

- NEW `InlySICore/Sources/InlySICore/WeeklyCheckInTiming.swift` (and an identical Hub copy at `InlyHub/Hub/WeeklyCheckInTiming.swift`; `Tools/WeeklyCheckInEval/check-drift.sh`)
- NEW `InlyHub/Hub/WeeklyCheckIn.swift` (store, history, scheduler, local notification, Live Activity starter, sheet, `WeeklyCheckInHost`)
- NEW `Tools/WeeklyCheckInEval/` (logic tests + drift check; do not compile while disk is under 4 GB)
- NEW `TESTING/queued/WeeklyCheckInItemTests.swift` (next full rigorous run only)
- NEW `ios/.safety-weekly-checkin-2026-11-17/` (pre-edit copies)
- EDIT `InlySICore` schema, `CapabilityRegistry`, hooks, tests, `INTEGRATION.md`
- EDIT `Shared/CalmSession/CalmSessionAttributes.swift`, `EndCalmSessionIntent.swift` (adds `DismissWeeklyCheckInIntent` and `OpenWeeklyCheckInIntent`)
- EDIT `InlyHubWidgets/CalmSessionLiveActivity.swift`, `InlyHub/Hub/CalmSession.swift`
- EDIT `InlyHub/Hub/HubRootView.swift`, `HubModel.swift`, `Daily/DailyViews.swift`, `Daily/INTEGRATION.md`, `Daily/README.md`
- EDIT `InlyAdmin/InlyAdmin/AdminPipeline/CheckInTracking.swift`
- EDIT `PublicUpdateStore.swift`, `CHANGELOG-BIGPUSH/README.md`, `TESTING/QUEUE.md`, `TESTING/queued/README.md`, `APP-REFRESH-PLAN.md`

## Permissions and privacy

Notification permission is requested only to schedule the Monday local notification (same class of permission as the opt-in Wind down reminder). Calendar is read only if it is already allowed for For you; this feature never asks for it. Health sleep is not queried in this pass; quiet hours are learned from unlock times on this iPhone. The dark-room signal uses the existing adaptive-red path (screen brightness and time, never a camera). Check-in notes stay in local UserDefaults on this iPhone and are not written to InlySICore (core events are content-free). Not syncable. No new network path.

## InlySICore

Wired. Feature `si.weekly-checkin`, kinds `checkin.scheduled`, `checkin.offered`, `checkin.opened`, `checkin.completed`. Consumes usage, calendar, device, wellbeing. Hooks: `weeklyCheckInScheduled/Offered/Opened/Completed`. The public app still does not link the package; timing also lives in the Hub copy until the app refresh adopts InlySICore.

## Risks

- Starting a Live Activity while the app is not running requires push-to-start, which we do not use. The local notification is the reliable on-device prompt; the Live Activity appears when the app can start it. The changelog and tests should treat that as expected, not as a failure.
- `CalmSessionAttributes` is now shared by breathing sessions and the weekly offer. `CalmSessionActions.endAll()` only ends breath sessions, so a Calm end or launch reap cannot dismiss the Monday offer. Starting a breath session will not request a second Live Activity if one is already up; the offer waits.
- Setting `UNUserNotificationCenter.delegate` only happens when no delegate is set, so a later feature that needs the delegate must share or chain it.
- Disk was under 4 GB, so there is no typecheck or simulator still in this pass. Do not typecheck until the Mac has at least 4 GB free. Do not install on the iPhone.
- Existing Admin headline / tracking / tidy / Daily catalog tests should still pass: their behavior was not removed.

## How to test

1. Logic, when disk allows: `ios/Tools/WeeklyCheckInEval/run.sh` and `InlySICore` tests (`testWeeklyCheckInDefaultMondayEveningWindow`, `testWeeklyCheckInMissedMondayWaitsUntilNextMonday`, `testWeeklyCheckInLearnsMondayFreeTimeAndAvoidsCalendarAndQuietHours`, `testWeeklyCheckInCopyNeverUsesTheBannedWord`). `check-drift.sh` must report no drift between the two timing files.
2. DEBUG: `-inlySkipLaunch YES -inlyOpen bbcheckin` (or `weeklycheckin`, or `-inlyWeeklyCheckInNow YES`) opens Bloodbook and the short sheet. Copy includes "Your time is yours." History is empty at first, then readable after Done. Toggle off cancels the pending notification.
3. Timing: with no history, the scheduled fire is Monday 6:30 PM local. After several Monday unlocks around 7 PM and a calendar meeting 6–7 PM (For you calendar already on), the chosen time should sit outside that meeting.
4. A Tuesday launch must not offer or notify until the next Monday.
5. Live Activity (device look, when disk allows): Bloodbook lock-screen card in Inly red, no breath UI, Open and Not this week. Starting and ending a Calm session must not dismiss it. User-facing strings must not use the banned adjective from the copy rule.
6. Queued for the next full 90-minute rigorous run as `Item_pub_weekly_bloodbook_checkin` in `TESTING/queued/`. Do not compile it into `RigorousUITests` until run 20261117-193123 has finished.

## Debug

`-inlyOpen bbcheckin` or `-inlyOpen weeklycheckin`. `-inlyWeeklyCheckInNow YES`. Not for the public build.
