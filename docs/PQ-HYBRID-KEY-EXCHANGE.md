# Hybrid X25519 + ML-KEM-768 key exchange (Inly Hub port)

Status: **test copy only** (rebased Dec 1 2026 onto `cursor/hub-restore-nav-luv` @ 5250ff0 as `/workspace/inly/security/hub-pq/hub-pq.patch`). Not in any shipped build, not pushed. Swift files compile only on
iOS 26+/macOS 26+ (CryptoKit `MLKEM768`); Hub targets iOS 27. Verified on Linux with swift-crypto (same API) and
against the Python reference; still needs a Mac/Xcode build.

## What is here

| File | What |
|---|---|
| `InlyHub/Hub/COMSEC/InlyHybridKEM.swift` | X25519 + ML-KEM-768 helper (CryptoKit only). ikm = ML-KEM ss ‖ X25519 ss (RFC 10024 order), all-zero X25519 refused, ML-KEM key validated by CryptoKit. |
| `InlyHub/Hub/COMSEC/InlyComsecHybrid.swift` | `inly-comsec/v2` Hub↔Mind handshake, byte-identical to `mind-gateway/inly_mind_comsec/hybrid.py` (COMSEC-SPEC §5). Version policy with persisted pins. |
| `InlyHub/Hub/COMSEC/InlyComsecCrypto.swift` | Session carries its negotiated `proto`; record AAD prefix follows it. v1 bytes unchanged (v1 vectors still pass). Session init is private: sessions are built only by `InlyComsecSession.established(_:)` from an `InlyComsecDerivedKeys`, whose init is private and which only the HKDF key schedule (`derive`, v1/v2 only) mints. Confirm tags are checked with `HMAC.isValidAuthenticationCode` (constant time) on both v1 and v2 paths. |
| `InlyHub/Hub/InlySettingsKey.swift` | `inly.comsec.v2.policy` (pins only, no secrets), so delete-all clears it. |
| `Shared/sync-protocol/InlySyncPQ.swift` | Inly Sync v2 pairing, silent re-key and v2 session key schedule. **Not compiled anywhere yet**: Sync lives in Inly Admin and the Mac relay, which this branch does not touch. |
| `TESTING/unit/InlyPQHybridTests.swift`, `run-pq-hybrid-tests.sh`, `vectors/` | 134 checks (Linux, swift-crypto, Dec 1 2026; 14 added so the S7 survivors M6, M15, M21 and R3h are caught): Python vectors, live round trips, downgrade, tamper, wrong key, policy persistence, Sync re-key state machine. Build with `-D DEBUG` (test-only fixed-key constructors exist only in DEBUG). COMSEC v2 vectors come from the Phase 3 reference `hybrid.py`; **the Sync v2 checks are cross-library only** (pyca in `make_pq_hybrid_vectors.py` vs CryptoKit/swift-crypto), since no separate Sync reference exists. |

## Combiner

COMSEC v2 (matches the Python reference, which is sound, so it is kept as is):

```
transcript = "inly-comsec/v2|session|" ‖ sid ‖ enc(offer) ‖ enc(selected) ‖ eph_i ‖ eph_r ‖ kem_ek ‖ kem_ct
ikm  = ML-KEM-768 ss ‖ X25519 ss ‖ sync_key          salt = SHA-256(transcript)
keys = HKDF-SHA256(ikm, salt, "inly-comsec/v2 session i2r | r2i | confirm")
```

Both public keys, the ML-KEM encapsulation key **and** ciphertext, the full offer and the selected version, and a
context label are bound, which is what a hybrid combiner needs for the result to hold if either X25519 or ML-KEM
holds. It is the TLS-style (RFC 10024) "concatenate, then KDF over the transcript" construction, used on both sides
because pyca exposes no other hybrid KEM. Name it "X25519 + ML-KEM-768 hybrid" everywhere.
Inly Sync v2 uses the same pattern with its existing `lp`/`H`/HKDF helpers (see INLY-SYNC-PROTOCOL.md §12).

## Downgrade rules (all invisible to the user)

