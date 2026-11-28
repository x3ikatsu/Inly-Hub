# admin-inly-doctor — Inly Doctor

Item id: `admin-inly-doctor`
Title in Admin: Inly Doctor
State: awaiting confirm in `PublicUpdateStore.swift`
Public app: unchanged (271054). Admin only (`INLY_ADMIN`).
Admin on phone: **not installed**; held for the one big push. Mac relay: source changed, **not installed** and the running LaunchAgent was not restarted.
Date: 17 Nov 2026, America/New_York

**Model, current:** Public Inly SI is IBM Granite 4.0 Micro on device, then rule-based Basic. The table row below is the 17 Nov 2026 check and is not the public engine.

Ry asked for this in t592s / t596u, after seeing Plane Doctor (built-in health checks for self-hosted instances). He said yes to an Inly Admin "Inly Doctor" that flags problems before they break a build. Tonight's disk crunch and the empty iCloud container on the signing profile are the kind of problems it should catch.

## What changed and why

Until now, those problems showed up mid-build (the Mac dropping under 4 GB, a signing profile with iCloud on but no container, Bloodbook engine copies drifting). Inly Doctor is a screen in Inly SI · Admin, plus an InlySICore capability, that runs a fixed set of health checks and gives each one a Clear, Look, or Fix result with a plain-language explanation and what to do.

### The checks

| Check | Where | Clear / Look / Fix |
|---|---|---|
| Free space on this Mac | Mac | Look under 6 GB, Fix under 4 GB. Lists the largest reclaimable caches. Warns not to delete `/tmp/inly-living-art-dd` while a test run is going. |
| Admin relay | Mac | `com.inly.adminrelay` loaded and running, ports 8737 and 8738 listening, version from the installed binary. Look if the binary is older than source or a web port is down. Fix if the process is not running. The fix says not to reinstall until the one big push. |
| Signing and provisioning | Mac | Team `PSX3PDT778`, App ID `com.inly.hub.admin`, profile expiry (Look inside 14 days, Fix if expired), `iCloud.com.inly.hub.admin` on the profile, entitlements match `InlyAdmin.entitlements`. |
| On-device model | Phone (and the project copy on the Mac) | 17 Nov 2026: the then-bundled MLX weights were checked (`model.safetensors`, config, tokenizer, value probe), size, and iPhone load time (Look over 20 seconds). That model is retired. Public Inly SI is IBM Granite 4.0 Micro, then Basic. The simulator cannot load MLX; that is stated and is not a failure. |
| Sync | Phone | Nearby and iCloud switches, `INLY_SYNC_ICLOUD` compiled in, container id, last error. iCloud off by default is Clear. |
| What left your phone | Phone | Uses the public `NetworkLedger` interface only (`entries()`, `payloadSlip`, statuses). Empty is "Nothing has left your phone." A payload or raw URL in the ledger is a Fix. Recent failed requests are a Look. |
| Bloodbook engine copies | Mac | `Tools/sync-bbsi.sh --check`. Drift is a Fix: run the sync script, then `--check` again. |
| Rigorous test run | Mac | Latest `TESTING/reports/latest-run` plus a live feed that has been written in the last three minutes. Failures are a Fix; a run in progress, pending items, or no saved run are a Look. |

Mac checks run through the relay once it is reinstalled in the one big push (`doctor` / `doctor-report` messages, optional `doctorReport` data so older peers ignore them). Until then, `Tools/InlyDoctor/collect.py` writes `TESTING/reports/doctor/latest.json`, and the Admin simulator reads that file the same way the Tests screen reads a live feed. Phone checks always run on this iPhone.

The design is the Admin black field and Inly red, a 0.6 pt rule, no neon glow, no halo. Status chips are Clear / Look / Fix. User copy never says "steady".

### InlySICore

Wired. Feature `admin.inly-doctor`, kinds `doctor.run` and `doctor.findings`, domain `.device`. Receipts store pass/warn/fail counts and check ids only. Cache paths and ledger rows stay on the Doctor screen. Evaluation (thresholds, copy, report headline) lives in `InlySICore/InlyDoctor.swift` so it can be tested without a simulator.

## User-visible behavior (Inly Admin only)

