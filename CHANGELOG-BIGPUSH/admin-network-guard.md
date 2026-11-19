# admin-network-guard (Inly Admin only, NOT WIRED IN, needs Face ID with the admin push)

Written 18 Nov 2026, evening; updated with Ry's answers ~10:30 PM ET. Not built. Unit tests:
TESTING/unit/run-network-guard-tests.sh, 38/38 pass.

## Ry's answers
- Admin's iCloud sync goes **through the Mac**: the Mac relay uploads to CloudKit. Admin itself never calls CloudKit.
- Admin connects to **the Mac only**: no other iPhones or iPads, and Admin never listens for incoming connections.
- Weather, Maps, Shazam, Sign in with Apple, the geocoder and outbound links are **off in Admin**.
- There are no exceptions in the guard.

## What it does
`InlyAdmin/InlyAdmin/AdminPipeline/AdminNetworkGuard.swift`:
- Allowed: only the pinned Mac relay (`_inlyadmin._tcp` with the pinned name, or the pinned private or link-local host
  and port), over Wi-Fi or wired, and only "pending handshake" until `confirmHandshake` proves the pinned relay id and key.
- Denied: cellular, unknown paths, loopback (except the DEBUG simulator hook), public addresses, other LAN devices, the
  `_inlysync._tcp` nearby service, any URL, any outbound link, every Apple online service, and any listener (`checkListen`).
- Pairing a new Mac only works while the pairing screen is open.

## Wiring (with the Mac-side sync forwarding, plan 16.6)
- AdminLink.open/start: call check() and confirmHandshake(), and set `prohibitedInterfaceTypes = [.cellular]`.
- Admin's InlySyncNode: stop the listener, browser and peer connects; sync diffs move onto the AdminWire link.
- InlySyncCloud: removed from Admin; it moves to the Mac relay.
- LivePictureSignals weather, LivingWorlds geocoder, and the InlyHub Maps, Shazam, Sign in with Apple and openURL
  call sites: off in Admin behind an `INLY_ADMIN` compile flag.
