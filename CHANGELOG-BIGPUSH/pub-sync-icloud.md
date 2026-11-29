# pub-sync-icloud — iCloud for your devices (Admin sync, on by default)

Public Hub backup is a different feature, in `iCloud.com.inly.hub`. That backup is off by default and opt-in. Nothing is uploaded until the person turns it on. The "on by default" lines in this file are Admin device sync only (`iCloud.com.inly.hub.admin`), not the public backup.

**State:** awaiting-confirm (signed device build verified 10:10 PM ET Nov 17) · Admin preview only · public build 271054 unchanged · **Not installed** (one big push).

## What changed and why

A second transport for the same sync state, for when devices aren't on the same Wi-Fi. It uses Ry's **private** CloudKit database: zone `InlySync`, record type `SyncEntry`, record name = keyed hash of the field key (v2, 18 Nov 2026), with the whole entry sealed on the iPhone with ChaChaPoly under a 256-bit sync key kept in the Keychain and shared only between the user's own devices through iCloud Keychain, and that sealed box stored in `encryptedValues`. Apple stores ciphertext only, with or without Advanced Data Protection. Merging follows the same last-writer-wins rule as Nearby, so iCloud and Nearby can both be on without conflicts. **On by default** (Ry, 18 Nov 2026: "iCloud sync is never optional, it's always on by default").

## User-visible behavior

* Devices › How devices connect › **iCloud** switch, **on** on a fresh install, footer "iCloud is on by default…". Turning it off is kept. Nothing is sent until the iPhone is signed in to iCloud. (Until 18 Nov 2026 the switch was off on a fresh install with the footer "iCloud is off unless you turn it on".) (Before the container existed it was disabled with "iCloud sync isn't in this build yet.")
* With the flag and container: turning it on uploads the current state, then fetches changes every 60 s while Inly is open and pushes local changes 3 s after they happen. Turning it off stops all iCloud traffic. Nothing goes to Inly or anyone else.

## Files touched

* New: `InlyAdmin/InlyAdmin/Sync/InlySyncCloud.swift` (all CloudKit code behind `#if INLY_SYNC_ICLOUD`; without it, a no-op).
* `InlyAdmin/InlyAdmin/Sync/InlySyncService.swift` (iCloud switch, hands changes to InlySyncCloud), `InlySyncDevicesView.swift` (switch and copy).
* `InlyHub/PrivacyInfo.xcprivacy` — XML comment only (no manifest keys changed).
* `SYNC-PRIVACY-POLICY-DIFF.txt`.

## What Ry must do to turn it on

1. In the Apple Developer portal (paid membership), Identifiers › `com.inly.hub.admin` › enable **iCloud** (CloudKit) and create the container **`iCloud.com.inly.hub.admin`**.
2. In Xcode, InlyAdmin target › Signing & Capabilities › **+ iCloud** › tick CloudKit › select `iCloud.com.inly.hub.admin`. This adds the entitlements file.
3. InlyAdmin target › Build Settings › Active Compilation Conditions (Debug and Release): add **`INLY_SYNC_ICLOUD`**.
4. Build Inly Admin. In CloudKit Console, the `SyncEntry` record type is created on first save in Development; deploy the schema to Production before a TestFlight/Release build.
5. The sync is already sealed on the iPhone. Advanced Data Protection is Apple's separate account setting. It is not what makes these records end-to-end encrypted, and it is not required.

## Permissions and privacy

* No new iOS permission prompt. iCloud account required. Data: the same fields as Nearby (where you are in the app, chat titles and text, Bloodbook stay frame, Goals snapshot, device names) in Ry's private database only.
* Disclosure text is in `SYNC-PRIVACY-POLICY-DIFF.txt` (iCloud section). For the public app this would be a new "data synced to the user's own iCloud" disclosure; nothing is collected by Inly.

## Risks