* A hello that offers v2 is answered v2 or refused, never v1 (Swift responder has no "PQ unavailable" path).
* Malformed/mixed: v2 offered without `kem_ek`, `kem_ek` without v2, `"v2"` reply without `kem_ct`, a v1-shaped
  reply carrying `kem_ct`, an un-offered version, unknown/duplicate/empty offers → `badHandshake`.
* Offer list and selected version are in the transcript: editing them fails key confirmation.
* After one confirmed v2 session the peer is pinned (phone pins the Mind; Mind pins the device). Pins persist in
  `inly.comsec.v2.policy`. A pinned peer answering or asking v1 → `downgradeRefused`. `requireV2` = global cutover.
* The phone's handshake state drops both private keys as soon as `complete` returns or throws.
* A session is `confirmed` only after the peer's tag verifies (phone: confirm_r in `complete`; responder: confirm_i
  in `finish`/`checkConfirm`). `seal` and `open` throw `notConfirmed` before that (v1 and v2).
* Known gap (same as the Python reference): on the very first contact with no pin, an active attacker can strip the
  offer and force v1; v1 is still sync_key-authenticated and forward-secret, just classical. `requireV2` closes it.
  Rule from Security's review: the first Hub build that sends v2 ships with `requireV2 = true`, and only after Mind's
  v2 side is deployed with the fix that makes it refuse (not fall back) when ML-KEM is unavailable
  (`hybrid.py` `choose_version`). Mind flips `require_v2` when every device is pinned or 30 days later.

## Re-pair plan

* **Hub↔Mind (COMSEC):** no re-pair. Every session gets fresh ML-KEM; the sync_key only authenticates. The phone
  offers v2 automatically; the first confirmed v2 session pins the Mind. When every paired phone is on v2, Mind
  flips `require_v2`.
* **Inly Sync (Admin + Mac relay; most urgent):** v1 pairings are upgraded by the silent `pq-rekey` exchange inside
  the next authenticated v1 session: no code, no prompt; only the fingerprint in the device list changes. New
  pairings use v2 directly. Peers then carry `pq: 2` and v1 sessions with them are refused. Re-key rules
  (`RekeyInitiator` / `RekeyAcceptor`): one in flight; a fresh attempt on every session still under K_old; I wipes
  K_old only after a session under K2 succeeds. A refusal of a K_old hello is unauthenticated, so it only makes I
  try K2 (`keyAfterOldKeyRefused`); if that K2 session fails, the attempt is counted but K2 and K_old are both kept
  (A may already hold only K2). K2 is dropped only when a K_old session succeeds (`startOnOldKeySession`).
  `oldKey`/`newKey` are internal. A wipes K_old the moment K2 is confirmed;
  after 3 failed attempts one internal `sync_rekey_failing` event (audit only, never shown).
  A v1 pairing is allowed only when this device's own user chose "pair a browser" (`LocalIntent`), never because of
  anything the peer sends. Wiring rule: `LocalIntent` must come only from Admin's or the relay's own pairing UI
  (never from a network message, URL, or stored peer data); this is done when SyncPQ is wired in. Ids, names, kinds and the offer actually sent are in the pairing transcript. Web-browser
  peers stay v1 until a PQ path exists; the cutover flag refuses them later.
* **Secrets in Sync v2** live in `InlySyncSecret` (one buffer, zeroed on wipe/deinit) or CryptoKit `SymmetricKey`;
  ikm buffers are wiped right after the KDF.
* **Mac↔iPhone Sync key derived from the Admin pairing:** inherits the Admin pairing's X25519. Needs the same
  re-key in Admin's own pairing; out of scope for this branch (Admin not touched).

## Still needed

1. Mac build: `TESTING/unit/run-pq-hybrid-tests.sh` (macOS 26+) and an Xcode build of Hub (iOS 27 SDK) to confirm
   CryptoKit's `MLKEM768` signatures match swift-crypto's, and a simulator run of the existing COMSEC suites.
2. Ry's OK to wire `InlySyncPQ` into `InlySyncCore` (Inly Admin + Mac relay copies, kept byte-identical).
3. Mind side: deploy the Python v2 responder before Hub sends v2 hellos in a real build (nothing calls it today).
