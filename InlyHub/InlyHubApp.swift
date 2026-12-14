// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftData
import SwiftUI
import UIKit

@main
struct InlyHubApp: App {
    /// Chosen synchronously from UserDefaults before the first frame, so the feed
    /// is never mounted under the splash / onboarding / profile gate.
    @State private var entered = InlyHubApp.startsInHub
    @State private var lock = DeviceLock()
    @Environment(\.scenePhase) private var scenePhase
    #if !INLY_ADMIN
    /// h3r-tab-redo: the app stays portrait; only the H3r preview's full-screen player turns landscape.
    @UIApplicationDelegateAdaptor(InlyOrientationDelegate.self) private var orientationDelegate
    #endif

    init() {
        _ = LaunchClock.start
        LaunchClock.mark("app init")
        MetalWarmup.prewarm()
        HangProbe.install()
        InlyFileProtection.protectStores()
        #if !INLY_ADMIN
        // home-fix: Inter Tight before the first frame (Font.inly draws it).
        InlyTypeface.registerOnce()
        InlyComsecRuntime.installOnLaunch()
        // Before anything reads Settings › Access or opens a connection: Photos' new default (existing users keep
        // theirs) and the privacy relay for new users (GB-48).
        InlyAccessStore.settlePhotosDefault()
        InlyRelayProxy.enrollOnLaunch()
        #endif
        Task { @MainActor in BugWatchRuntime.shared.install() }
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                CalmSession.shared.end()
                #if INLY_ADMIN
                FocusOnMeSession.shared.abandonForTermination()
                #endif
            }
        }
        Task { @MainActor in await CalmSession.shared.reap() }
        WorkFocusMonitor.install()
        #if INLY_ADMIN
        AdminProactiveRuntime.install()
        FocusOnMeSession.shared.install()
        // Admin bench, only when launched with INLY_DEVICE_BENCH=1 / -inlyDeviceBench.
        Task { @MainActor in AdminDeviceBench.startIfRequested() }
        Task { @MainActor in InlyAdaptiveRed.install() }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG && !INLY_ADMIN
            // Film and stills: `-InlyDemoSuggest`, `-InlyDemoSuggest hold`, `-InlyDemoSuggest dismiss`.
            if InlySuggestDemoLaunch.mode != .off {
                InlySuggestDemoView(mode: InlySuggestDemoLaunch.mode)
                    .preferredColorScheme(.dark)
            } else {
                hubWindow
            }
            #else
            hubWindow
            #endif
        }
        .modelContainer(InlyStore.container)
    }

    /// The real hub. The suggest demo replaces this whole window in DEBUG so the lock gate cannot cover a screenshot.
    @ViewBuilder
    private var hubWindow: some View {
        ZStack {
            if lock.everUnlocked {
                if entered {
                    HubRootView()
                } else {
                    LaunchView {
                        NotificationCenter.default.post(name: HubLaunch.didEnter, object: nil)
                        entered = true
                    }
                }
            }
            if !lock.unlocked {
                LockGate(lock: lock)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: lock.unlocked)
        .preferredColorScheme(.dark)
        #if !INLY_ADMIN
        .tint(Color(hubHex: 0x690008))   // carets and controls in Inly Red, never system blue
        #endif
        #if !INLY_ADMIN
        .inlyPrivacyCurtain(enabled: lock.unlocked)
        .modifier(InlyBackupSheets(allowed: lock.unlocked))
        #endif
        .onChange(of: scenePhase, initial: true) { _, phase in
            lock.scenePhaseChanged(phase)
            #if !INLY_ADMIN
            InlyComsecRuntime.sceneChanged(phase)
            if phase == .background {
                InlyVault.dropCachedKey()
                Task { @MainActor in
                    await InlyHubBackup.backupNow(in: InlyStore.container.mainContext)
                }
            } else if phase == .active {
                InlyAppSessionClock.startIfNeeded()
                Task { @MainActor in
                    let context = InlyStore.container.mainContext
                    InlyForgottenPurge.run(in: context)
                    #if INLY_ZOEY_CHAT
                    // A forget owed to SQLite or the iCloud copy finishes first, awaited, and a restore is held back while
                    // the iCloud purge is still owed: a first-run restore must never bring the stale copy back.
                    await InlyMindMemoryLaunch.run(
                        purge: { await InlyMindMemoryVault.finishPendingAndWait() },
                        purgeStillOwed: { InlyHubBackup.pendingMemoryPurge },
                        restore: { await InlyHubBackup.restoreIfNeeded(in: context) }
                    )
                    #else
                    await InlyHubBackup.restoreIfNeeded(in: context)
                    #endif
                    InlyBackupUI.shared.refresh()
                }
            }
            #endif
            #if INLY_ADMIN
            // Heavy-run Live Activity: any foreground is a chance to start or renew it (HeavyRunKeeper).
            if phase == .active { TestRunLiveController.shared.kick() }
            if phase == .active { InlyMindMemoryVault.finishPending() }   // a forget owed to SQLite finishes on launch
            #endif
        }
        #if DEBUG
        .modifier(DebugDynamicType())
        #endif
    }

    /// The hub (feed) only appears after LaunchView finishes — never on the first frame.
    /// `-inlySkipLaunch YES` is a screenshot hook that jumps straight to the hub.
    private static var startsInHub: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: InlySettingsKey.skipLaunch.rawValue)
        #else
        false
        #endif
    }
}

#if DEBUG
/// Screenshot hook: `-inlyDynamicType xxxL` or `AX3`.
private struct DebugDynamicType: ViewModifier {
    func body(content: Content) -> some View {
        switch UserDefaults.standard.string(forKey: InlySettingsKey.dynamicType.rawValue)?.lowercased() {
        case "xxxl", "xxxlarge":
            content.environment(\.dynamicTypeSize, .xxxLarge)
        case "ax3", "accessibility3":
            content.environment(\.dynamicTypeSize, .accessibility3)
        default:
            content
        }
    }
}
#endif
