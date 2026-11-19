# pub-inlysi-focus-on-me — Focus on me time

**Status:** Code and review item are in the Admin sources, awaiting the one big push. **Not installed** on the iPhone, and nothing was pushed to Inly Admin on the phone.

**Public app:** Unchanged in behavior. Public build 271054 is not shipped with this item. New types in shared folders are wrapped in `#if INLY_ADMIN` so the public InlyHub and InlyHubWidgets targets compile them out. The shared `Info.plist` usage strings were updated so they stay accurate once Admin can optionally keep a Focus on me recording; those strings also ship in a later public build only after Ry confirms this item. The public target does **not** gain `UIBackgroundModes = audio` (that key is set only in InlyAdmin.xcodeproj).

**Inspiration:** Notion's one-tap iOS meeting notes (Ry, t554u / https://x.com/laurasideral/status/2122805860263133215), built as a meeting with yourself. Approved in the card "Yes, build focus on me time" (t555s2180). Later rule: every Inly SI feature should talk to the shared core (t556u), and nothing goes to the Admin app on the phone until one big push with a detailed changelog (t558u, t559u).

---

## What changed and why

Inly SI already had short on-device dictation for composing a message. It did not have a way to talk at length about your day, keep browsing the rest of the app while it listened, and come back to a few notes. Ry asked for something like Notion's meeting recording, but the meeting is with yourself.

The hard requirements were privacy and on-device only:

1. **Transcription never leaves the iPhone.** The recorder prefers Apple's SpeechAnalyzer + DictationTranscriber (always on-device) when a model is already installed for the locale. Otherwise it uses `SFSpeechRecognizer` with `requiresOnDeviceRecognition = true`. If neither path can run on-device for the current language, Focus on me tells you and **does not** fall back to a network speech service, and **does not** download a speech model just to start.
2. **You can keep using the app.** A persistent mini bar stays above the tab bar. The audio session is configured so listening can continue when you move to Memories, Goals or Bloodbook, leave the app, or lock the phone. A lock-screen Live Activity and Dynamic Island show that it is listening, with a Stop button (same ActivityKit pattern as the existing Calm session, as its own attributes so the two cannot be confused).
3. **Notes, not a dump of the recording.** On stop, crisis help is shown first if the transcript matches the existing on-device crisis detector. Otherwise Inly writes up to four short notes, each with a source and how sure it is (the shared pub-source-confidence tag). Notes go into `MemoryNoteStore` with `sourceRef` `focus:<session>`, and the same contribution is handed to the live picture hook and InlySICore — no second memory or picture store.
4. **At most one next step**, and only if the person clearly asked for that thing (journal, Bloodbook, Memories, or starting a Calm session). Otherwise Inly stays quiet. No medical claims, and no invented advice.
5. **The recording is deleted by default.** A wrap-up toggle (and a Settings switch) lets you keep it. Kept files use complete data protection and are excluded from backups. In-progress files use complete-until-first-auth only so buffers can still be written after the phone is locked, then they are raised to Complete or deleted.

The microphone and speech-recognition permissions are requested only when you start Focus on me (or already granted from dictation / Mic mode). The look is Inly's thin glowing red on black.

---

## User-visible behavior

All of this is visible only in **Inly Admin**, after the combined push.

