// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unified Performance & Rendering switch for Inly Hub (Settings -> Performance -> "Use hardware acceleration").
// Flipping this shifts EVERYTHING across performance and rendering live with zero restart:
//   - Metal GPU shaders & prewarm (MetalWarmup, LivingArt, InlyLogoMorph, BloodbookMetal, BBSIMetalView)
//   - Display frame pacing (FramePace: 120/80 Hz ProMotion vs 60/30 Hz power-saving)
//   - Quality governor, drawable scale, volumetric passes, and 3D point-cloud dot budget
//   - On-device ML compute routing (GPU + ANE + CPU vs CPU-only)

import Foundation
import Metal
import Observation

public extension Notification.Name {
    static let inlyHardwareAccelerationChanged = Notification.Name("inlyHardwareAccelerationChanged")
}

public nonisolated enum InlyMLComputeMode: String, Codable, Equatable, Sendable {
    /// Full hardware acceleration: GPU + Apple Neural Engine + CPU.
    case allAvailable
    /// Software fallback: CPU only, zero GPU/ANE allocation.
    case cpuOnly
}

/// Complete performance and rendering profile driven by Settings -> Performance -> "Use hardware acceleration".
public nonisolated struct InlyPerformanceProfile: Equatable, Sendable {
    public let hardwareAccelerated: Bool
    public let metalEnabled: Bool
    public let useGPUShaders: Bool
    public let preferredInteractiveFPS: Int
    public let preferredRestingFPS: Int
    public let metalDrawableScaleMultiplier: Double
    public let pointCloudBudgetScale: Double
    public let enableVolumetricEffects: Bool
    public let enableBackgroundShaderPrewarm: Bool
    public let mlComputeMode: InlyMLComputeMode

    public static let hardwareAcceleratedProfile = InlyPerformanceProfile(
        hardwareAccelerated: true,
        metalEnabled: true,
        useGPUShaders: true,
        preferredInteractiveFPS: 120,
        preferredRestingFPS: 80,
        metalDrawableScaleMultiplier: 1.0,
        pointCloudBudgetScale: 1.0,
        enableVolumetricEffects: true,
        enableBackgroundShaderPrewarm: true,
        mlComputeMode: .allAvailable
    )

    public static let softwareFallbackProfile = InlyPerformanceProfile(
        hardwareAccelerated: false,
        metalEnabled: false,
        useGPUShaders: false,
        preferredInteractiveFPS: 60,
        preferredRestingFPS: 30,
        metalDrawableScaleMultiplier: 0.5,
        pointCloudBudgetScale: 0.25,
        enableVolumetricEffects: false,
        enableBackgroundShaderPrewarm: false,
        mlComputeMode: .cpuOnly
    )
}

@Observable
@MainActor
public final class InlyHardwareAcceleration {
    public static let shared = InlyHardwareAcceleration()

    /// Stored preference (default: true). Updating persists immediately and shifts every active renderer & frame pacer live.
    public var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: InlySettingsKey.hardwareAcceleration.rawValue)
            if isEnabled {
                MetalWarmup.prewarm()
            }
            FramePace.shared.applyHardwareAccelerationProfile()
            NotificationCenter.default.post(name: .inlyHardwareAccelerationChanged, object: isEnabled)
        }
    }

    public var profile: InlyPerformanceProfile {
        isEnabled ? .hardwareAcceleratedProfile : .softwareFallbackProfile
    }

    private init() {
        self.isEnabled = Self.readStoredFlag()
    }

    /// Nonisolated read for Metal draw loops, frame pacing, and off-main warmup tasks.
    public nonisolated static var isEnabledOnDevice: Bool {
        readStoredFlag()
    }

    /// Nonisolated snapshot of the full performance & rendering profile.
    public nonisolated static var currentProfile: InlyPerformanceProfile {
        isEnabledOnDevice ? .hardwareAcceleratedProfile : .softwareFallbackProfile
    }

    /// True only when the user allows hardware acceleration AND this device exposes a Metal GPU.
    public nonisolated static var effectiveMetalEnabled: Bool {
        isEnabledOnDevice && MTLCreateSystemDefaultDevice() != nil
    }

    public nonisolated static func readStoredFlag(defaults: UserDefaults = .standard) -> Bool {
        let key = InlySettingsKey.hardwareAcceleration.rawValue
        if defaults.object(forKey: key) == nil {
            return true
        }
        return defaults.bool(forKey: key)
    }

    public func reloadFromDefaults() {
        let stored = Self.readStoredFlag()
        if isEnabled != stored {
            isEnabled = stored
        }
    }
}
