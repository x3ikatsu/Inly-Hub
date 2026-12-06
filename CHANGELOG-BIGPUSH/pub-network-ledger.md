# pub-network-ledger — What left your phone

Status: built into Inly Admin source, awaiting Ry's Face ID. **Not installed on the iPhone** (one big push). Public build 271054 unchanged.

## What changed and why

Ry, 17 Nov 2026, America/New_York:

- 8:48 PM ET (t587u): "Do that" — approve a Settings screen that lists every network connection the app has ever made, so a claim that Inly SI runs on this iPhone can be checked.
- 8:51 PM ET (t588u): "it should let the user know in real time too."
- 8:52 PM ET (t589u): "add a little red loading bar in their."

Most apps say nothing leaves the phone. This one shows the log. Every outbound request is recorded on this iPhone, and a small live banner appears while a request is in flight.

## User-visible behavior

- Settings › Privacy › **What left your phone**. Empty state: "Nothing has left your phone." When there are rows, each one shows the time, the host (never a full URL), the purpose (for example "Syncing to iCloud"), a size if it is known, and "You allowed this" when the person opted in.
- A switch on that screen, **Live connection alerts**, is on by default. When something leaves this iPhone, a small Apple-like pill appears at the top (in the spirit of a Dynamic Island / status-bar banner) naming the feature, for example "Syncing to iCloud." Tapping it opens this list. The pill fades when the request ends. Reduce Motion skips the slide and fade, and hides the pill as soon as the request is done.
- Inside the pill, a thin Inly-red loading bar (the same crimson token as the rest of the app, so it follows brighter reds in the dark). No neon glow and no bloom. Determinate when the byte count is known; a soft shimmer when it is not. Under Reduce Motion the bar is a still segment, no shimmer. When the request ends, the bar eases to full and then the pill fades (or snaps, with Reduce Motion).
- Clearing the list only removes the record on this iPhone; it does not undo a connection that already happened. "Delete all my data" also clears the ledger, because `InlySICore.eraseAll()` does.

## How requests are logged

