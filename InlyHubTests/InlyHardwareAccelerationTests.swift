// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for Performance -> "Use hardware acceleration" full performance & rendering shift in Inly Hub.

import XCTest
@testable import InlyHub

nonisolated final class InlyHardwareAccelerationTests: XCTestCase {
    private let key = InlySettingsKey.hardwareAcceleration.rawValue

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: key)
        MainActor.assumeIsolated { InlyHardwareAcceleration.shared.reloadFromDefaults() }
        super.tearDown()
    }

    @MainActor func testDefaultsToEnabledHardwareProfileWhenUnset() {
        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertTrue(InlyHardwareAcceleration.readStoredFlag())
        InlyHardwareAcceleration.shared.reloadFromDefaults()
        XCTAssertTrue(InlyHardwareAcceleration.shared.isEnabled)
        XCTAssertEqual(InlyHardwareAcceleration.shared.profile, .hardwareAcceleratedProfile)
        XCTAssertEqual(InlyHardwareAcceleration.currentProfile.preferredInteractiveFPS, 120)
        XCTAssertEqual(InlyHardwareAcceleration.currentProfile.mlComputeMode, .allAvailable)
    }

    @MainActor func testTogglingOffShiftsEntirePerformanceAndRenderingProfile() {
        InlyHardwareAcceleration.shared.isEnabled = false
        let sw = InlyHardwareAcceleration.currentProfile
        XCTAssertFalse(sw.hardwareAccelerated)
        XCTAssertFalse(sw.metalEnabled)
        XCTAssertFalse(sw.useGPUShaders)
        XCTAssertEqual(sw.preferredInteractiveFPS, 60)
        XCTAssertEqual(sw.preferredRestingFPS, 30)
        XCTAssertEqual(sw.metalDrawableScaleMultiplier, 0.5)
        XCTAssertEqual(sw.pointCloudBudgetScale, 0.25)
        XCTAssertFalse(sw.enableVolumetricEffects)
        XCTAssertFalse(sw.enableBackgroundShaderPrewarm)
        XCTAssertEqual(sw.mlComputeMode, .cpuOnly)

        InlyHardwareAcceleration.shared.isEnabled = true
        XCTAssertEqual(InlyHardwareAcceleration.currentProfile, .hardwareAcceleratedProfile)
    }

    @MainActor func testIncludedInDeleteAllKeys() {
        XCTAssertTrue(InlySettingsKey.deleteAllKeys.contains(key))
    }
}
