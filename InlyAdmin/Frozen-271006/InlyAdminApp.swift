// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin: Ry's private build. Not for the App Store, TestFlight or any public download.

import SwiftData
import SwiftUI

@main
struct InlyAdminApp: App {
    @State private var entered = InlyAdminApp.skipLaunch
    @State private var lock = DeviceLock()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack {
                // The launch film waits for the first unlock; after that the gate only covers the app.
                if lock.everUnlocked {
                    Group {
                        if entered {
                            HubRootView()
                                .overlay(alignment: .topLeading) {
                                    // Inly SI · Admin: change requests for the public app (admin build only).
                                    AdminPipelineEntry()
                                        .padding(.leading, 16)
                                        .padding(.top, 2)
                                }
                        } else {
                            LaunchView { entered = true }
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
        }
        .modelContainer(InlyStore.container)
    }

    /// Debug builds only: `-inlySkipLaunch YES` opens straight into the hub (used for simulator screenshots).
    private static var skipLaunch: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "inlySkipLaunch")
        #else
        false
        #endif
    }
}
