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
            .onChange(of: scenePhase, initial: true) { _, phase in
                lock.scenePhaseChanged(phase)
            }
            #if DEBUG
            .modifier(DebugDynamicType())
            #endif
        }
        .modelContainer(InlyStore.container)
    }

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
