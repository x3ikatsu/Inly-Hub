// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public chat uses built-in replies. No on-device model ships in this build.
// Crisis flow, the racism rule and the reply screen always run before and after a reply (InlySIUnsureGate).

import Foundation
import UIKit
import os

@MainActor
enum InlySIEngine {
    /// Kept so older call sites compile. No model is loaded in this build.
    static let minAvailableBytes: UInt64 = 1_600 * 1_024 * 1_024
    nonisolated static let log = Logger(subsystem: "com.inly.hub", category: "InlySI")

    private(set) static var disabledReason: String?

    static var isBundled: Bool { false }

    static var availableBytes: UInt64 {
        #if targetEnvironment(simulator)
        return UInt64.max
        #else
        return UInt64(os_proc_available_memory())
        #endif
    }

    /// No on-device model ships, so chat stays on built-in replies.
    static var canRun: Bool { false }

    static func makeModel() -> (any CompanionModel)? {
        nil
    }

    static func mlxStats() -> EngineStats {
        EngineStats(available: false, latencyMs: 0, failureRate: 0, bundled: false)
    }

    /// Admin routing helper. Public chat uses makeModel, then built-in replies.
    static func pick(_ context: RouteContext) -> RouteChoice {
        let base = EngineRouter.pick(context)
        if base.engine == .foundationModels { return base }
        return base
    }

    static func disable(_ reason: String) {
        disabledReason = reason
    }
}

extension Notification.Name {
    static let inlySIAvailabilityChanged = Notification.Name("inly.si.availabilityChanged")
}

/// Load flag readable from the main actor. Stays false: no on-device model is loaded.
@MainActor
enum InlySIEngineCoreState {
    static var loaded = false
}
