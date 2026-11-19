# pub-sync-web — Inly on the web, from your Mac

**State:** awaiting-confirm · Admin preview only · public build 271054 unchanged · **Not installed** (relay not replaced yet; nothing on the iPhone).
**Asked for:** t545u/t546u, and t547u: "the web version will be the pre build for android".

## What changed and why

The Inly relay on Ry's Mac now also serves a small web app and acts as a sync peer and gateway for browsers. It's a sync device like the iPhone: pairs once, keeps its own copy of the state, continues Inly SI chats, Bloodbook and Goals where another device left off. Mobile-first and installable (PWA) so it doubles as the Android starting point. **No public hosting, domains or cloud deploys.**

## User-visible behavior

* URLs (no secrets in them): `http://localhost:8737` on the Mac; `https://<Mac LocalHostName>.local:8738` from a phone/tablet on the same Wi-Fi (self-signed certificate made on the Mac; its fingerprint is printed by `inlyadmin-relay sync-status`).
* **Pair this browser:** type the 6-digit code from Inly Admin › Devices › Pair a browser (or `inlyadmin-relay web-pair` in Terminal), or scan the QR code there; the link carries the code after `#`, which browsers never send to a server. "Paired with <Mac> · XXXX-XXXX".
* Header: Inly mark (thin red glow when connected, flat when not), "You're on Chrome on Mac", and the other devices with the screen they're on.
* **Home:** "Continue from <device>" card, Inly SI (last chat), Bloodbook (stay point), Goals, Your devices.
* **Inly SI:** chat list, open a chat, type a message: it shows as yours at once, "Inly SI answers on <iPhone>, on-device." The iPhone answers with Inly SI and the reply appears. A new chat follows into the chat the iPhone created.
* **Bloodbook / RR:** your stay point and "Continue on <iPhone>" (hand-off).
* **Goals:** the overnight goals from the Mac with each step's state and hold reasons; "On <iPhone>" hand-off.
* Follows like the iPhone: jumps on open/return if another device is newer (30 min), otherwise a "Follow" banner. Never redraws while you're typing.
* Offline: shows what it last saw, "Your Mac isn't reachable…", reconnects every few seconds.
* Bottom tabs; Reduce Motion respected; installable from the browser menu.

## Files touched

New:
* `Tools/InlyAdminRelay/Web/` — `index.html`, `app.css`, `manifest.webmanifest`, `sw.js` (offline shell, never touches `/sync`), `icon.svg`, `icon-192.png`, `icon-512.png`, `js/app.js`, `js/ui.js`, `js/protocol.js`, `js/crypto.js` (WebCrypto only), `js/replica.js` (IndexedDB).
* `Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/WebGateway.swift` — loopback HTTP on 8737, LAN HTTPS on 8738, static files (allow-listed types, no traversal), WebSocket `/sync` (binary frames only), Host/Origin checks against DNS rebinding, strict CSP, self-signed certificate.
* `Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/WebDemo.swift` — `inlyadmin-relay web-demo --port 47270`, an in-memory demo Mac + demo iPhone for screenshots and tests (no persistence, no Bonjour).
* `Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/SyncHost.swift` — browser pairing window on `webpair-open` from a paired native device only; answers with the code and the local web address.
Edited:
* `Tools/InlyAdminRelay/Sources/InlyAdminRelay/main.swift` — `serve` flags `--web-port`, `--no-web`, `--no-lan-web`, `--web-root`; commands `web-pair`, `web-demo`, `sync-status`.
* `Tools/InlyAdminRelay/install.sh` — copies `Web/` to `~/Library/Application Support/InlyAdminRelay/web` (pending, with the relay install).
* `InlyAdmin/InlyAdmin/Sync/InlySyncDevicesView.swift` — "Pair a browser", code + QR (local addresses only).

## Permissions and privacy

* macOS may ask once to allow incoming connections for `inlyadmin-relay` (port 8738, LAN). 8737 is loopback only.
* Browser data: the pairing key and state copy in that browser's IndexedDB (origin-scoped). Clearing site data unpairs it.
* Nothing is sent to any server; the browser talks only to the Mac.

## Risks

* Self-signed certificate: phones show a warning the first time; check the fingerprint matches `sync-status`.
* A browser profile holds a pairing key; forget it from Devices if a shared computer was used.
* Safari's CSP handling of `connect-src 'self'` for WebSockets should be checked on iOS Safari after the push.

## How to test

1. `swift test --filter SyncNetworkTests` (web pairing + sealed state, Host-header rebinding, traversal).
2. `inlyadmin-relay web-demo --port 47270`, open `http://localhost:47270/#pair=<code from /tmp/inly-web-demo-code>`. Screenshots in `ui-shots/sync/` were taken this way, in Chrome, against the real Swift gateway: pair → Home → Inly SI list → chat → send → demo reply → Bloodbook → Goals.
3. After the relay install: `inlyadmin-relay sync-status`, then Devices › Pair a browser on the iPhone, scan the QR code with another phone on the Wi-Fi.

## Public hosting (plan only, not done)

Would need: a domain and TLS certificate; a hosted relay that only forwards sealed frames (it would never hold pairing keys, so it can't read state); accounts or device-bound pairing to find your own devices; rate limits and abuse protection; an updated privacy policy and App Store disclosures ("data linked to you" for the relay's metadata); uptime/monitoring and costs. The protocol already end-to-end encrypts every frame, so a relay could be added without changing the state model.

## Android path

1. Install this web app on Android from `https://<Mac>.local:8738` (Chrome › Install app). Works now.
2. Wrap `Web/` in an Android WebView/TWA app (assets served via `WebViewAssetLoader`) with only the socket URL changed.
3. Native Kotlin client following `Shared/sync-protocol/INLY-SYNC-PROTOCOL.md` (NsdManager, Tink/Conscrypt for X25519, HKDF, AES-GCM, TLS-PSK); an on-device model there would answer `si.ask.*` like the iPhone.
