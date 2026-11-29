# Inly Admin — private build

**Ownership:** Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry). © 2026 Rylan O'Neal Smith. All rights reserved.

Ry's private copy of the Inly iOS app. **Not for the App Store, TestFlight or any public download.** It installs side by side with the public Inly app.

## It mirrors the public app (since 16 Nov 2026, admin build 9)

Inly Admin is no longer a frozen copy. The `InlyAdmin` target compiles the **public app's own sources** straight from
`../InlyHub` (all of `InlyHub/Hub`, `InlyHubApp.swift`, its assets and shaders), `../Shared` and `../InlyHubWidgets`,
using Xcode folder references. Every change to the public app lands in Inly Admin on its next build, with nothing to copy.

Admin-only, in this folder (never compiled into the public InlyHub target):

| What | Where |
|---|---|
| Inly SI · Admin (change requests, pairing, encrypted link to the Mac) | `InlyAdmin/AdminPipeline/` |
| The SI · Admin chip on the home feed, `#error` guard if built without `INLY_ADMIN` | `InlyAdmin/AdminHooks.swift` |
| Flipped app icon (`AdminAppIcon`) | `InlyAdmin/AdminAssets.xcassets` |
| Bundle ID `com.inly.hub.admin` (+ `com.inly.hub.admin.widgets`), display name "Inly Admin", own build number, `SKIP_INSTALL = YES`, `INLY_ADMIN` compile flag | `InlyAdmin.xcodeproj` |
| Own `Info.plist` (the public wording from before the Calm URL scheme, no `inly://`). Bonjour and background modes are added at build time; `ITSAppUsesNonExemptEncryption` stays `false` | `Info.plist` and the "Admin Info.plist additions" build phase |

Public permission lines are not shared with that file. When a usage description changes in `InlyHub/Info.plist`, copy it into `InlyAdmin/Info.plist` by hand.

The only hook in shared code is one `#if INLY_ADMIN` block in `InlyHub/Hub/HubRootView.swift`. The public target never
defines `INLY_ADMIN`, so the public app compiles exactly as before.

- Project: `InlyAdmin.xcodeproj`, targets `InlyAdmin` (app) and `InlyAdminWidgets` (the public Live Activity widget, admin bundle ID).
- Locked to the device owner with Face ID / device passcode, the same gate as the public app.
- Separate bundle ID, so its data, Keychain items and pairing key are separate from the public app's.

## Building

- Simulator: `xcodebuild -project InlyAdmin/InlyAdmin.xcodeproj -scheme InlyAdmin -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build`
- iPhone (free personal team, same as the public device build):
  `xcodebuild -project InlyAdmin/InlyAdmin.xcodeproj -scheme InlyAdmin -destination 'id=<devicectl UDID>' -allowProvisioningUpdates DEVELOPMENT_TEAM=PSX3PDT778 CODE_SIGN_ENTITLEMENTS=../InlyHub/InlyHub-DeviceTest.entitlements build`
  then `xcrun devicectl device install app --device <UDID> <path>/InlyAdmin.app`.
- Bump `CURRENT_PROJECT_VERSION` in `InlyAdmin.xcodeproj` for each install. (The relay's Approve bumps only the public project.)