* Not exercised against CloudKit yet (no container). Typechecked with and without `INLY_SYNC_ICLOUD` in the full Admin module.
* Fetch is polling (60 s) rather than push subscriptions; fine for v1, a `CKDatabaseSubscription` is the follow-up.
* The sync key is in iCloud Keychain. Apple stores ciphertext in `encryptedValues`, with or without Advanced Data Protection.

## How to test

1. Today: Devices shows the iCloud switch disabled with the "isn't in this build yet" footer.
2. After the steps above: on two iPhones with Nearby off and iCloud on, open a chat on one; within about a minute the other's Home follows on return. CloudKit Console shows encrypted `SyncEntry` records only in the private database.

## Update — 8:01 PM ET, Nov 17 2026: enabled on the Admin target (paid team)

**What was enabled (Inly Admin target only, `com.inly.hub.admin`; the public InlyHub project and `InlyHub/InlyHub.entitlements` are untouched):**

* New `InlyAdmin/InlyAdmin/InlyAdmin.entitlements`: the public app's two entitlements (HealthKit, Sign in with Apple) plus `com.apple.developer.icloud-services = [CloudKit]`, `com.apple.developer.icloud-container-identifiers = [iCloud.com.inly.hub.admin]` and `com.apple.developer.weatherkit = true` (pub-inlysi-live-picture / pub-her-living-worlds). No `aps-environment`: v1 polls every 60 s and uses no CloudKit subscriptions; add it together with the `CKDatabaseSubscription` follow-up.
* `InlyAdmin.xcodeproj` › InlyAdmin target, Debug and Release: `CODE_SIGN_ENTITLEMENTS` changed from `../InlyHub/InlyHub.entitlements` to `InlyAdmin/InlyAdmin.entitlements` (so the Admin capabilities never leak into the public app), and `INLY_SYNC_ICLOUD` added to Active Compilation Conditions. The widget extension is unchanged.
* Safety copy of every file touched: `ios/.safety-icloud-weatherkit-20261117-200119/`.
* The switch defaults to on: `icloudOn` is true when `inlySync.icloud` has never been set (`InlySyncService`). Turning it off stops new uploads. An earlier note in this file said the switch was off by default. That was the 17 Nov state, before Ry set the default to on.

**Team:** `PSX3PDT778` ("Rylan Smith"). Xcode's cached preference still labels it "Personal Team", but the profiles it issues now last one year and include Sign in with Apple, WeatherKit and iCloud, which a free team can't get, so it is the paid team.

**Signing result (device build, `generic/platform=iOS`, `ARCHS=arm64`, `-allowProvisioningUpdates`, own DerivedData `/tmp/inly-icloud-dd`, not installed): failed at provisioning, before any compile.**

```
error: Provisioning profile "iOS Team Provisioning Profile: com.inly.hub.admin" doesn't match the entitlements file's value for the com.apple.developer.icloud-container-identifiers entitlement. (in target 'InlyAdmin' from project 'InlyAdmin')
```

Xcode did refresh the App ID's profile (created 8:02 PM ET): it already has iCloud (`icloud-services = *`) and **WeatherKit = true**, but its iCloud container list is empty. `xcodebuild` can't create containers, so the container has to be created in the portal. Until then, **any device build of Inly Admin fails** with the error above (simulator builds are fine). To back out instead, restore `project.pbxproj` from the safety folder.

**Remaining manual steps (Ry, developer.apple.com › Certificates, Identifiers & Profiles):**

1. Identifiers › filter **iCloud Containers** › **+** › iCloud Containers › Description `Inly Admin`, Identifier **`iCloud.com.inly.hub.admin`** › Continue › Register.
2. Identifiers › App IDs › **`com.inly.hub.admin`** › iCloud should already be ticked; choose **Include CloudKit support** if asked, click **Edit / Configure** next to iCloud, tick `iCloud.com.inly.hub.admin`, Continue › **Save**.
3. Tell Grok Bot; the same `-allowProvisioningUpdates` device build is re-run (no install) and the profile is checked for the container.
4. **Before any TestFlight or release build:** in CloudKit Console (icloud.developer.apple.com) › `iCloud.com.inly.hub.admin`, after the first Development save has created `SyncEntry` in zone `InlySync`, **Deploy Schema Changes to Production**. Release builds use the Production environment and will fail to save without it.

