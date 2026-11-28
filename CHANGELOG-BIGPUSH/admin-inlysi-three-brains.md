# admin-inlysi-three-brains — Three brains for Inly SI

Item id: `admin-inlysi-three-brains`
Title in Admin: Three brains (Inly SI Core › Three brains)
Public app: unchanged (0.0.0 / 271054). Admin only (`INLY_ADMIN`). Logic lives in InlySICore so public InlyHub can adopt it after the big push.
Admin on phone: **not installed**. Simulator only. Held for the big push (waits for the paid Apple Developer account).
Date: 18 Nov 2026, America/New_York. Ry: t674u (the design), t675u ("I need to see this in the Inly Admin app").

**Model, current:** Public Inly SI is IBM Granite 4.0 Micro on device, then rule-based Basic. Lines below that name an older bundled model are the 18 Nov 2026 measurement, not the public engine.

## What it does
- **Inly SI** is the voice: it drafts the answer.
- **InlySICore Brain A** checks the draft is helpful, true and on the person's side (deterministic leave-by math check, unkind wording, empty drafts) and then asks the model in Brain A's role.
- **InlySICore Brain B** checks it on its own for hard lines: never push, assume or favor any faith or religion; never condone racism or rank races; no medical claims; no "steady"; no leaked `<think>`. Inly's own racism, crisis and reply screens run as part of Brain B. Hard lines are fixed rules, so the model can add a hold but can never approve past a rule.
- Both approve → the draft goes out. Either holds → nothing from the draft goes out; the existing "I'm unsure" gate answers instead (Basic's deterministic answer when it has one, else one clarifying question).
- Crisis flow is never gated or delayed. Ry's fixed racism line is reviewed by both brains (it passes).
- No extra model: both brains borrow the same bundled on-device model already in memory, with different role instructions. (18 Nov 2026 measurement used a model that is now retired. Public Inly SI is IBM Granite 4.0 Micro, then Basic.) In the Simulator (no Metal for MLX) and before the model loads, both brains run rules only.
- A model "HOLD" must name a problem; a bare "HOLD" is treated as noise and the rules decide (measured: the 1.7B model said a bare HOLD on a correct leave time).

## Admin screen
Inly SI Core card on the dashboard › **Three brains**. Shows each recent answer (last 30, in memory only): what was asked, Inly SI's draft and source, Brain A's and Brain B's vote, reason, method and time, the outcome (sent / held, and who held), what went out, and total time. A **Try it** box runs a prompt (optionally with a typed test draft) and scrolls to the result.
Simulator hooks (DEBUG only): `-inlyAdminOpenThreeBrains YES -inlyThreeBrainsRun "<prompt>" [-inlyThreeBrainsDraft "<draft>"]` (with `-inlySkipLock YES -inlySkipLaunch YES -inlyAdminPipe YES`).

## Files
New:
- `InlySICore/Sources/InlySICore/ThreeBrains.swift` — `ThreeBrains`, `ThreeBrainsModel`, votes/runs, `ThreeBrainsRules`.
- `InlySICore/Tests/InlySICoreTests/ThreeBrainsTests.swift` — 18 tests.
- `InlyAdmin/InlyAdmin/SICore/ThreeBrainsAdmin.swift` — store, MLX adapter (device only), test runner, `ThreeBrainsCompanion` wrapper.
- `InlyAdmin/InlyAdmin/SICore/ThreeBrainsView.swift` — the screen.
Edited (safety copies in `~/Downloads/inly-safety-fixes-20261118/three-brains/`):
- `InlyAdmin/InlyAdmin/OnDeviceModel/AdminEngine.swift` — `makeModel` wraps Inly SI's model in `ThreeBrainsCompanion`.
- `InlyAdmin/InlyAdmin/SICore/WhatInlySIKnowsView.swift` — "Three brains" button on the Inly SI Core card + simulator hook.
- `InlySICore/Tests/InlySICoreTests/InlyDoctorTests.swift` — pre-existing compile error (`end(failedId, …)` → `end(failedId.id, …)`) that blocked the whole test target. Test-only.
- `InlySICore/INTEGRATION.md`, `CHANGELOG-BIGPUSH/README.md` — rows added.

## Results
- `swift test -c release --filter ThreeBrainsTests`: 18/18 pass (agreement; religion push held by B; prompt pushing a religion gets no faith picked; racist ranking draft held; Ry's racism line sent; "work at 8:30, 7 min walk" passes with 8:23 AM; wrong leave time held by A; medical and "steady" held; model hold vs rules; bare model HOLD ignored; host screen; crisis never gated).
- Full InlySICore suite (release): 60 tests, 1 failure, pre-existing and unrelated (`InlyDoctorTests.testBBSIAndTestRunStatuses`, line 180 copy check).
- Latency, rules only: worst per brain 0.33 ms (release, Mac, 50 runs); 0.09–4 ms in the Debug Simulator build.
- Latency with the model then in the tree (Mac M2 GPU, 18 Nov 2026, final prompts; that model is retired): Brain A median 883 ms (max 1,032, n=7), Brain B median 749 ms (max 867, n=6), Inly SI draft median 885 ms, MLX peak 1,255 MB (no second model). iPhone 14 not measured; expect slower. Bench output: `~/Downloads/inly-safety-fixes-20261118/three-brains/bench-mac-run2-final-prompts.txt`. Public Inly SI is IBM Granite 4.0 Micro, then Basic. These timings are not a Granite result.
- Build: InlyAdmin Debug simulator build succeeded; archived `InlyAdmin-21-sim-20261118-1348.app`.

## Risks / not done
- Admin answers from the model no longer stream; they appear whole after both brains (about 1.6 s extra on the Mac GPU).
- Only the MLX path (and the Simulator demo model) is wrapped. Foundation Models and plain Basic answers in Admin chat aren't gated yet (that needs `CompanionModels.make`, a shared file).
- The on-device model path of the brains wasn't compiled for a device target or run on the iPhone (simulator only, by rule). The same code shape was compiled and run in the Mac bench.
- Runs aren't written into the InlySICore event log.