- In Inly SI, **Focus on me** appears at the top of the more menu and as a tile in the attachment tray. One tap starts it.
- The first time, a short intro card explains that Inly SI listens on this iPhone, turns your words into a few notes, deletes the recording when you stop unless you choose to keep it, and sends nothing away. **Start** or **Not now**.
- If on-device speech isn't available for the language, or the microphone or speech permission is refused, a clear card says so and does not start.
- While listening, a black capsule mini bar sits above the tab bar: glowing red mic, "Focus on me", "Listening  ·  0:00" (live timer), and a **Stop** button. You can move to Memories, Goals, Bloodbook or other tabs.
- The lock screen Live Activity and Dynamic Island show "Focus on me", "Listening", a timer, a still waveform, and **Stop**. Stop from the island opens the app so notes (and crisis help, if needed) can be shown.
- On stop, a wrap-up card appears:
  - If there are signs of risk, the existing crisis help (911, 988, Veterans line when veteran context is present) is shown first. There is no casual next step in that case.
  - Up to four notes, each with the shared source-and-confidence tag ("Focus on me · Sure", tap for the excerpt and why).
  - If there is nothing worth keeping, Inly says it is staying quiet.
  - **Keep the recording** is off by default.
  - At most one next-step button if one genuinely fits; otherwise none.
  - **Done** saves the notes (unless you had nothing to keep) and closes.
- Settings › Privacy › Focus on me: **Keep Focus on me recordings**, off by default, with a footer that the recording is deleted when you stop unless this is on, and that speech is turned into text on this iPhone and never sent away.

User-facing strings include: "Focus on me", "Start", "Not now", "Listening", "Stop", "Done", "Keep the recording", "Can't start Focus on me", "On-device speech recognition isn't available for this language on this iPhone. Inly won't use a network speech service, so Focus on me can't start.", "Nothing to keep from this time. Inly is staying quiet.", "Open your journal", "Open Bloodbook", "Open Memories", "Start a Calm session". The reserved product word is not used in this copy. No medical claims.

---

## Files touched

### New (Admin-only, or compiled out of the public app)

- `InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMeNotes.swift` — Pure Foundation extraction of notes, crisis-first, next-step rules. Testable without UIKit.
- `InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMeRecorder.swift` — On-device audio + transcription (SpeechAnalyzer / SFSpeechRecognizer), incoming file handling, no network fallback.
- `InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMeSession.swift` — Session, Live Activity updates, background task, wrap-up, DEBUG screenshot hook (`-inlyFocusOnMeShot`).
- `InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMeChrome.swift` — Intro, mini bar, wrap-up, unavailable card, `FocusOnMeHost` modifier.
- `InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMeCoreAdapter.swift` — Memory, live-picture hook, InlySICore notifications and optional direct `record`/`remember`.
- `InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMePrefs.swift` — Keep-audio and intro-seen preferences.
- `InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/INLY-SICORE-ADAPTER.md` — Adapter notes for the InlySICore worker.
- `Shared/FocusOnMe/FocusOnMeAttributes.swift` — Live Activity attributes (`#if INLY_ADMIN`).
- `Shared/FocusOnMe/EndFocusOnMeIntent.swift` — Stop intent (`#if INLY_ADMIN`, opens the app).
- `InlyHubWidgets/FocusOnMeLiveActivity.swift` — Lock screen and Dynamic Island UI (`#if INLY_ADMIN`).
- `Tools/FocusOnMeEval/FocusOnMeNotesTests.swift` — Command-line tests. Not part of the app target.
- `FOCUSONME-PRIVACY-POLICY-DIFF.txt` — Proposed policy text for Ry's review. `PrivacyPolicyView.swift` is not changed.

### Edited

- `InlyHub/Hub/HubRootView.swift` — `#if INLY_ADMIN` only: `.modifier(FocusOnMeHost())` and a next-step router (Bloodbook, Memories, Profile/journal, Calm). Compiled out of the public app.
- `InlyHub/Hub/CompanionView.swift` — `#if INLY_ADMIN` only: Focus on me in the more menu, debug popover, and attachment tray.
- `InlyHub/Hub/InlySettingsView.swift` — `#if INLY_ADMIN` only: Keep Focus on me recordings toggle.
- `InlyHub/Hub/MemoryNoteRules.swift` — Additive: `sourceRef(focusOnMe:)` and `displaySource` understands `focus:`. Harmless if no such notes exist.
- `InlyHub/InlyHubApp.swift` — `#if INLY_ADMIN` install and terminate/reap hooks.
- `InlyHubWidgets/InlyHubWidgets.swift` — Registers `FocusOnMeLiveActivity()` under `#if INLY_ADMIN`.
- `InlyHub/Info.plist` — Microphone and speech usage strings updated (see privacy section).
- `InlyAdmin/InlyAdmin.xcodeproj/project.pbxproj` — Admin app: `INFOPLIST_KEY_UIBackgroundModes = audio`. InlyAdminWidgets: `SWIFT_ACTIVE_COMPILATION_CONDITIONS` includes `INLY_ADMIN`.
- `InlyAdmin/InlyAdmin/AdminPipeline/PublicUpdateStore.swift` — New seed `pub-inlysi-focus-on-me`, state `awaiting-confirm`. Appended after existing items (including live picture, living worlds, and source-confidence). Existing confirmations are not touched.