**State in PublicUpdateStore:** still `held` (it moves to `awaiting-confirm` only when the device build signs with the entitlement). Hold reason updated to the portal step.

**Test note:** the rigorous runner builds with `CODE_SIGNING_ALLOWED=NO`, so the simulator app has no iCloud entitlement; turning the iCloud switch on there makes `CKContainer(identifier:)` raise. Simulator runs check only that the switch is enabled. It is on by default on a fresh install. Do not flip it in that unsigned simulator build. The on/off round trip is a device check once the container exists.

## Retry — 8:13 PM ET, Nov 17 2026

Ry reported registering the container. The same device build (generic iOS, arm64, `-allowProvisioningUpdates`, own DerivedData, not installed, DerivedData deleted after) refreshed the profile again (`iOS Team Provisioning Profile: com.inly.hub.admin`, team `PSX3PDT778`, created 8:13:34 PM ET). It still has `icloud-services = *` and WeatherKit, but **`icloud-container-identifiers` is still empty**, so the build failed at provisioning with the same error:

```
error: Provisioning profile "iOS Team Provisioning Profile: com.inly.hub.admin" doesn't match the entitlements file's value for the com.apple.developer.icloud-container-identifiers entitlement. (in target 'InlyAdmin' from project 'InlyAdmin')
```

Xcode on this Mac sees only one team (`PSX3PDT778`), so a container registered on that account is on that team. The container is not yet **assigned** to the App ID `com.inly.hub.admin`, because the Configure dialog showed "No iCloud Container Assignments are available." State stays `held`. Next: check that Identifiers › iCloud Containers lists `iCloud.com.inly.hub.admin` exactly, reload the App ID page, Configure, tick it, Continue, then **Save**, and re-run the build.

## Provisioned — 8:18 PM ET, Nov 17 2026

After Ry attached the container in the portal, the same device build (generic iOS, arm64, `-allowProvisioningUpdates`, team `PSX3PDT778`, own DerivedData, not installed) fetched a new profile, `iOS Team Provisioning Profile: com.inly.hub.admin`, created 8:18 PM ET. Its entitlements now include:

* `com.apple.developer.icloud-container-identifiers = [iCloud.com.inly.hub.admin]`
* `com.apple.developer.icloud-services = *`
* `com.apple.developer.weatherkit = true`

The provisioning error is gone: the build passed the provisioning and entitlement check and started compiling both targets. **The build did not finish.** A watchdog stopped it (`BUILD INTERRUPTED`, exit 143) when free disk on the Mac fell below 4 GB while the rigorous test runner was also writing. Its DerivedData was deleted. No app was produced or code-signed yet, so the state stays `held`. Next: re-run the same build when the Mac has about 6 GB free, for example after the current test run finishes. If it succeeds, check `embedded.mobileprovision` and `codesign -d --entitlements`, then set `awaiting-confirm`.

## Signed-build attempt — 10:00 PM ET, Nov 17 2026

With about 10 GB free after Ry approved clearing DeviceSupport, ran the same Admin Debug device build (`generic/platform=iOS`, `ARCHS=arm64`, team `PSX3PDT778`, `-allowProvisioningUpdates`, own DerivedData). No install. Provisioning passed; the partial `InlyAdmin.app/embedded.mobileprovision` lists container `[iCloud.com.inly.hub.admin]`, `icloud-services = *`, and `weatherkit = true`. The generated signing input `InlyAdmin.app.xcent` contains container `[iCloud.com.inly.hub.admin]`, services `[CloudKit]`, and WeatherKit `true`.

**Build failed (exit 65) on unrelated new feature compile errors**; it never reached app code signing. `codesign -dv` on the partial bundle returns `bundle format unrecognized, invalid, or unsuitable` (no executable yet). This is not a completed app or a verified signature. State stays **held**, not awaiting-confirm. No signing workaround or suppression of compiler checks was applied.

