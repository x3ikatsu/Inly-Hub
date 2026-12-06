# pub-sync-nearby — Your devices act as one

**State:** awaiting-confirm (Admin preview only; public build 271054 unchanged) · **Not installed on any device** (one big push).
**Asked for:** Ry, t545u/t546u ("if you have Inly on two devices they act as one; but a lot more intuitive", "All").

## What changed and why

Inly now keeps a small shared copy of app state on each of Ry's paired devices and keeps those copies in step over his own Wi-Fi, so starting something on one device means it is already open at the same point on another. There is no server. The protocol is versioned and written down (`Shared/sync-protocol/`) so the web app and a future Android app speak exactly the same thing.

* **State model:** fields (`nav.focus`, `si.chat.*`, `si.msg.*`, `si.ask.*`, `bb.stay`, `goals.*`, `device.*`), last writer wins per field, ordered by a hybrid logical clock (milliseconds, tie counter, device id). A version vector means a reconnecting device only receives what it missed. Deletes are tombstones.
* **Pairing (one time):** the Mac is already paired through Inly Admin, so its sync key is derived from that pairing; nothing to do. Any other device pairs with a 6-digit code, X25519 key agreement, and a digit-by-digit commit/reveal (one 1-in-10 guess per digit, caught at the first wrong digit). Both screens show the same check code (`XXXX-XXXX`).
* **Transport:** Bonjour `_inlysync._tcp` on the local network only, same subnet rules as the Inly Admin relay (including 100.64/10 home Wi-Fi). TCP wrapped in TLS 1.2 with a pre-shared key derived from the pairing key, then a second sealed layer (fresh X25519 per session, AES-256-GCM per direction, strict sequence numbers, 120 s clock window, replay cache). A device that isn't paired fails the TLS handshake before any app byte is read.
* **Inly SI stays on-device.** Sync carries state, not model calls. A message typed where Inly SI doesn't run (the web) becomes `si.ask.<id>` and the iPhone answers it on-device while Inly is open.

## User-visible behavior (Inly Admin)

* **Device chip** under the Admin chip on Home: a red dot and this device's name, plus "· N nearby" when others are online. Tap it for **Devices**. VoiceOver: "You're on <name>. N other devices nearby. Devices".
* **Pick up where you were:** opening Inly within 30 minutes of using another device jumps to where that device is (Inly SI chat, Bloodbook, RR, LUV, Goals, Settings or Home) and shows "Picked up from <device>" for about 2.6 s.
* **While you're using it, it only offers:** "<device> is in <screen> · Follow ×" banner at the top. Nothing moves until you tap Follow.
* **Hand-off:** another device can say "open this on Ry's iPhone"; it opens at once with "Opened from <device>".
* **Chats:** your 30 most recent Inly SI chats (last 80 messages each) are shared. Chats from another iPhone/iPad are added to History. Remote changes never delete local chats.
* **Bloodbook stay point:** choosing Stay shares the exact frame. Another iPhone writes it only while Bloodbook is closed, after backing up its own to `Application Support/InlySync/backups/`.
* **Devices sheet:** You're on; Your devices (online + screen, or away; swipe to Forget); Pair a device (Show a pairing code / Type a code); Inly on the web (see pub-sync-web); switches **Nearby** (on by default) and **iCloud** (Admin sync, on by default; sealed on the iPhone with ChaChaPoly, with or without Advanced Data Protection). The public Hub backup is separate and is off until the person turns it on.
* Copy never uses the reserved word.

## Files touched

New, Admin-only (not in the public target):
* `InlyAdmin/InlyAdmin/Sync/InlySyncCore.swift` — spec constants, state model, crypto, handshakes, network policy (byte-identical copy of the relay file; a relay test enforces it).
* `InlyAdmin/InlyAdmin/Sync/InlySyncNode.swift` — listener/browser, sessions, pairing window, delta fan-out, presence (byte-identical copy).
* `InlyAdmin/InlyAdmin/Sync/InlySyncService.swift` — this iPhone's node, Keychain peers and device id, state file, backups.
* `InlyAdmin/InlyAdmin/Sync/InlySyncBridge.swift` — connects screens to state: focus, follow/banner/hand-off, chats, asks, Bloodbook stay, device chip.
* `InlyAdmin/InlyAdmin/Sync/InlySyncDevicesView.swift` — Devices sheet.
* `Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/{InlySyncCore,InlySyncNode,SyncHost}.swift` — the Mac as a sync peer.
* `Tools/InlyAdminRelay/Tests/InlyAdminRelayTests/SyncTests.swift` — 15 tests.
* `Shared/sync-protocol/INLY-SYNC-PROTOCOL.md`, `inly-sync-state.v1.schema.json`, `inly-sync-messages.v1.schema.json` (docs, not compiled).

Edited:
* `InlyHub/Hub/HubRootView.swift` — one `.modifier(InlySyncBridge(...))` line inside the existing `#if INLY_ADMIN` block (compiled out of the public app).
* `InlyAdmin/InlyAdmin.xcodeproj/project.pbxproj` — the Admin Info.plist build-phase script also adds `_inlysync._tcp` to `NSBonjourServices` (public Info.plist untouched).
* `Tools/InlyAdminRelay/Sources/InlyAdminRelay/main.swift` — `serve` starts the sync host (`--no-sync`, `--sync-port`); new `sync-status`.
* `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` — this review item.

Safety copies: `ios/.safety-sync-2026-11-17/` (original relay sources and binary, HubRootView, pbxproj, PublicUpdateStore, per-round copies).

## Permissions and privacy

* **Local Network** (existing prompt, already used by Inly Admin's Mac link). New Bonjour type `_inlysync._tcp` in the Admin Info.plist only.
* Pairing keys and the device id: Keychain, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, not synchronizable (never iCloud Keychain).
* State copy: `Application Support/InlySync/state.json`, complete-until-first-unlock file protection, excluded from backup.
* What leaves the iPhone, and only to paired devices on the same network: where you are in the app, chat titles and text (30 chats × 80 messages), the Bloodbook stay frame, device name. Never health data, photos, audio, memories or model calls.
* See `SYNC-PRIVACY-POLICY-DIFF.txt`.

## Risks

* Following can surprise: limited to 30 minutes and to opening/returning; while active it only offers a banner.
* Two iPhones answering the same web message: only the lowest-id iPhone online answers.
* Chat text is now on more devices (all Ry's, all paired). Forget a device in Devices to stop it; its keys are erased on this side.
* Bloodbook stay file is replaced from another iPhone (backed up first, and never while Bloodbook is open).
* Not tested on two physical devices yet (no installs until the big push). The protocol was tested end to end between processes on the Mac and in Chrome.

## How to test

1. `cd ios/Tools/InlyAdminRelay && swift test --filter Sync` (15 tests: LWW convergence and ties, tombstones, invalid keys/oversize, right/wrong code, session replay, unpaired refused, admin-derived key, pair-then-sync over TLS-PSK with a stranger refused, web gateway pairing, DNS-rebinding, path traversal, file parity).
2. After the big push: open Inly Admin on the iPhone with the relay running. The chip shows your iPhone's name; Devices lists the Mac as online.
3. Open an Inly SI chat on the iPhone, lock it, open the web app on the Mac: Home shows "Continue from <iPhone>". Navigate on the web; reopen the iPhone: "Picked up from Chrome on Mac".
4. While using the iPhone, change screens on the web: the banner appears; Follow works; × dismisses.
5. Turn Nearby off: the chip stays, Devices shows nothing online, the Mac log shows the session closed.
