# Inly Sync protocol, version 1

Status: v1, implemented by Inly Admin (iPhone), the Mac relay (`inlyadmin-relay`) and the local web app.
Owner: Rylan O'Neal Smith (Ry). This document is the contract an Android client (Kotlin, or the web app in a
WebView) implements. Machine-readable shapes: `inly-sync-state.v1.schema.json` and `inly-sync-messages.v1.schema.json`.

Reference code (keep in step with this file):

| Part | Swift | Web |
|---|---|---|
| State, crypto, handshakes | `InlySyncCore.swift` (byte-identical in `Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/` and `InlyAdmin/InlyAdmin/Sync/`) | `Web/js/replica.js`, `Web/js/crypto.js` |
| Node (sessions, discovery, fan-out) | `InlySyncNode.swift` | `Web/js/protocol.js`, `Web/js/app.js` |
| Mac host and web gateway | `SyncHost.swift`, `WebGateway.swift` | n/a |

## 1. What moves and what never moves

* Moves: small app-state fields. Where you are (`nav.*`), Inly SI chats and messages (`si.*`), the Bloodbook stay
  point and RR position (`bb.*`, `rr.*`), the Goals snapshot and review (`goals.*`), and device names (`device.*`).
* Never moves: model calls, model weights, prompts sent to a model, health data, photos, audio. Inly SI always runs
  on the device in your hand. A device without Inly SI (the web app) writes an `si.ask.*` field and a device with
  Inly SI answers it on-device.
* Who it moves to: only devices paired with a one-time 6-digit code, or the Mac through the existing Inly Admin
  pairing. Nothing is sent to any server. There is no cloud relay in v1. (Optional iCloud is a separate, opt-in
  transport using the same state model; see section 9.)

## 2. State model

The state is a map of **fields**. Each field is one `SyncEntry`:

```json
{ "k": "nav.focus", "v": "{\"screen\":\"si\",...}", "s": { "ms": 1763424000000, "c": 0, "d": "iphone-…" }, "q": 42 }
```

* `k` key. 1–160 bytes, `[A-Za-z0-9._:-]`, and starts with one of `nav.` `si.` `bb.` `rr.` `goals.` `device.`.
  Anything else is dropped on send and on receive.
* `v` the value as **JSON text** (a string that holds JSON). At most 512 KiB of UTF-8. Absent or `null` means
  deleted (a tombstone; keep it so the delete syncs).
* `s` hybrid logical clock stamp: wall-clock milliseconds `ms`, tie counter `c`, writing device id `d`.
* `q` the writing device's own change counter (1, 2, 3…), used for the version vector.

Ordering: `a < b` when `a.ms < b.ms`, else `a.c < b.c`, else `a.d < b.d` (byte-wise string compare).

**Local write** `set(k, v)`: drop if the key is invalid, the value is too big, or nothing changes. Tick the clock
(`ms = now`, `c = 0` if now is later than the last stamp, else keep `ms` and `c + 1`), bump `seq`, store
`{k, v, s, q: seq}`, set `vector[me] = seq`, and send the entry to every connected peer.

**Merge** (for every incoming entry): skip invalid keys, oversize values, `q <= 0`, invalid `s.d`, and entries
written by this device. Set `vector[s.d] = max(vector[s.d], q)`. Observe the clock
(`m = max(now, last.ms, s.ms)`; `c` = `max(last.c, s.c)+1` when all equal, `last.c+1` or `s.c+1` when one matches, else
0). Replace the stored entry only if it is older than the incoming one (last writer wins per field). Entries that
replaced something are **applied** locally and **forwarded** to every other connected peer.

**Delta** for a peer that reports vector `P`: every stored entry with `q > P[s.d]` (missing means 0), sorted by
`s.d` then `q`. Send in chunks of at most 300 entries or 600 KB.

## 3. Devices and ids

Device ids are `[A-Za-z0-9_-]{1,80}`. New ids are `<kind>-<24 hex>` (12 random bytes). Kinds: `iphone`, `ipad`,
`mac`, `web`, `android`. The iPhone's sync id is its Inly Admin device id and the Mac's sync id is its relay id, so
their pairing already exists.

## 4. Transports

| Transport | Used by | Framing | Outer protection |
|---|---|---|---|
| TCP + TLS 1.2 PSK | iPhone, iPad, Mac, Android native | 4-byte big-endian length + body (max 2 MiB) | TLS_PSK_WITH_AES_128_GCM_SHA256 |
| WebSocket `/sync` | Web app, Android WebView | one binary WS message = one body | none on `http://localhost`, TLS on the LAN port |

Discovery: Bonjour/DNS-SD `_inlysync._tcp`, local domain. TXT: `v` (protocol version), `t` (6-byte tag that lets
paired peers recognise each other without revealing the id), `k` (kind), `n` (display name), and `p=1` only while
a pairing window is open. Android: `NsdManager`.

