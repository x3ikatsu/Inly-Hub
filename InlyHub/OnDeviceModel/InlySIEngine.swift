// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Engine choice for Inly SI, public app and Inly Admin:
//   Foundation Models where Apple Intelligence is ready  ->  bundled Inly SI model + "I'm unsure" gate (e.g. iPhone 14)
//   ->  Basic as the fallback: low power, heat, tight memory, the model failed to load, or the Simulator.
// The model ships inside the app (Qwen3-1.7B 4-bit, Apache-2.0). Never downloaded; nothing leaves the phone.
// Crisis flow, the racism rule and the reply screen always run before and after the model (InlySIUnsureGate).

import Foundation
import UIKit
import os

@MainActor
enum InlySIEngine {
    /// Free memory the app must have before loading the model (~0.95 GB resident, ~1.25 GB peak while writing).
    static let minAvailableBytes: UInt64 = 1_600 * 1_024 * 1_024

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

    static func mlxStats() -> EngineStats {
        let ok = canRun
        return EngineStats(available: ok, latencyMs: 1_500, failureRate: 0, bundled: isBundled)
    }

    /// Foundation Models first; the bundled model + gate when it isn't available; Basic under load or as the last resort.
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

/// Load flag readable from the main actor without awaiting the engine actor.
@MainActor
enum InlySIEngineCoreState {
    static var loaded = false
}