### Safety copy (not shipped)

- `ios/.safety-focusonme-2026-11-17/` — Copies of every edited file, taken before those edits.

### This changelog

- `ios/CHANGELOG-BIGPUSH/pub-inlysi-focus-on-me.md`

---

## Permissions or privacy changes

- **Microphone** and **speech recognition** are already used for dictation and optional Mic mode. Focus on me reuses them. They are requested only at first use of listening (or when already granted). If either is refused, Focus on me cannot start; the rest of the app still works.
- `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` in the shared `Info.plist` were updated to mention Focus on me and to say that a recording is deleted unless you choose to keep it, that audio is never sent away, and that Inly will not use a network speech service if on-device recognition is unavailable. Full proposed policy text: `ios/FOCUSONME-PRIVACY-POLICY-DIFF.txt`. `PrivacyPolicyView.swift` is **not** changed.
- **Inly Admin only:** `UIBackgroundModes = audio` so listening can continue in the background. The public InlyHub target does not gain this mode.
- **PrivacyInfo.xcprivacy:** no change. Inly the developer does not collect audio or speech. Recognition is on-device. A kept recording stays in the sandbox, with complete protection after stop, excluded from backups.
- Notes are stored on-device in the existing memory store, labeled "Focus on me". Raw audio is not written to InlySICore, the live picture, or iCloud.
- In-progress recordings use `completeUntilFirstUserAuthentication` only so the file can keep receiving audio after the phone is locked; after stop they are deleted or raised to `Complete`. This is documented in the recorder.

---

## Risks