Network policy (same as the Inly Admin relay): accept and dial only peers on a directly attached subnet of an
active interface (including 100.64.0.0/10 home Wi-Fi), loopback, or IPv6 link-local. Everything else is refused
before any bytes are read.

TLS PSK: identity = the connecting device's id (UTF-8), key = `HKDF(K, salt "inlysync/tls-psk/v1", info "inlysync/pair/v1")`.
Pairing connections use identity `inlysync-pair` with key `SHA256(lp("inlysync/pair-psk/v1"))` (public: the pairing
itself is protected by the code exchange in section 5). A listener offers the PSKs of every paired native peer plus
the pairing PSK. A wrong key fails the TLS handshake (bad record MAC) and no app byte is read.

Web URLs (Mac only, nothing public):
* `http://localhost:8737` on the Mac itself (listener bound to loopback).
* `https://<Mac LocalHostName>.local:8738` from a phone or Android device on the same Wi-Fi. Self-signed
  certificate generated on the Mac; check the fingerprint shown in `inlyadmin-relay sync-status`.
* The gateway serves only files from the web folder, only these extensions, and rejects any `Host` or `Origin`
  header that is not this Mac (DNS-rebinding guard). Strict CSP (`default-src 'self'`).

## 5. Pairing (one time, 6-digit code)

Roles: **I** types the code (initiator), **A** shows it (acceptor). A shows a fresh random code for at most 5 minutes
and accepts one pairing per code. All handshake bodies are JSON objects (`SyncHS`); binary fields are base64.

Helpers (all strings are UTF-8 bytes; `lp(x)` = 4-byte big-endian length then `x`):
* `H(parts) = SHA256(lp(p1) || lp(p2) || …)`
* `MAC(key, parts) = HMAC-SHA256(key, lp(p1) || lp(p2) || …)`
* `HKDF(ikm, salt, info)` = HKDF-SHA256, 32 bytes.

```
I → A  {t:"pair1", v:1, id, name, kind, pk: X25519 public (32)}
A → I  {t:"pair2", v:1, id, name, kind, pk}
repeat for round r = 0…5 (digit d_r of the code):
  I → A  {t:"pc", round:r, value: MAC(nI_r, ["i", "r", d_r, pkI, pkA])}      nI_r = 16 random bytes
  A → I  {t:"pc", round:r, value: MAC(nA_r, ["a", "r", d_r, pkI, pkA])}
  I → A  {t:"pn", round:r, value: nI_r}     A checks I's commit; on mismatch: {t:"fail"} and the code is burnt
  A → I  {t:"pn", round:r, value: nA_r}     I checks A's commit
T = H(["inlysync/pair/v1", pkI, pkA, idI, idA])
K = HKDF(X25519(sk, pk'), salt = T || code, info = "inlysync/pair/v1")
I → A  {t:"pok", value: MAC(K, ["i-ok", T])}
A → I  {t:"pok", value: MAC(K, ["a-ok", T])}
```

Each round reveals one digit only after both sides committed, so an active attacker gets one 1-in-10 guess per digit
and is caught at the first wrong digit (overall 1 in 1,000,000 per code). Both sides store the peer record
`{id, name, kind, key: K, pairedAt, via: "code"}`. Fingerprint for display: first 4 bytes of
`H(["inlysync/fp", K])` as `XXXX-XXXX`; both screens show it.

Mac ↔ iPhone: `K = HKDF(adminKey, salt = H(["inlysync/from-admin/v1", phoneId, macId]), info "inlysync/pair/v1")`,
`via: "admin-pairing"`. No second code.

Browser pairing: any already paired native device sends `webpair-open` to the Mac inside its session; the Mac opens a
5-minute window and answers `webpair-code` with a code, which that device shows (with a link
`https://…/#pair=NNNNNN`; the fragment never reaches a server). The browser runs section 5 with the Mac as A.
`inlyadmin-relay web-pair` on the Mac does the same from Terminal.

## 6. Session

```
I → A  {t:"hello", v:1, id: idI, pk: ephemeral X25519 (32), nonce: nI (32 random), ts: unix seconds}
A      looks up idI (unknown → {t:"fail", reason}), rejects |now − ts| ≥ 120 s, rejects a replayed nI
T  = H(["inlysync/session/v1", idI, idA, epkI, epkA, nI, nA])
A → I  {t:"hello2", id: idA, pk: epkA, nonce: nA (32), value: MAC(K, ["a-ok", T])}
I      checks idA is the paired peer and the MAC
ikm = K || X25519(eph, eph')
k_i2a = HKDF(ikm, salt T, info "i2a"),  k_a2i = HKDF(ikm, salt T, info "a2i")
```

