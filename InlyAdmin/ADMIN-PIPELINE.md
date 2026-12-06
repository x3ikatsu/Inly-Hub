# Inly Admin change pipeline: stage 1

**Ownership:** Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry). © 2026 Rylan O'Neal Smith. All rights reserved.

Ry asks for a change to the public Inly app from **Inly SI · Admin** (inside Inly Admin, his phone only).
His Mac makes the change in a separate working copy, builds it, runs every check and sends a preview back.
**Approve only merges it on the Mac and bumps the build number. Nothing is uploaded anywhere.** Stage 2 (TestFlight / App Store) is not built.

## Pieces

| Piece | Where | What it does |
|---|---|---|
| Inly SI · Admin | `ios/InlyAdmin/InlyAdmin/AdminPipeline/` (Inly Admin only) | Chat. Turns Ry's words into a `ChangeRequest` (id, text, target screens, risk notes), shows previews, Approve (Face ID / passcode) and Reject. Opened from the **SI · Admin** chip, top-left of the hub. |
| AdminWire | `AdminPipeline/AdminWire.swift` = `Tools/InlyAdminRelay/Sources/InlyAdminRelay/AdminWire.swift` | Shared wire format and crypto. Byte-identical copies (`testWireCopiesIdentical` in the relay tests checks this). |
| Relay | `ios/Tools/InlyAdminRelay` (Swift command line, `inlyadmin-relay`) | Listens on the local network, runs the pipeline. |
| Verify gate | `ios/Tools/InlyAdminRelay/verify-gate.sh` | Build for the simulator, CompanionEval suite, 4 smoke flows with screenshots. |
| Queue | `~/InlyAdminQueue/` | `pending/<id>.json` (job for the agent), `patches/<id>.patch` (agent's answer), `done/`, `runs/<id>/` (state, base snapshot, checks, gate logs, preview), `work/<id>/` (working copy). |

The public **InlyHub** app contains none of this: the code lives only in `InlyAdmin/` (compiled only by the InlyAdmin target, with `INLY_ADMIN` defined) and in `Tools/`, which no InlyHub target compiles. Since admin build 9, Inly Admin compiles the public app's sources directly (see `README.md`), so an approved change to the public app also reaches Inly Admin on its next build.

## Flow

1. Ry types a request in Inly SI · Admin. It becomes a `ChangeRequest` and goes to the Mac over the encrypted session.
2. Relay: **safety copy** of the whole project to `~/Downloads/InlyHub-pre-admin-<id>-<date>` (build output and generated media excluded).
3. Relay: **base snapshot** to `runs/<id>/base`, and a copy of `Tools/` (relay, gate, evals) to `runs/<id>/checks`. **The checks always come from the base tree, never from the patch.**
4. Engine produces a patch (see engines). Up to **3 attempts**; the failure log goes back to the engine each time. After 3 failures the request becomes **needs-ry**.
5. **Patch guard** (before anything is applied):
   - refuses any path under `InlyAdmin/` or `Tools/` (InlyAdmin, the relay, the verify gate, CompanionEval): a change can't modify its own checks;
   - refuses the Bloodbook renderer (`BloodbookMetal.swift`, `BloodbookShaders.metal.txt`, `BloodbookView.swift`) and the Bloodbook SI module `Hub/BBSI/` unless the request names it (Bloodbook/BBSI + renderer/shader/metal);
   - refuses deletes, renames, mode changes, symlinks, binary patches, absolute or `..` paths and hidden paths; hunks are counted so content lines can't pose as file headers.
6. `patch -p1 -F0 --dry-run` in the working copy (no fuzz: it has to apply cleanly), then apply. Leftover `.orig/.rej` are removed and `Tools/` is restored from the base snapshot.
7. Verify gate (base copy) on the working copy: `xcodebuild` for the simulator, CompanionEval with the base checks against the patched sources, then 4 smoke flows (home, Calm, chat, settings) on the simulator with screenshots. It shuts the simulator down if it booted it.
8. **Preview** back to the phone: summary, files touched, diff stat, diff excerpt, eval result line, build/evals/smoke ticks, up to 4 screenshots.
9. **Reject**: the working copy is deleted. The project was never touched.
   **Approve** (Face ID / passcode on the phone): the relay checks that every touched file in the project still matches the base snapshot (otherwise it stops: *needs-ry*), makes a **fresh safety copy** `InlyHub-pre-admin-<id>-approve-<date>`, copies the touched files from the working copy into the project, bumps `CURRENT_PROJECT_VERSION` for every target, and marks the request **approved-local**. No upload, no git.

## Engines (pluggable, `ChangeEngine` protocol)

- **agent-inbox** (default, built): writes `~/InlyAdminQueue/pending/<id>.json` (request, attempt, rules, last failure) and waits for `~/InlyAdminQueue/patches/<id>.patch`. Grok Bot fulfils it by writing a unified diff there (paths relative to `ios/`, `a/` `b/` prefixes). Default wait 6 hours.
- **local-model** (stub): for an on-device model on the Mac later. It refuses for now (`--engine local-model`).

## Transport and crypto

- Local network only: Network.framework, Bonjour `_inlyadmin._tcp`. No cloud, no accounts, no keys from anyone else.
- **Pairing (once):** `inlyadmin-relay pair` shows a 6-digit code on the Mac, valid for **one attempt, 5 minutes**. Phone and Mac do an X25519 exchange; the code is proven digit by digit with commit/reveal (the Bluetooth passkey-entry method), so a man-in-the-middle gets one 1-in-10 guess per digit (1 in a million per attempt) and the window then closes. Both sides derive a 32-byte pairing key with HKDF over the transcript and confirm it with HMACs. Both show a fingerprint (e.g. `E7F9-347E`) that should match.
- Key storage: iPhone Keychain, `WhenUnlockedThisDeviceOnly`, not synced. Mac: `~/Library/Application Support/InlyAdminRelay/pairing.json`, mode 0600 (FileVault protects it at rest).
- **Each session:** fresh X25519 ephemerals + fresh 32-byte nonces from both sides, mixed with the pairing key through HKDF into one ChaCha20-Poly1305 key per direction (forward secrecy). The phone must send a valid sealed `auth` first and the Mac must answer with a sealed `authok`, so each side proves it holds the key. Frames carry strict sequence numbers (a replayed, reordered or reflected frame is dropped and the connection closed); a replayed hello is dropped; a repeated request id is ignored. Only the paired device id is accepted; one paired iPhone at a time. Frames are capped at 16 MB; unauthenticated connections are closed after 60 s.

## Threat model

| Threat | Defence |
|---|---|
| Someone on the same Wi-Fi sends requests | Not paired → no key → hello refused. |
| Eavesdropper | Everything after the hello is encrypted; pairing leaks nothing usable (keys come from ECDH). |
| Man-in-the-middle during pairing | Commit/reveal per digit: 1 in a million, one attempt per code, 5-minute window; fingerprints to compare. |
| Replay | Fresh nonces per session, strict sequence numbers, request-id de-dup. |
| Stolen/unlocked phone | Inly Admin is behind Face ID / passcode; Approve asks again; the key can't be exported (ThisDeviceOnly). |
| A bad or malicious patch | Guard + clean apply + working copy only + checks from the base tree + Ry's Approve. It can't edit InlyAdmin, the relay, the gate or the evals. |
| A patch that weakens its own tests | Impossible by path lock, and the checks run from the base snapshot anyway. |
| Project changed between preview and approve | Approve refuses (needs-ry). |
| Data loss | Safety copy before every run and again before every merge; Reject only deletes the working copy; nothing is ever deleted from the project. |
| The relay itself | Runs as Ry's user, listens only for the paired phone, runs only `patch`, `rsync`, `xcodebuild`, `simctl`, `sips` and the base gate. |

Not covered in stage 1: a fully compromised Mac (it builds the code, so it is trusted), and Ry approving a change he didn't read (the preview shows the diff and screenshots).

## Pairing steps for Ry

1. On the Mac, install the relay (once): `bash ~/Downloads/oRhyojwQcUFZbx25-grok-workspace/ios/Tools/InlyAdminRelay/install.sh`
2. Start it: either in Terminal `~/.local/bin/inlyadmin-relay serve`, or as a LaunchAgent so it starts at login: `bash …/install.sh --load`.
3. In Terminal: `~/.local/bin/inlyadmin-relay pair`. It shows a 6-digit code.
4. On the iPhone: open Inly Admin → **SI · Admin** (top-left) → **Pair with Mac** → type the code. The first time, iOS asks to allow Local Network: tap Allow.
5. Check the fingerprint on the phone matches the one in the relay log (`~/.local/bin/inlyadmin-relay status`).
6. Type a change, e.g. "make the Calm screen title say Breathe".
To unpair: `inlyadmin-relay unpair` on the Mac and "Forget this Mac" on the phone.

## Stage 2 (not built, needs Ry's yes)

- Apple Developer Program membership ($99/year) for TestFlight and App Store Connect.
- An App Store Connect API key stored in the Mac's Keychain, used only by the relay after Approve.
- Archive + upload to TestFlight, then Ry's second Face ID tap to submit for App Store review.
- Optional: notarised/signed relay binary, and the local-model engine.

## Test results (16 Nov 2026, 7:09–7:21 PM ET)

- Relay unit tests: 15/15 pass (patch guard: admin, relay, gate, evals, renderer locks, traversal, deletes, renames, binary, header-in-hunk smuggling; seal/open, replay, reflection, tamper; framing; digit commitments; request builder).
- InlyAdmin builds for the simulator and for iPhone (signed with Ry's existing personal team PSX3PDT778, no payment).
- End-to-end on the simulator against a throwaway copy of the project (`~/InlyAdminE2E/ios`), never the real one:
  1. Paired with the 6-digit code; fingerprints matched on both sides.
  2. Sent "make the Calm screen title say Breathe"; it arrived encrypted, a safety copy was made and the job landed in `~/InlyAdminQueue/pending/`.
  3. A hand-written patch stood in for the agent. First run: build ok, evals 199 passed / 0 failed / 1 skipped, smoke 2/4 (the gate's own "is the app running" check was flaky under heavy Mac load). The relay correctly refused to preview and moved to attempt 2 of 3. The smoke check was then fixed to track the launched PID.
  4. Second request: build, evals and smoke 4/4 passed; Preview with 4 screenshots arrived on the phone; Reject → working copy deleted, project untouched.
  5. Third request: Preview → Approve → fresh safety copy, `CalmBreathingView.swift` merged into the throwaway project, build 271044 → 271045, state approved-local. Nothing uploaded.
- The real project still has build 271044 and no "Breathe" title.
