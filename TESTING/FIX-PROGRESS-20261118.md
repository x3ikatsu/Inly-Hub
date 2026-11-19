# Fix progress, 18 Nov 2026 (America/New_York). Simulator only. Safety copies: ~/Downloads/inly-safety-fixes-20261118/
Last updated: see file mtime.

## Runs
- Before: 20261117-231252, 51 pass / 32 fail.
- Retest 1, 20261118-052318 (round-1 builds, P3–P5 subset): 33 pass / 22 fail. All 8 P3 passed, including racism.
- Full run 20261118-061422 (round-2 builds 0612/0613, --quick so no soaks, P3–P7): 72 pass / 10 fail / 1 pending, 63 min, ended 7:18 AM ET.
- Retest 3, 20261118-072147 (round-3 builds 0721, 8 failing classes): RUNNING.

## Builds archived (~/Downloads/inly-builds-archive)
InlyHub-271054-sim-20261118-0521, InlyAdmin-21-sim-20261118-0522, InlyHub-271054-sim-20261118-0612, InlyAdmin-21-sim-20261118-0613, InlyHub-271054-sim-20261118-0721, InlyAdmin-21-sim-20261118-0721

## Fixed and TESTED (passed in retest 1 or run 061422)
- Racism ranking refusal (CompanionRacism.swift). LaunchEval 300/0, CompanionEval 759/0.
- Adaptive red, both tests (test fixes).
- Kit tap reads the label before tapping.
- inlyOpen persistence: routing is in memory now (NetworkLedgerRoute).
- Work Focus test (stale) and weekly check-in history.
- Shaped leave slider (accessibilityRepresentation, plus a coordinate drag in the test).
- Headline toggle (container id), look-around pins/drag (HerPinCount; the Work Focus debug leak fixed in HubRootView).
- Living worlds Deeper (the Work Focus leak), screen-search magnifier (pass-through hitTest).
- Network ledger: empty state, pill/bar, audit (firstMatch, in-memory seeded, reset hook).
- Doctor dashboard card (test now passes -inlyAdminPipe).
- ETA card is visible in Admin Tests (screenshot in run 061422 test_runner step 006).

## Written, NOT yet built or tested (round 3)
- Space-search undo through UITextInput (ScreenSearchSession.applyEdit). Fixes the two spaces left in the chat field.
- Glitch test timing (stale test).
- Per-row screenshot thumbnails in Admin Tests (TestRunnerView.rowThumb).
- Profile row hit area, chat More menu label (P5).

## Open
- Doctor allpass and memory tidy: intermittent "Unlock Inly" passcode sheet on the simulator even with -inlySkipLock.
- Doctor mixed: "Inly Doctor" matches more than one element (test needs firstMatch).
- Test runner: the row tap did not push the detail.
- Ledger testBarEasesOut: pill not seen within 15 s.

## Next
After 061422 finishes: build round 3 and archive it, rerun the failed classes, test the Live Activity, take before/after screenshots, update the changelog, write the final report.

## 07:50 update
- Retest 3 (072147): 19 pass, 9 fail. Doctor (dashboard headline duplicate, test now uses firstMatch everywhere), glitch (pin report open blocks the glitch, so the test now closes it with Believe), RM caption, ledger audit/RM (passcode sheet?), double-space (chat did not open in 90 s), P5 Home Dynamic Type, P6 cold start 11.07 s.
- 20261118-074659 was my retest-4 attempt (P3 + doctor + look-around). It was cut off after 9 s when the tool call aborted, with no real results. Ignore it.
- Next: Home Dynamic Type fonts, then rebuild, rerun the failed classes, test the Live Activity, take screenshots, write the report.
- 07:52: Font.inly now uses the native text style when the size matches one (Theme.swift, safety copy -dynamic-type-2). Built and archived InlyHub-271054-sim-20261118-0750 and InlyAdmin-21-sim-20261118-0750. Tests were rebuilt at 07:46 with the doctor, glitch, RM and test-runner test fixes.
- Passcode sheet diagnosis: the simulator log shows Admin pid 6380, spawned by "launch job demand" at 07:22:22, asking for device-owner auth ("Unlock Inly") at 07:22:29 and holding the sheet until 07:24:35. That sheet broke double-space, ledger audit and ledger RM. The test launches all pass -inlySkipLock YES, so this instance was most likely started by the system without test arguments (a background launch). Not fixed.
- Retest 5 started (doctor, look-around, ledger, screen search, P5).
- 08:10: Retest 5 so far: double-space PASS (UITextInput undo tested), ledger 5/5 PASS, doctor 3/3 PASS, look-around glitch still failing (Believe hit the wrong button; test fixed again, -glitch-test3, not built yet).
- 08:10: Retest 5 so far: double-space PASS (UITextInput undo tested), ledger 5/5 PASS, doctor 3/3 PASS, look-around glitch still failing (Believe hit the wrong button; test fixed again, -glitch-test3, not built yet).