After `hello2` every body is a **sealed frame**: `seq` (8 bytes big-endian) || AES-256-GCM ciphertext || 16-byte
tag, with nonce = 4 zero bytes || seq and AAD = direction (`"i2a"` or `"a2i"`) || seq. `seq` starts at 0 in each
direction and must arrive exactly in order; anything else closes the session. I proves K implicitly: A can only open
I's first sealed frame if I derived the same keys.

If two sessions exist between the same pair, keep the one whose initiator has the lower id and close the other.

## 7. Sealed messages (`SyncMessage`, JSON)

| `t` | Fields | Meaning |
|---|---|---|
| `hello` | `device`, `vector`, `presence?` | First sealed message each way. The receiver answers with a delta for that vector. |
| `delta` | `entries` | Entries to merge. |
| `presence` | `presence: [{device, screen?, at}]` | Who is online and where. Never stored; expires after 70 s; resend every 25 s. |
| `bye` | `note?` | Clean close. |
| `webpair-open` | none | Native peer asks the Mac to open a browser pairing window. Ignored from web peers. |
| `webpair-code` | `code`, `note?` | The Mac's answer. |

Unknown `t` values are ignored (forward compatibility). Every message carries `v: 1`.

## 8. Field catalogue (values are JSON text; see the state schema)

| Key | Value | Written by | Read by |
|---|---|---|---|
| `device.<id>` | `{id, name, kind, app?}` | each device about itself | everyone ("You're on …", device list) |
| `nav.focus` | `{screen, tab?, her?, luv?, sheet?, chatOpen?, chat?, by, byName?, at}` | the device you're using, on every navigation | others: follow on open/return within 30 min, banner while active |
| `nav.handoff` | `{screen, chat?, goal?, to, by, byName?, at}` | any device | only device `to`, applied at once, then ignored |
| `si.chat.<chatId>` | `{id, title, startedAt, lastAt}` | devices with Inly SI | everyone |
| `si.msg.<messageId>` | `{id, chat, role: "me"|"inly", text, at, notice?}` | devices with Inly SI | everyone |
| `si.ask.<uuid>` | `{id, chat?, text, by, byName?, at, state: "pending"|"answered"|"declined", answeredBy?}` | web/Android without Inly SI (pending); answering device (answered, sets `chat` to where it landed) | everyone |
| `bb.stay` | `{by, savedAt, depth?, data: base64 of the Bloodbook stay plist}` | iPhone when you choose Stay | iPhones restore it when Bloodbook is closed (old one backed up first) |
| `rr.stay` | same shape for RR | iPhone | iPhones |
| `goals.snapshot` | `{goals: [Goal], lastRun?}` | the Mac (from the overnight store, every 60 s) | everyone |
| `goals.review` | `{open, goal?, by, at}` | whoever is reviewing | others (follow) |

Screens for `nav.focus.screen`: `home`, `si`, `bloodbook`, `rr`, `goals`, `settings`, `other`.
Deleting a chat writes tombstones for `si.chat.<id>` and its messages; receivers back up before deleting.

## 9. iCloud (Admin, on by default)

Admin device sync is on by default. The public Hub backup is separate, in `iCloud.com.inly.hub`, and is off until the person turns it on. Nothing is uploaded before that choice.

Same entries, stored as CloudKit records in the user's **private** database, zone `InlySync`, record type
`SyncEntry`. The record name is a keyed hash of the field key. The whole entry is sealed on the iPhone with
ChaCha20-Poly1305 under a 256-bit key kept in the Keychain and shared only between that person's own devices
through iCloud Keychain. The sealed box is what CloudKit stores in `encryptedValues`. Apple stores ciphertext
only, with or without Advanced Data Protection. There is no Recovery Key yet. The merge rule is the same as
section 2. This is the Admin container. The public Hub does not use it.

The compile flag `INLY_SYNC_ICLOUD` exists because the CloudKit container needs a paid developer account. When
the flag is on, the Devices switch defaults to on. Turning it off stops new uploads.

## 10. Versioning

`v` is 1. Additive changes (new optional fields, new keys inside the existing namespaces, new message types) keep
v1; receivers ignore what they don't know. A change to crypto, framing or merge rules is v2 and must keep accepting
v1 until every paired device is updated.

## 11. Android path

1. **Fastest:** install the local web app as a PWA from `https://<Mac>.local:8738` (Chrome on Android → Install).
   It already pairs, syncs and continues chats, Bloodbook and Goals. Offline it shows what it last saw.
2. **Wrapped:** ship the same `Web/` folder inside an Android app with a WebView (or Trusted Web Activity),
   serving it from `https://appassets.androidplatform.net` with `WebViewAssetLoader` and pointing the socket at the
   Mac. No code changes beyond the socket URL.
