# Card seal record v1 (CONCEPT, Dec 13 2026)

Hub verifies a member card's signed seal record **on the phone, with public keys only**. Inly's server signs it
(Inly Security's `sign_record.py`); the private keys never leave Inly's hardware and are not in the app.
Nothing here has UI, prompts or network. The photo-to-dot-code reader (waiting on Research's phone-photo test) will call
`CardSealVerifier.verify(record:)` or `verify(signedJSON:)` later; nothing calls it yet.

## Scheme: hybrid, no fallback

A record is genuine only if **both** verify under the public keys for its `key_id`:

- ML-DSA-65 (FIPS 204), pure signature, empty context (what `openssl pkeyutl -sign -rawin` produces). CryptoKit `MLDSA65`, iOS 26+; Hub targets iOS 27.
- Ed25519, CryptoKit `Curve25519.Signing`.

Either one missing, short or wrong rejects the card. A key entry with only one public key is refused when the key list loads.

## Wire form (the file `sign_record.py sign` writes)

```json
{ "key_id": "seal-2026-12-v1",
  "record": { "card_id": "INLY-0001-0001", "issued": "12/06/2026", "seal_code": "K7Q2M9", "username": "ry" },
  "signatures": { "ML-DSA-65": "<base64, 3309 bytes>", "Ed25519": "<base64, 64 bytes>" } }
```

Hub's record has **exactly** these four string fields in `record` and exactly those two signatures. Extra fields,
missing fields, non-string values or unknown signature names are refused (so Security's `selftest` records, which use an
ISO date and extra fields, are not valid Hub records; sign records in this shape).

| Field | Shape |
|---|---|
| `card_id` | 1-64 of `A-Z a-z 0-9 - _` |
| `username` | 1-64 UTF-8 bytes, NFC, no control characters |
| `issued` | the member's sign-up date, `MM/DD/YYYY`, a real calendar day, year 2000-2999 |
| `seal_code` | 4-16 of `A-Z 0-9` |
| `key_id` | 1-32 of `a-z 0-9 . - _` |

## Signed bytes (identical to `sign_record.py`)

```
"Inly card seal record v1" 0x00 || key_id (UTF-8) 0x00 || canonical JSON of "record"
```

Canonical JSON = Python `json.dumps(record, sort_keys=True, separators=(",", ":"), ensure_ascii=False)` as UTF-8, so
for Hub's record: `{"card_id":...,"issued":...,"seal_code":...,"username":...}` with Python's string escaping.
Golden vector (key `seal-2026-12-v1`; card INLY-0001-0001, ry, 12/06/2026, K7Q2M9), hex of the bytes that are signed:

```
496e6c792063617264207365616c207265636f7264207631007365616c2d323032362d31322d7631007b22636172645f6964223a22494e4c592d303030312d30303031222c22697373756564223a2231322f30362f32303236222c227365616c5f636f6465223a224b3751324d39222c22757365726e616d65223a227279227d
```

## Key list (rotation)

`InlyHub/Hub/CardSeal/CardSealPublicKeys.json` is in the app bundle: public keys only, keyed by `keyID`.
Currently one entry: `seal-2026-12-v1` (ML-DSA-65 SHA-256 `22d0540b…82f8`, Ed25519 SHA-256 `c32b816d…9644`, matching
Security's published fingerprints; a test pins them).

To rotate: Security signs new cards with a new `key_id`; add the new entry **next to** the old one (old cards keep
verifying) and ship it in a Hub update. A compromised key is marked `"revoked": true` (its cards then fail on purpose).
Entry format: `{"keyID", "ed25519": base64 (32 bytes, raw), "mldsa65": base64 (1952 bytes, FIPS 204 raw), "revoked"?}`.
A missing, empty or invalid list verifies nothing (fails closed).

## Tests

- `Tools/CardSealVerify/run.sh`: 17 tests (valid, each tampered field, wrong key ID, truncated signature, hybrid needs both,
  rotation and revocation, strict field shapes and JSON, key list rules, golden bytes, Security's real signer cross-check).
  Needs swift-crypto 5.2.0 (a shim named CryptoKit). `Tools/CardSealVerify/make-vectors.sh` regenerates the cross-check
  vectors by running the real `sign_record.py` with a throwaway keypair made in a temp dir; the production private key is never read.
- HubSuite section `HubSuiteCardSealPublicKeyOnlyTests`: fails if anything resembling a private key is in the app sources or resources.