Unique compiler blockers:
* `WorkFocusFilterIntent.swift:9–10`: static `title` and `description` are not concurrency-safe; the description initializer references a main-actor-isolated default value.
* `WorkFocusStore.swift:150`: `type 'NSNotification.Name?' has no member 'INFocusStatusDidChange'`.
* `InlyDoctorStore.swift:131–132`: actor-isolated `loadMs` / `loadError` cannot be referenced from the main actor.
* `InlySyncNode.swift:524,629` and `MusicMic.swift:35,45`: synchronous nonisolated code calls main-actor-isolated network `begin` / `end`.
* `InlyNetwork.swift:147–152`: URLProtocol initializer / `canInit` / `canonicalRequest` overrides are main-actor-isolated, unlike the nonisolated superclass declarations.

Full compiler log: `/tmp/inly-icloud-device-build4.log`. There are 14 unique source diagnostics, repeated across compiler jobs. Fix those in their owning features, rerun this signed build, then verify the actual code signature and move to awaiting-confirm. The Production CloudKit schema deployment step still applies before TestFlight/release. Deleted this attempt's DerivedData after collecting the results; no relay restart and no changes to the public app.

## Signed device build verified — 10:10 PM ET, Nov 17 2026

The compile errors from the 10:00 PM attempt were fixed (Work Focus intent metadata and Focus refresh, Inly Doctor engine reads, the network ledger's thread safety, the Weekly check-in Live Activity update, the adaptive-red fade timer). Both apps build for the simulator. Then:

`xcodebuild -project InlyAdmin.xcodeproj -scheme InlyAdmin -configuration Debug -destination generic/platform=iOS -derivedDataPath /tmp/inly-icloud-dd -allowProvisioningUpdates DEVELOPMENT_TEAM=PSX3PDT778 ARCHS=arm64 build` → **BUILD SUCCEEDED**. Nothing was installed.

`codesign -d --entitlements` on InlyAdmin.app shows:
* `com.apple.developer.icloud-container-identifiers` = `iCloud.com.inly.hub.admin`
* `com.apple.developer.icloud-services` = `CloudKit`
* `com.apple.developer.weatherkit` = true
* application-identifier `PSX3PDT778.com.inly.hub.admin`, team `PSX3PDT778`

The embedded profile lists the same container (Development and Production environments) and expires Nov 17, 2027 at 8:18 PM ET. The build's DerivedData was deleted afterwards.

**State in PublicUpdateStore:** `awaiting-confirm` (hold reason cleared). Still to do before anyone else gets it: an on-device switch on/off round trip with `SyncEntry` records only in the private database, and deploying the CloudKit schema to Production before any TestFlight build.


## 18 Nov 2026 evening — on by default, end-to-end sealed

* `InlySyncService.icloudOn` reads `UserDefaults.object(inlySync.icloud) as? Bool ?? true`: unset means **on**; an explicit off from the switch is kept. `init` now starts the iCloud copy (didSet doesn't run in init, so before this a stored "on" never started at launch).
* `InlySyncCloud`: waits for `CKContainer.accountStatus() == .available` (checked every 60 s) before any upload, so a signed-out iPhone or the simulator sends nothing. Records are v2: name `e2-<HMAC>`, `encryptedValues["box"]` = ChaChaPoly box bound to the record name, `kid`, `fmt = 2`. v1 records are still read once and rewritten as v2.
* `InlySyncCloudKey`: created only when the Keychain answers `errSecItemNotFound`; add-only (never delete-then-add); re-read after add so a key synced in from another device wins. Any other Keychain error skips this round; plaintext never uploads.
* Known limits: two devices that create keys before iCloud Keychain has synced can't read each other's records until the keys converge (records sealed with the other key are skipped, not deleted). The Recovery Key backup of the sync key is in the encryption plan (post-big-push), not built. Cloud entries are only merged while Nearby's node is running (pre-existing).
* Safety copies: `~/Downloads/inly-safety-fixes-20261118/evening/icloud-security/`.
