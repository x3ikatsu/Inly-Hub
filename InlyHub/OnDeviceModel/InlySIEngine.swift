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

    /// True only after a pinned bundle has been checked. The check does not block this read.
    static var canRun: Bool { false }

    /// Starts the one load-time check if it has not run. Returns the model only when that check already passed.
    /// A missing bundle, a missing hash, or a mismatch stays on built-in replies. This does not wait.
    static func makeModel() -> (any CompanionModel)? {
        #if !INLY_ADMIN
        InlySIModelGate.startOnce()
        return InlySIModelGate.companion()
        #else
        return nil
        #endif
    }

    /// Admin routing helper. Chat stays on built-in replies.
    static func pick(_ context: RouteContext) -> RouteChoice {
        EngineRouter.pick(context)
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
