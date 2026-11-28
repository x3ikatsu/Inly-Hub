// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public availability gate. Basic answers when the model does not load.
// IBM Granite 4.0 Micro weights, when present, live in InlySIModel.bundle and are not in this repo.
// Crisis flow, the racism rule and the reply screen always run before and after the model (InlySIUnsureGate).

import Foundation
import UIKit
import os

@MainActor
enum InlySIEngine {
    /// Free memory the app must have before loading the model (~0.95 GB resident, ~1.25 GB peak while writing).
    static let minAvailableBytes: UInt64 = 1_600 * 1_024 * 1_024
    nonisolated static let log = Logger(subsystem: "com.inly.hub", category: "InlySI")

    /// Set when loading failed or the system warned about memory; Basic answers for the rest of this launch.
    private(set) static var disabledReason: String?
    private static var observing = false

    static var isBundled: Bool {
        #if targetEnvironment(simulator)
        return false   // MLX needs Metal GPU features the iOS Simulator doesn't have.
        #elseif canImport(MLX)
        return InlySIEngineCore.isBundled
        #else
        return false
        #endif
    }

    static var availableBytes: UInt64 {
        #if targetEnvironment(simulator)
        return UInt64.max
        #else
        return UInt64(os_proc_available_memory())
        #endif
    }

    /// True when the model is in the app, nothing disabled it, and there is room to load it now.
    static var canRun: Bool {
        guard isBundled, disabledReason == nil else { return false }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return false }
        if InlySIEngineCoreState.loaded { return true }
        return availableBytes >= minAvailableBytes
    }

    static func makeModel() -> (any CompanionModel)? {
        observeMemoryWarnings()
        #if canImport(MLX) && !targetEnvironment(simulator)
        if canRun { return InlySIMLXCompanion() }
        #endif
        return nil
    }

    /// One line when this launch will not load the weights. Reasons: simulator, low-power, memory, not-bundled.
    static func logIfModelWillNotLoad() {
        #if !INLY_ADMIN
        let simulator: Bool
        #if targetEnvironment(simulator)
        simulator = true
        #else
        simulator = false
        #endif
        let memoryTight = (disabledReason?.localizedCaseInsensitiveContains("memory") == true)
            || (!simulator && availableBytes < minAvailableBytes)
        guard let reason = InlySIModelProvenance.loadSkipReason(
            simulator: simulator,
            bundled: isBundled,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            memoryTight: memoryTight
        ) else { return }
        InlySIModelProvenance.noteModelDidNotLoad(reason)
        #endif
    }

    static func mlxStats() -> EngineStats {
        let ok = canRun
        return EngineStats(available: ok, latencyMs: 1_500, failureRate: 0, bundled: isBundled)
    }

    /// Admin routing helper. Public chat uses makeModel, then Basic.
    static func pick(_ context: RouteContext) -> RouteChoice {
        let base = EngineRouter.pick(context)
        if base.engine == .foundationModels { return base }
        let underLoad = context.lowPower || context.thermal == .serious || context.thermal == .critical
        if !context.foundation.available, context.mlx.available, context.mlx.bundled, !underLoad {
            return RouteChoice(engine: .mlx, reason: "Foundation Models unavailable; bundled Inly SI model with unsure gate", fallback: .basic)
        }
        return base
    }

    /// Called when the model can't load: Basic takes over for this launch.
    static func disable(_ reason: String) {
        disabledReason = reason
        logIfModelWillNotLoad()
        #if canImport(MLX) && !targetEnvironment(simulator)
        Task.detached { await InlySIEngineCore.shared.unload() }
        #endif
    }

    private static func observeMemoryWarnings() {
        guard !observing else { return }
        observing = true
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { disable("memory warning") }
        }
    }
}

extension Notification.Name {
    /// Posted when the on-device model becomes available or pauses, so chat can pick Basic or Inly SI again.
    static let inlySIAvailabilityChanged = Notification.Name("inly.si.availabilityChanged")
}

/// Load flag readable from the main actor without awaiting the engine actor.
@MainActor
enum InlySIEngineCoreState {
    static var loaded = false
}