- **SpeechAnalyzer APIs** are new (iOS 26+; this app's deployment target is 27). If a call fails at runtime, the recorder falls back to on-device `SFSpeechRecognizer`. If that is also unavailable, it fails closed and tells the user — it will not use a server.
- **Long sessions and SFSpeechRecognizer:** the Speech API historically ends a task after about a minute. The fallback path restarts a new on-device task and keeps the earlier finalized chunks. SpeechAnalyzer's long-dictation preset is preferred when installed.
- **Background recording** depends on the Admin audio background mode and an active audio session. iOS may still interrupt for a phone call; the session then stops and wrap-up should still run with whatever text was captured. If it does not, that is a follow-up.
- **Live Activities** can be disabled in Settings. Listening still continues in the app and the mini bar; only the lock-screen / Dynamic Island chrome is missing.
- **Shared Info.plist:** the public app's *source* usage strings now mention Focus on me, even though the feature is compiled out until this item is confirmed. The wording stays truthful for dictation (no recording is kept unless the person opted in, which the public app does not offer). Confirm this wording before a public release.
- **InlySICore** is in the tree but not yet linked from InlyAdmin. Direct `record`/`remember` calls compile only with `#if canImport(InlySICore)` and only if `FocusOnMeCoreAdapter.core` is set to the app's single instance. Until then, notes and `InlySICore.event` notifications still land, and the live picture can subscribe or set `livePicture`. See `INLY-SICORE-ADAPTER.md`.
- **Crisis false positives / negatives** use the same on-device `CrisisDetector` as Inly SI chat, including known title exceptions. This is not a crisis service; the card says that.
- **Concurrent workers** share this project. The PublicUpdateStore append and HubRootView hook were applied to the then-current files. A later merge may need to re-apply a conflict. Safety copies are in `.safety-focusonme-2026-11-17/`.
- Disk space on the Mac is tight (~4–6 GB free). DerivedData for this item uses a separate folder and should be cleaned after the build.

---

## How to test

### Unit tests (no simulator)

From the `ios` folder, or with absolute paths:

```
swiftc -parse-as-library -O -o /tmp/FocusOnMeNotesTests \
  Tools/FocusOnMeEval/FocusOnMeNotesTests.swift \
  InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMeNotes.swift \
  InlyHub/Hub/MemoryNoteRules.swift \
  InlyHub/Hub/CompanionCrisis.swift \
  InlyHub/Hub/CompanionUntrusted.swift
/tmp/FocusOnMeNotesTests
```

Covers: crisis first and no next step; ordinary talk becomes sourced notes; filler stays quiet; journal and Bloodbook next steps only when clearly asked; no invented next step; directives dropped; "Suicide Squad" is not treated as crisis.

### Simulator (Admin only)

Do not install on the iPhone. After other `xcodebuild` processes have finished:

1. Build InlyAdmin for the already-booted (or a single) simulator, using a separate DerivedData folder such as `/tmp/inly-focusonme-dd`, `ARCHS` as the simulator requires, no CleanChat / DemoRule / SkipLock on a device install (this item is not installed on device at all).
2. For screenshots, launch with `-inlySkipLaunch YES -inlySkipLock YES -inlyOpen chat` plus one of:
   - `-inlyFocusOnMeShot intro`
   - `-inlyFocusOnMeShot listening`
   - `-inlyFocusOnMeShot wrapup`
   - `-inlyFocusOnMeShot crisis`
   - `-inlyFocusOnMeShot unavailable`
3. Stills go to `/workspace/inly/ui/focusonme/` on the box.
4. Shut the simulator down if this item booted it, and delete this item's DerivedData so at least 4 GB stays free.

A real microphone test in the simulator (if the Mac mic is allowed) should: show the intro once, start listening, keep the mini bar while switching tabs, stop, show notes, delete audio when Keep is off. If on-device speech is not installed in the simulator, the unavailable card should appear instead of a network fallback.

### Device build (no install)

A device `ARCHS=arm64` Admin build may be run later as part of the one big push. **Do not install** on UDID `00008110-00087966267A401E` and do not push this item to Inly Admin on the phone until that combined push.

---

## Build and verification log

- Unit tests: FocusOnMeNotesTests, all passed (17 Nov 2026, about 7:06 PM America/New_York). Crisis-first behavior, sourced notes, quiet-when-empty, next-step rules, directive dropping, and the Suicide Squad exception all checked out.
- Simulator Admin build: two attempts against the already-booted iPhone 18 Pro simulator, separate DerivedData `/tmp/inly-focusonme-dd`, no signing. Both failed in InlyAdminWidgets on Swift concurrency in the shared Live Activity files (`postEnd()` was MainActor-isolated; `CFString` was not Sendable). Those are fixed (`nonisolated` Darwin post using a `String` name). The official `InlySICoreHooks.focusOnMeNotes` hook is now wired so this feature does not create a second core store.
- A third simulator build was **not** started. The Mac was down around 2–3.5 GB free; after deleting only this item's DerivedData and temp files, about 5.4 GB was free, which is still not enough to rebuild Admin + MLX and keep 4 GB free. Stills were not captured. `/workspace/inly/ui/focusonme/` was not written.
- Device install: skipped, per the one-big-push rule. Nothing was pushed to Inly Admin on the phone.
- CompanionView: this item only added three small Admin-only entry points (more menu, debug popover, attachment tray). Those closures were folded into one `startFocusOnMe()` helper so they do not add type-check weight. The heavier Admin type-check load in that file is from other items (Live picture host, shaped answers, source footnotes), not from Focus on me.
