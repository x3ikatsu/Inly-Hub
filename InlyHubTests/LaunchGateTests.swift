// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Launch gate: the walkthrough shows once, Inly SI's first-use page is separate, and a Sign in with Apple cancel is quiet.

import Foundation
import XCTest
@testable import InlyHub

nonisolated final class LaunchGateTests: XCTestCase {
    func testWalkthroughShowsOnce() {
        let suite = "inly.launch.gate.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        XCTAssertNotNil(defaults)
        guard let defaults else { return }
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(InlyOnboardingMemory.opening(defaults), .firstRun)
        InlyOnboardingMemory.markShown(defaults)
        XCTAssertEqual(InlyOnboardingMemory.opening(defaults), .returning)
        defaults.removeObject(forKey: InlyOnboardingMemory.legacyNameKey)
        XCTAssertEqual(InlyOnboardingMemory.opening(defaults), .returning)

        defaults.removePersistentDomain(forName: suite)
        XCTAssertEqual(InlyOnboardingMemory.opening(defaults), .firstRun)
        defaults.set("Ry", forKey: InlyOnboardingMemory.legacyNameKey)
        XCTAssertEqual(InlyOnboardingMemory.opening(defaults), .returning)
        defaults.removeObject(forKey: InlyOnboardingMemory.legacyNameKey)
        XCTAssertEqual(InlyOnboardingMemory.opening(defaults), .returning)
    }

    func testInlySIFirstUseIsASeparateGate() {
        let suite = "inly.si.gate.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        XCTAssertNotNil(defaults)
        guard let defaults else { return }
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertTrue(InlySIIntroMemory.shouldShow(defaults))
        InlySIIntroMemory.markShown(defaults)
        XCTAssertFalse(InlySIIntroMemory.shouldShow(defaults))
        XCTAssertNotEqual(InlySIIntroMemory.seenKey, InlyOnboardingMemory.seenKey)
        defaults.removePersistentDomain(forName: suite)
        XCTAssertTrue(InlySIIntroMemory.shouldShow(defaults))
        let withHealth = InlySISuggestions.chips(healthSummaryAvailable: true).map(\.title)
        let without = InlySISuggestions.chips(healthSummaryAvailable: false).map(\.title)
        XCTAssertEqual(withHealth.count, 4)
        XCTAssertTrue(withHealth.contains("Summarize my day"))
        XCTAssertEqual(without.count, 3)
        XCTAssertFalse(without.contains("Summarize my day"))
    }

    func testSignInWithAppleCancelIsNotAFailure() {
        let domain = InlyAppleSignInOutcome.authorizationDomain
        XCTAssertEqual(InlyAppleSignInOutcome.classify(domain: domain, code: 1001), .canceled)
        XCTAssertNil(InlyAppleSignInOutcome.canceled.title)
        XCTAssertEqual(InlyAppleSignInOutcome.classify(domain: domain, code: 1000), .unavailable)
        XCTAssertEqual(InlyAppleSignInOutcome.classify(domain: domain, code: 1003), .unavailable)
        XCTAssertEqual(InlyAppleSignInOutcome.classify(domain: domain, code: 1004), .failed)
        XCTAssertEqual(InlyAppleSignInOutcome.classify(domain: domain, code: 1002), .failed)
        XCTAssertEqual(InlyAppleSignInOutcome.classify(domain: NSURLErrorDomain, code: -1009), .failed)
        let error = NSError(domain: domain, code: 1001)
        XCTAssertEqual(InlyAppleSignInOutcome.classify(error), .canceled)
        XCTAssertNotNil(InlyAppleSignInOutcome.unavailable.title)
        XCTAssertNotNil(InlyAppleSignInOutcome.failed.detail)
    }

    func testIntroHoldsForSixSeconds() {
        XCTAssertEqual(InlyIntroTiming.totalSeconds, 6.0)
        XCTAssertLessThan(InlyIntroTiming.fadeSeconds, InlyIntroTiming.totalSeconds)
    }
}