3. **Native Kotlin:** implement sections 2–8 with `java.security`/Tink (X25519, HKDF, AES-GCM, HMAC),
   `NsdManager` for `_inlysync._tcp`, and TLS-PSK via Conscrypt (or the WebSocket path to the Mac, which needs no
   PSK). Validate against the test vectors in `Tools/InlyAdminRelay/Tests/InlyAdminRelayTests/SyncTests.swift`.
   On-device Inly SI on Android would answer `si.ask.*` the same way the iPhone does.

## 12. v2 hybrid post-quantum pairing and re-key (DRAFT, not wired)

Status: key schedule in `Shared/sync-protocol/InlySyncPQ.swift`, tests and vectors in `TESTING/unit/`
(`run-pq-hybrid-tests.sh`, `vectors/sync-v2-test-vectors.json`, Python reference `vectors/make_pq_hybrid_vectors.py`).
Not compiled into Inly Admin or the Mac relay yet; `InlySyncCore` still speaks only v1. Design notes:
`docs/PQ-HYBRID-KEY-EXCHANGE.md`.

Why: v1 `K` comes from X25519 plus a 6-digit code. A recorded pairing plus a later X25519 break gives `K` after at most
10^6 code guesses, and every session ever keyed from `K`. v2 adds an ML-KEM-768 (FIPS 203) secret.

```
I → A  {t:"pair1", v:2, offer:[2,1], id, name, kind, pk: X25519 (32), ek: ML-KEM-768 encapsulation key (1184)}
A → I  {t:"pair2", v:2, id, name, kind, pk, ct: ML-KEM-768 ciphertext to ek (1088)}
offer = the pair1 offer exactly as sent, one byte per version (e.g. [2, 1])
commit/reveal as v1, but value = MAC(n_r, [side, r, d_r, pkI, pkA, ekI, ctA, offer])
T = H(["inlysync/pair/v2", pkI, pkA, ekI, ctA, idI, nameI, kindI, idA, nameA, kindA, offer, [2]])
K = HKDF(ML-KEM ss || X25519 ss, salt = T || code, info = "inlysync/pair/v2")
pok as v1 with this T.  Peer record gains pq: 2.
```

Negotiation, no silent downgrade: A answers a `pair1` that carries `ek`/offers 2 with v2 or `fail`, never v1. `v:2`
without `ek`, or `ek` with `v:1`, is `fail`. A v1 pairing happens only when this device's own user chose to pair a browser
(the Mac's browser-pairing window, or "pair a browser" on I), never because of anything the peer sends; otherwise
a v1 reply to a v2 offer is refused. That choice (`LocalIntent`) must come only from Admin's or the relay's own
pairing UI, never from a network message, URL or stored peer data (wiring-time rule). Native v1 pairings that already exist are upgraded by the re-key below.
A peer whose record has `pq: 2` is never accepted with a v1 session again.

Silent re-key (upgrades existing v1 pairings with no new code and nothing on screen), sealed inside a v1 session:

```
I → A  {t:"pq-rekey1", v:2, pk: fresh X25519, ek: fresh ML-KEM-768}
A → I  {t:"pq-rekey2", pk, ct, value: MAC(K2, ["a-ok", T])}
I → A  {t:"pq-rekey3", value: MAC(K2, ["i-ok", T])}
T  = H(["inlysync/rekey/v2", idI, idA, pkI, pkA, ekI, ctA, H(["inlysync/fp", K_old])])
K2 = HKDF(ML-KEM ss || X25519 ss || K_old, salt = T, info = "inlysync/rekey/v2")
```

v1 peers ignore the unknown `t` (section 7), so sending it to an old device is harmless. Rules: one re-key in flight;
I starts a fresh one on every session that still ran under K_old (dropping any unconfirmed K2); A stores K2 (pq: 2)
and wipes K_old the moment `pq-rekey3` checks out, then refuses K_old hellos; I wipes K_old only after a session under K2
succeeds. A refusal of a K_old hello is unauthenticated: it only makes I try a K2 session; if that fails, I counts the
attempt but keeps both K2 and K_old (A may hold only K2). I drops K2 only when a K_old session succeeds. After 3 failed attempts, one internal audit event (`sync_rekey_failing`); nothing
is shown. The fingerprint changes; the device list shows the new one.

v2 session (after both sides have pq: 2): `hello` adds `ek`, `hello2` adds `ct`;
`T = H(["inlysync/session/v2", idI, idA, epkI, epkA, ekI, ctA, nI, nA])`, `ikm = ML-KEM ss || X25519 ss || K`,
`k_i2a / k_a2i = HKDF(ikm, salt T, info "i2a" / "a2i")`. `hello2.value = MAC(K, ["a-ok", T])` over this v2
transcript, so ct is authenticated by K. Framing and AES-256-GCM are unchanged.