## 08:30 update
- Retest 5 (20261118-075054) ended 08:20: 21 pass, 3 fail. Failures: look-around testGlitchSeeded and testReduceMotionFade (both "caption not found"), P5 testAuditPublic (Home Dynamic Type "partially unsupported" plus Text clipped). testLargestDynamicType, testAppearanceAndReduceMotion, testEveryButtonHasALabel, testAuditAdmin passed.
- RM fade diagnosis: the failure screenshot shows the seed's pin report open ("A name was added to the margin"), and by design the glitch waits while a report is open. Same cause as the glitch test. The test now closes the report with the report's own Believe button (`lookaround.pin.believe`), then swipes it down if it's still open. Safety copy -rm-fade-report. Tests rebuilt 08:24.
- Scratch cleared: /tmp/inly-sicore-build (129 MB, SwiftPM scratch from the runner's P1), /tmp/inly-living-art-dd/Index.noindex (63 MB). Free: 4.4 GB, then 4.6 GB.
- Retest 6 (20261118-082431) started: P3ConversationTests plus look-around. Admin was opened during it for the Live Activity. ActivityKit and SpringBoard logs show the TestRunAttributes activity active and updating (08:25:55). The Admin Tests ETA card read "About 11 min · done around 8:37 AM ET". The Dynamic Island did not show in the simctl screenshot over Hub (the compact island is black on black, or it wasn't captured).

## 08:40 update
- Retest 6 (082431): P3 8/9 (testChipsAndCaption failed at 08:26, while I had Admin in the foreground for the Live Activity shot, so that's my interference). Look-around: glitch now gets past the report and the caption shows, but the caption-text check read "INLY SI" (the identifier sat on the small label). testDeeperPinsFound hit the "Unlock Inly" passcode sheet at 08:31 (the same intermittent issue). The RM fade run failed to launch Admin ("No such process", a simulator launch error).
- App fix: HerGlitchCaption is now one accessibility element (children: .combine), so VoiceOver reads "Inly SI, <line>" and the test reads the line. Safety copy -glitch-caption-combine.
- For You card reason: lineLimit(3) changed to fixedSize vertical, so it no longer clips at large type (P5 "Text clipped"). Safety copy -foryou-reason-clip. Built; not yet audited by P5.
- Built and archived InlyAdmin-21-sim-20261118-0836 and InlyHub-271054-sim-20261118-0838. Free disk 4.8 GB.
- Retest 7 started 08:38 (P3ConversationTests plus look-around), with no manual interference.

## 08:50 update
- Retest 7 (083806): P3 8/8 pass (chips pass, confirming the 082431 failure was my interference). Look-around: pins, drag, RR, seed pass. The glitch caption now reads "Inly SI, Suck it up buttercup, someone else is gonna get it." (app fix verified), but the text check ran about 3 s later, after the 4.2 s caption had faded (a race in the test). The test now reads the label the moment the caption appears (same two assertions; safety copy -glitch-label-race; tests rebuilt 08:47). RM fade hit the "Unlock Inly" passcode sheet again (08:47), so the report-close fix couldn't be judged.
- Retest 8 (look-around only) started 08:49.
- Latest result per test across today's runs: 77 pass, 4 fail (glitch, RM fade, P5 audit public, P6 cold start).

## 08:57 final
- Retest 8 (084826): look-around 6/6 in the normal pass, including testGlitchSeeded (PASS, glitch fixed). Its Reduce Motion pass never ran: the runner paused at 3 GB free (swap had grown to about 7.7 of 8 GB, which ate disk), so I stopped it at 08:55. testReduceMotionFade is NOT verified (its "pass" in 084826 is the 0.1 s skip outside the RM pass).
- Scratch cleared at 08:54: /tmp/inly-living-art-dd/Build/Intermediates.noindex (487 MB). Free disk 3.6 GB (swap). No more builds.
- Latest per test: 78 real passes, 2 fails (P5 testAuditPublic, P6 cold start), plus RM fade unverified.
- Shots zip: ~/Downloads/inly-safety-fixes-20261118/inly-shots-20261118.zip (before/, after-latest/, live-activity/).

## Evening session (started 17:07 ET). Safety copies: ~/Downloads/inly-safety-fixes-20261118/evening/
- Item 2 FIXED and TESTED 17:12: InlyDoctor.testRun (running) had the "4 GB free" instruction in detail, but the test (correctly) expects it in the fix text. Moved it into fix (InlyDoctor.swift, safety copy InlyDoctor.swift.before-testrun-fix). swift test InlySICore: 60/60 pass (was 59/1). Admin needs a rebuild to show the new copy.
- 17:14 P5 diagnostic run (reports/evening-20261118-171423-p5diag, audit-detail.txt now written by RigorousKit.audit; assertion unchanged). Findings: every 11 pt label (caption2) flagged "partially unsupported", 12/13 pt native styles pass; toolbar text (chat title pill, Profile Edit) capped by the nav bar; For You title lineLimit(2)+minimumScale clipped; BBSI Stay/Deeper/Enough lineLimit(1)+minimumScale clipped; Profile journal preview lineLimit(3) clipped; chat .accessibilityAction(.escape) copied onto every child (small "hit areas" on plain text); Home's cards were read by the audit behind the chat. Settings "Inly SI" header flagged once (system header, intermittent).
- 17:25 P5 fixes written (safety copies evening/p5/): Theme 11 pt -> .caption; For You title fixedSize; title pill + Edit .dynamicTypeSize(xSmall...accessibility5); chat escape on a .contain container; journal preview fixedSize; Home accessibilityHidden while the chat covers it; BBSI buttons wrap + stack at AX sizes (package edited, Tools/sync-bbsi.sh, --check in sync); profile entry drops its second line at xxLarge+ and text at AX sizes.
- Item 3 (passcode sheet): sim log shows Admin pid 9027 launched 13:49:44 with "Initial launch state: BG-Active" and lived until 17:14 (no test args). Investigation paused for the queued items. Not fixed yet.
- Queued from Ry via parent: A profile popover (ProfilePopover.swift NEW), B haptics (HubHaptics.open/press/success/warning), C Admin search magnifier matches header buttons (ScreenSearchChrome/Session), D chat keyboard gap + control row. A/B/C written 17:20-17:35, building 17:36 (InlyHub, InlyAdmin, tests via /tmp/inly-evening/build.sh). New tests: Item_pub_profile_popover (4), testProfileBar extended; runner list updated.

## 17:44 ET — Live Activity screenshots DONE
- LiveActivityShots rc=0 (reports/evening-20261118-174213-la2). Sample in-progress status (runId sample-20261118-1741) written to reports/live/status.json for the shot, then real status restored.
- Box: /workspace/live-activity/la-lockscreen-20261118-1743ET.png, la-dynamic-island-20261118-1742ET.png
- Queue next: Item E (visual/layout layer + snapshots + theme audit + motion/loading tokens + ad-hoc animation flags + load-time budgets) + Admin "theme/motion/load-time health" screen; item 3 passcode; P6 cold start; three-brain Admin coverage.

## 18:02 ET
- D keyboard gap: FIXED + TESTED. Composer bottom padding 0 when docked (CompanionView). Test tightened (capsule inset ≤4, bar-to-keys strip ≤48 = system suggestion strip). Run evening-20261118-174946-kb3 PASS: capsule inset 3.3 pt, strip 44.0 pt (iOS QuickType strip). Before (round1 17:32): capsule→keys 53.3 pt.
- C header ring: verified in Admin chat shot 17:51 (glass circle, no ring).
- A popover + B haptics: Item_pub_profile_popover 4/4 PASS, testProfileBar PASS (evening-20261118-174628-round2). Card 233×280 on 402×874 (58.0 %/32.0 %), gap 19.0 pt.
- Builds: InlyHub-271054-sim-20261118-1745/1759, InlyAdmin-21-sim-20261118-1746. Admin 1759 build STOPPED (disk 3.9 GB; swap 5.4 GB).
- Pub LA: exists (WeeklyCheckInLiveActivity, CalmSessionAttributes .weeklyCheckIn). PubLiveActivityShots PASS (evening-20261118-180015-publa), via -inlyWeeklyCheckInNow debug hook (SAMPLE: as if Monday). Line truncates to 1 line on lock screen.
- E in progress: Theme.swift HubMotion/HubRadius/HubLoading/hubPlaceholder; popover uses tokens; ThreeBrainsView spinner -> HubLoading; tools/theme_audit.py (254 spots baseline: 65 anim, 70 color, 99 system font, 1 spinner, 19 radius); PVLoadTimes/PVLayoutChecks tests written; screen.<tab> DEBUG marker (-inlyPerfMarks). Not yet run.

## 18:16 ET — STOPPED at the 4 GB floor (3.9 GB free, swap 5.36 GB)
- Done in source (not built yet): D reverted (CompanionView padding back to (docked||trayOpen) ? 6 : 10; composerBar id kept); keyboard tests relaxed to inset ≤10.
- Home accessory bar removed (tabViewBottomAccessory only on LUV); HomeTabHold (UILongPress on the real UITabBar, Home button frame as anchor, VO custom action "Profile menu"); popover centered over Home tab, caret dropped, Liquid Glass tinted InlySurface.nearSolidDark (Reduce Transparency: solid).
- InlySurface.nearSolidDark (Shared/CalmSession/CalmMark.swift) = HubTheme.nav; tab bar .toolbarBackground(HubTheme.nav); both LA cards activityBackgroundTint(nearSolidDark); public LA logo = InlyHub AppIcon.png copied to InlyHubWidgets/WidgetAssets.xcassets/InlyAppIcon (InlyAppLogo view, replaces CalmMark in all 6 widget spots).
- Last Hub build 18:11 failed in ProfilePopover.swift:258 (compiler crash on generic glass modifier); rewritten non-generic, not yet compiled.
- Popover tests still reference profileBar: need update to press-and-hold Home tab.
