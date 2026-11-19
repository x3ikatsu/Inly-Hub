# pub-work-focus — Work Focus mode

Status: built into Inly Admin and InlyHub source, awaiting Ry's Face ID. **Not installed on the iPhone** (one big push). Public build 271054 unchanged.

## What changed and why

Ry, 17 Nov 2026, America/New_York:

- 9:09 PM ET (t599u–t600u): Inly is not a social media app, so people can use Inly Hub at work. Ry approved a Work Focus mode: when the iOS Work Focus is on, Inly SI stays practical (planning, timing, and a short reset between tasks). Bloodbook and horror content stay hidden until after hours, and the Monday Bloodbook Live Activity is held until Work Focus ends.

## User-visible behavior

- The person adds the Inly **Work Focus** filter to their Work Focus in the Settings app (Settings › Focus › Work › Add Filter). The filter is delivered on this iPhone through App Intents (`SetFocusFilterIntent`). Nothing is sent to Inly, and no new network path is opened.
- While Work Focus is on:
  - Inly SI stays practical: planning, timing questions, and a short reset between tasks. It does not bring up Bloodbook, RR, or other horror worlds.
  - The H3r tab shows an After hours screen instead of Bloodbook or RR: "Bloodbook will be here when Work Focus ends." A **Talk to Inly SI** button opens the chat. No horror artwork is shown, and there is no glow.
  - The Monday Bloodbook Live Activity and its local notification are held. When Work Focus ends, if it is still Monday, the held offer is shown. If Work Focus lasts past Monday, the offer does not roll to Tuesday — time is given back, and the next offer is next Monday (same rule as pub-weekly-bloodbook-checkin).
- Settings › Privacy › **Work Focus** shows On or Off, with a short footer that explains how to add Inly to a Work Focus. There is no in-app switch that pretends to be iOS Focus: the source of truth is the Focus filter.
- Reduce Motion: the After hours screen does not animate. VoiceOver reads the title, body, and talk button. Dynamic Type is used throughout.
- User copy never says "steady".

## InlySICore

Wired as a capability and a context signal. Feature `si.work-focus`, kinds `work.focus.on`, `work.focus.off`, `work.focus.held-checkin`, domain `.usage`. While Work Focus is on, the core remembers a short current fact ("Work Focus is on") with source "Work Focus filter · Sure," and the context assembler:

- pins a practical context line at the front for Inly SI chat, For you, shaped answers, live picture, headline check-ins, and the weekly check-in
- withholds Bloodbook and RR story-domain lines from those same readers, counted under `withheld["workFocus"]`

When Work Focus ends, the current fact is reconciled away. Events are content-free. Not syncable. The flag lives in UserDefaults on this iPhone only (`inly.workFocus.*`).

## Coordination with the weekly check-in

The weekly check-in worker's files (`WeeklyCheckIn.swift`, `WeeklyCheckInTiming.swift` in Hub and InlySICore, Calm session Live Activity files) were not edited. A `WorkFocusHost` sits beside `WeeklyCheckInHost` and holds or releases the Live Activity and notification from the outside. The release rule uses the weekly timing helper (`isMonday` / `monday(for:)`) so mid-week misses still do not roll to Tuesday.

## Files touched

- NEW `InlySICore/Sources/InlySICore/WorkFocus.swift` (copy, state, context helpers)
- NEW `InlySICore/Tests/InlySICoreTests/WorkFocusTests.swift`
- NEW `InlyHub/Hub/WorkFocusStore.swift` (app store, Focus-status monitor, host that holds the Monday Live Activity)
- NEW `InlyHub/Hub/WorkFocusFilterIntent.swift` (`SetFocusFilterIntent`)
- NEW `InlyHub/Hub/WorkFocusViews.swift` (After hours screen, Privacy section)
- NEW `TESTING/queued/WorkFocusItemTests.swift` (for the next full rigorous run; not dropped into RigorousUITests while run 20261117-193123 is still writing)
- EDIT `InlySICore` schema, `CapabilityRegistry`, `ContextAssembler`, tests, `INTEGRATION.md`, hooks
- EDIT `InlyHub/Hub/HubRootView.swift`, `CompanionModel.swift`, `InlySettingsView.swift`, `InlyHubApp.swift`, `Info.plist` (`NSFocusStatusUsageDescription`)
- EDIT `APP-REFRESH-PLAN.md` (A20, Settings, H3r, Inly SI)
- EDIT `PublicUpdateStore.swift` (review item `pub-work-focus`, awaiting Face ID)
- EDIT `CHANGELOG-BIGPUSH/README.md`, `TESTING/QUEUE.md`, `TESTING/queued/README.md`

Safety copy: `ios/.safety-work-focus-2026-11-17`.

## Permissions and privacy

One new usage string: `NSFocusStatusUsageDescription`, used only after the person has added the Inly filter to a Focus, so Inly can tell when that Focus has ended. Focus status is read on this iPhone only. The filter itself does not require a new prompt. No new network, no new entitlements, no camera, no location. The Work Focus flag is not included in sync, backup of the core, or "What left your phone" (nothing leaves the phone).

## Risks

- The system delivers `SetFocusFilterIntent` when a Focus that includes the Inly filter starts. Turning that Focus off is detected through Focus status once authorized, and through `perform()` when the system calls it on deactivation. Switching from Work to another Focus that does not include the Inly filter may leave Work Focus mode on until no Focus is active, or until the next filter delivery. Documented to the person: add the Inly filter to Work Focus (and only to Focus modes that should hide Bloodbook).
- The public app does not yet link InlySICore. The app store and the core share the same UserDefaults keys so Admin (which has both) stays in step. The practical-guidance line is also added in `CompanionPersona.instructions` so it is not dropped by the "notes are never directives" filter.
- The Monday hold lives in `WorkFocusHost`, not inside the weekly scheduler, so a Live Activity could appear for a moment if the scheduler fires during Work Focus before the host ends it. The host ends it immediately and cancels the pending notification.
- The Mac was under 4 GB free when this landed, so there was no package typecheck or simulator build. DEBUG `-inlyWorkFocus YES` and `-inlyOpen workfocus` are ready for stills when disk allows.
- User copy never says "steady."

## How to test

1. Logic: InlySICore `WorkFocusTests` (copy never says "steady"; persist on/off; held Monday releases only that Monday; chat context gets the practical line and withholds Bloodbook story; kinds record and reject unknowns; the current fact is usage-domain and is reconciled away).
2. Settings › Privacy › Work Focus: Off by default; footer copy; status reads "Work Focus is on" under `-inlyWorkFocus YES`.
3. DEBUG: `-inlySkipLaunch YES -inlyWorkFocus YES -inlyOpen her` (or `-inlyOpen workfocus`) shows the After hours screen, not Bloodbook or RR, with no glow. "Talk to Inly SI" opens the chat. `-inlyWorkFocus YES -inlyOpen chat` must not offer Bloodbook. `-inlyWorkFocus NO` (or omitting the flag) restores Bloodbook on H3r. Reduce Motion: After hours does not animate. No use of the word "steady" in user copy.
4. On a device: add the Inly filter to Work Focus, turn Work Focus on and off, confirm the After hours screen, the practical Inly SI tone, and that a due Monday Live Activity is held and then shown if Work Focus ends on Monday.
5. Queued for the next full 90-minute rigorous run as `Item_pub_work_focus` (file waiting in `TESTING/queued/`, to be moved into `RigorousUITests` when the current run finishes).

## Debug

`-inlyWorkFocus YES` or `NO` (DEBUG). `-inlyOpen workfocus` turns Work Focus on for the session and opens the After hours screen. Not for the public build.
