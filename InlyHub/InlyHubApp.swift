// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftData
import SwiftUI
import UIKit

@main
struct InlyHubApp: App {
    /// Chosen synchronously from UserDefaults before the first frame, so the feed
    /// is never mounted under the splash / walkthrough / profile gate.
    @State private var entered = InlyHubApp.startsInHub
    @State private var lock = DeviceLock()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        _ = LaunchClock.start
        LaunchClock.mark("app init")
        MetalWarmup.prewarm()
        HangProbe.install()
        InlyFileProtection.protectStores()
        #if !INLY_ADMIN
        checkBundledModelOnce()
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
        // Big push (19 Nov): on-device Granite bench, only when launched with INLY_DEVICE_BENCH=1 / -inlyDeviceBench.
        Task { @MainActor in AdminDeviceBench.startIfRequested() }
        Task { @MainActor in InlyAdaptiveRed.install() }
        #endif
    }

    var body: some Scene {
        WindowGroup {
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
                    Task { @MainActor in
                        let context = InlyStore.container.mainContext
                        InlyForgottenPurge.run(in: context)
                        await InlyHubBackup.restoreIfNeeded(in: context)
                        InlyBackupUI.shared.refresh()
                    }
                }
                #endif
                #if INLY_ADMIN
                // Heavy-run Live Activity: any foreground is a chance to start or renew it (HeavyRunKeeper).
                if phase == .active { TestRunLiveController.shared.kick() }
                #endif
            }
            #if DEBUG
            .modifier(DebugDynamicType())
            #endif
        }
        .modelContainer(InlyStore.container)
    }

    #if !INLY_ADMIN
    /// One provenance check per launch, including the simulator, where the MLX loader never runs.
    private static var didCheckBundledModel = false
    private static func checkBundledModelOnce() {
        guard !didCheckBundledModel else { return }
        didCheckBundledModel = true
        InlySIEngine.logIfModelWillNotLoad()
        guard let u = InlySIModelBundle.url else { return }
        Task.detached(priority: .utility) {
            _ = await InlySIGraniteDense.adapterToApply(in: u)
        }
    }
    #endif

    /// The hub (feed) only appears after LaunchView finishes — never on the first frame.
    /// `-inlySkipLaunch YES` is a screenshot hook that jumps straight to the hub.
    private static var startsInHub: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "inlySkipLaunch")
        #else
        false
        #endif
    }
}

#if DEBUG
/// Screenshot hook: `-inlyDynamicType xxxL` or `AX3`.
private struct DebugDynamicType: ViewModifier {
    func body(content: Content) -> some View {
        switch UserDefaults.standard.string(forKey: "inlyDynamicType")?.lowercased() {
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