A single on-device ledger in InlySICore (`NetworkLedger`, `network.v1.jsonl` in the core's Application Support folder, Data Protected, excluded from backup). Each row stores time, host, feature or capability, purpose, bytes sent and received, and whether the person opted in. Payloads, paths, query strings, headers, and bodies are never stored. A host that is passed as a URL is reduced to the host name only.

Every opt-in path goes through `InlyNetwork`:

| Path | Purpose shown | Host (typical) | Opt-in |
|---|---|---|---|
| iCloud sync | Syncing to iCloud | icloud.com | The iCloud switch, on by default. The record is sealed on the iPhone with or without Advanced Data Protection. |
| Sign in with Apple | Signing in with Apple / Checking Sign in with Apple | appleid.apple.com | The person taps Sign in with Apple |
| Shazam (worldwide catalog only) | Identifying this song | shazam.apple.com | The worldwide Shazam opt-in. A bundled local catalog stays on this iPhone and is not logged. |
| Apple Maps / Calm map | Getting directions / Looking up a place | maps.apple.com | The Apple Maps switch |
| WeatherKit | Checking the weather | weatherkit.apple.com | The weather switch, off by default |
| Admin relay | Talking to your Mac | the Mac's name or address | Using Inly Admin with the relay |
| Nearby sync | Syncing with a nearby device | local | The Nearby switch, on by default and can be turned off |
| Model downloads | Downloading a model | (hook ready) | No download path exists today; models are bundled or already on the device |

HTTP work that uses `InlyNetwork.data(for:)` is also logged, with byte counts from the response, never the body.

## Files touched

- NEW `InlySICore/Sources/InlySICore/NetworkLedger.swift` (ledger, host sanitizing, live-bar math)
- NEW `InlyHub/Hub/InlyNetwork.swift` (the one gate, live-alert prefs, DEBUG traffic probe)
- NEW `InlyHub/Hub/WhatLeftYourPhoneView.swift`
- NEW `InlyHub/Hub/NetworkLivePill.swift` (pill, thin red bar, Reduce Motion, DEBUG `-inlyNetworkDemo`)
- NEW `Tools/NetworkLedgerEval/` (logic tests)
- NEW `TESTING/queued/NetworkLedgerItemTests.swift` (for the next full rigorous run; not dropped into RigorousUITests while run 20261117-193123 is still writing)
- EDIT `InlySICore` schema, `CapabilityRegistry`, `CoreStorage`, `InlySICore`, hooks, tests, `INTEGRATION.md`
- EDIT `InlyHub/Hub/InlySettingsView.swift`, `HubRootView.swift`
- EDIT call sites: `InlySyncCloud`, `AppleSignIn`, `InlyMaps`, `InlyCalmMap`, `MusicMic` (worldwide only), `LivePictureSignals` (WeatherKit), `AdminLink`, `InlySyncNode` (Admin copy; the Mac relay copy is unchanged because `InlyNetwork` is phone-side)
- EDIT `APP-REFRESH-PLAN.md` (A19, Settings › Privacy, risks)
- EDIT `PublicUpdateStore.swift` (review item `pub-network-ledger`, awaiting Face ID)
- EDIT `CHANGELOG-BIGPUSH/README.md`, `TESTING/QUEUE.md`

## Permissions and privacy

None new. The ledger never leaves this iPhone and is excluded from iCloud and device backups. It stores no payloads and no full URLs. Live alerts can be turned off; the list still records every request. Not syncable — this log does not travel to other devices.

## InlySICore

Wired. Feature `si.network-ledger`, kind `network.left`, domain `.device`. The ledger is its own file, not the event log, so a busy day of sync does not push conversation events out of the cap, and pausing learning does not pause transparency. `eraseAll()` clears it.

## Risks

- System frameworks (CloudKit, WeatherKit, ShazamKit, MapKit, Sign in with Apple, Network.framework) do not all pass through `URLSession`, so the traffic probe used in the rigorous test sees URLSession calls and the explicit `InlyNetwork` hooks cover the system paths. A new URLSession call that bypasses `InlyNetwork` will fail the audit. A new system-framework call site that forgets the hook would not.
- Nearby sync is logged as host `local` (the ledger must not store a raw address path). The Admin `InlySyncNode` is hooked; the Mac relay's byte-identical-when-possible copy is left alone so the relay package does not import phone UI.
- The iOS Simulator and this Mac's free space may not allow a live screenshot on the day this landed. Design stills live in `ui-shots/network-ledger/`. Use `-inlyOpen whatleft` and `-inlyNetworkDemo YES` when disk allows a simulator still.
- User copy never says "steady."

## How to test

1. Logic: `ios/Tools/NetworkLedgerEval/run.sh` and `InlySICore` tests (`testNetworkLedgerStoresHostPurposeBytesAndOptInButNeverAPayload`, `testNetworkLedgerPersistsAcrossLaunchesAndEraseAllClearsIt`, `testNetworkLiveBarDeterminateIndeterminateReduceMotionAndEaseOut`).
2. Settings: empty state reads "Nothing has left your phone." Live connection alerts is on by default and can be turned off.
3. DEBUG: `-inlyOpen whatleft -inlyNetworkDemo YES` shows the list, the pill, and the red bar (determinate on "Syncing to iCloud", indeterminate on "Checking the weather"). Tap the pill to open the list. `-inlyNetworkDemoFinish` eases the bar out and fades the pill. With Reduce Motion, the bar is still and the pill does not slide.
4. Queued for the next full 90-minute rigorous run as `Item_pub_network_ledger` (file waiting in `TESTING/queued/`, to be moved into `RigorousUITests` when the current run finishes): compare probed traffic with the ledger and fail any request that is not logged; the pill and the red bar appear for every logged in-flight request; empty state copy; live alerts switch; Reduce Motion still bar; no payload in the ledger; no use of the word "steady" in user copy.

## Debug

`-inlyOpen whatleft` or `-inlyOpen network` (DEBUG). `-inlyNetworkDemo YES`. `-inlyNetworkAudit YES` turns on the URLSession probe. Not for the public build.