- **Dashboard:** an "INLY DOCTOR" card under Status, with one sentence (for example "1 thing needs a fix before the next build." or "Everything I checked looks fine.") and the tally. Tapping it opens Inly Doctor.
- **Inly Doctor:** the headline, the tally, when it was checked, then each check with its status, the explanation, and a "What to do" block when it is not Clear. A "Run checks" button in the toolbar.
- **DEBUG:** `-inlyAdminDoctor YES` opens the screen. `-inlyDoctorDemo YES` seeds a mixed report (disk under 4 GB with a test run going, relay ports down, everything else Clear). `-inlyDoctorDemoKind allpass` seeds a clean report.

## Files touched

New:
- `InlySICore/Sources/InlySICore/InlyDoctor.swift`
- `InlySICore/Tests/InlySICoreTests/InlyDoctorTests.swift`
- `InlyAdmin/InlyAdmin/AdminPipeline/Doctor/InlyDoctorView.swift`
- `InlyAdmin/InlyAdmin/AdminPipeline/Doctor/InlyDoctorStore.swift`
- `InlyAdmin/InlyAdmin/AdminPipeline/Doctor/InlyDoctorCoreAdapter.swift`
- `Tools/InlyDoctor/collect.py`
- `Tools/InlyDoctorEval/run.sh`
- `TESTING/queued/InlyDoctorItemTests.swift` (for the next full rigorous run; do not compile into RigorousUITests while run 20261117-193123 is writing)
- `ui-shots/inly-doctor/` (design still; live simulator screenshot paused while this Mac is under 4 GB)

Edited (safety copies in `ios/.safety-inly-doctor-2026-11-17/`):
- `InlySICore/Sources/InlySICore/Schema.swift`, `CapabilityRegistry.swift`, `INTEGRATION.md`
- `InlyAdmin/InlyAdmin/AdminPipeline/AdminWire.swift` and `Tools/InlyAdminRelay/Sources/InlyAdminRelay/AdminWire.swift` (kept identical): optional `doctorReport`
- `Tools/InlyAdminRelay/Sources/InlyAdminRelay/Pipeline.swift`: handles `doctor` by running collect.py and sending `doctor-report` (live only after the relay is reinstalled)
- `InlyAdmin/InlyAdmin/AdminPipeline/AdminLink.swift`, `AdminPipelineView.swift`, `PublicUpdateStore.swift`
- `CHANGELOG-BIGPUSH/README.md`, `TESTING/QUEUE.md`, `TESTING/queued/README.md`

`NetworkLedger.swift` was not edited. Doctor reads it through `entries()`, statuses, and `payloadSlip`.

## Permissions or privacy changes

- None: no Info.plist keys, entitlements or PrivacyInfo changes.
- The latest report is stored in Application Support/InlyDoctor with complete file protection and is excluded from backup. It does not leave this iPhone, except the counts that go to the core.
- collect.py is read-only besides the JSON it writes. It does not start, stop, or reinstall the relay.

## Risks

- **The running relay does not include this yet.** A `doctor` message is ignored until the relay is reinstalled with the one big push. Until then the simulator reads `TESTING/reports/doctor/latest.json` from collect.py.
- **Disk.** This landed while a rigorous run was using `/tmp/inly-living-art-dd` and this Mac was at or under 4 GB free. No simulator build or `swift test` was started, so there is no typecheck from the compiler in this landing. Re-run `Tools/InlyDoctorEval/run.sh` once free space is back above 4 GB.
- **Model checksum.** The everyday check uses required files plus the expected weights size (968,080,210 bytes) and a short fingerprint of the small descriptor files, not a full SHA-256 of the 923 MB weights, so a Doctor run stays cheap. A size mismatch is a Look; a fingerprint mismatch against a recorded value is a Fix.
- **User copy** never says "steady".

## How to test

1. Logic: `Tools/InlyDoctorEval/run.sh` (paused if this Mac is under 4 GB). Or `swift test --filter InlyDoctorTests` in `InlySICore` with a scratch path once space allows.
2. Collector: `python3 Tools/InlyDoctor/collect.py`. Read `TESTING/reports/doctor/latest.json`. Confirm it does not start or restart the relay.
3. In the Admin simulator, once disk allows a build: `-inlySkipLaunch YES -inlySkipLock YES -inlyAdminPipe YES -inlyAdminDoctor YES -inlyDoctorDemo YES`. The screen opens on a mixed report: disk is Fix, relay and the test run are Look, the rest are Clear. The word "steady" does not appear. `-inlyDoctorDemoKind allpass` shows "Everything I checked looks fine."
4. Queued for the next full 90-minute rigorous run as `Item_admin_inly_doctor` (file waiting in `TESTING/queued/`, to be moved into `RigorousUITests` when run 20261117-193123 finishes).
