// Inly Hub suite — iOS-only cases (XCTest / @testable import InlyHub).
// Remodel by section when Zoey evolves. Do not discard past results, logs, or research records.
// After Ry approves the delete list, this file can replace the old InlyHubTests sources in the
// InlyHubTests target. Class names are prefixed so it can sit beside the old files until then.
// Linux-pure lookbook, pin-hunt, opt-in, and online-square checks live in HubSuiteLinuxTests.swift.
import XCTest
@testable import InlyHub

// MARK: - Section: Bloodbook RSI depth (Enough past depth 2)
// Old file: InlyHubTests/BBRsiDepthTests.swift

// trapped in BBRsi.advantages (critic[3], index out of range) via policyRefine. Depths past 2 now count as 2.


nonisolated final class HubSuiteIOSRsiDepthTests: XCTestCase {
    private let deepTurns = [
        BBTurn(depth: 0, action: .deeper), BBTurn(depth: 1, action: .deeper), BBTurn(depth: 2, action: .deeper),
        BBTurn(depth: 3, action: .deeper), BBTurn(depth: 4, action: .stay), BBTurn(depth: 4, action: .enough),
    ]

    @MainActor
    func testEnoughPastDepthTwoDoesNotTrapInEveryStage() {
        for stage in [BBStage.base, .rsr1, .rpr1, .rsr2, .rpr2] {
            var book = BBBook.fresh()
            book.stage = stage
            let next = BBRsi.finish(book, turns: deepTurns, verified: true)
            XCTAssertEqual(next.logits.count, 3)
            XCTAssertEqual(next.critic.count, 3)
            XCTAssertTrue(next.logits.allSatisfy { $0.count == 3 && $0.allSatisfy(\.isFinite) })
            XCTAssertTrue(next.critic.allSatisfy(\.isFinite))
        }
    }

    @MainActor
    func testDeepTurnsTrainTheDeepestRow() {
        var book = BBBook.fresh()
        book.stage = .rsr1
        let next = BBRsi.finish(book, turns: deepTurns, verified: true)
        XCTAssertNotEqual(next.critic[2], book.critic[2])
        XCTAssertEqual(next.stage, .rpr1)
    }

    @MainActor
    func testStayThenEnoughAtSurfaceStillLearns() {
        let next = BBRsi.finish(.fresh(), turns: [BBTurn(depth: 0, action: .stay), BBTurn(depth: 0, action: .enough)], verified: true)
        XCTAssertEqual(next.stage, .rsr1)
    }
}

// MARK: - Section: Bloodbook hunt through the engine (Stay, body, online also in Linux suite)
// Old file: InlyHubTests/BBSIHuntTests.swift

// staying for good, and the proximity curve. Pure rules are also covered in Hub/BBSI/Tests/BBSITests/BBSIHuntTests.


nonisolated final class HubSuiteIOSHuntEngineTests: XCTestCase {
    @MainActor
    private func huntStore(_ name: String = #function) -> BBSIHuntStore {
        let suite = "inlyhub.bbhunt." + name
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return BBSIHuntStore(defaults: d)
    }

    @MainActor
    private func skyStore() -> BBSIStore {
        BBSIStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bbsi-hunt-\(UUID().uuidString)"))
    }

    @MainActor
    private func engine(_ hs: BBSIHuntStore, seed: UInt64 = 4242) -> BBSIFeedEngine {
        BBSIFeedEngine(store: skyStore(), huntStore: hs, seed: seed, audio: false)
    }

    @MainActor
    private func run(_ e: BBSIFeedEngine, frames: Int, from start: Double = 0) -> Double {
        var now = start
        for _ in 0..<frames { now += 1.0 / 60; _ = e.frame(now: now) }
        return now
    }

    @MainActor
    func testThresholdRange() {
        for s in 1...3000 {
            XCTAssertTrue((67...186).contains(BBSIHuntRules.firstPinThreshold(playerSeed: UInt64(s) &* 0x9E37_79B9)))
        }
        let hs = huntStore()
        XCTAssertEqual(hs.firstPinThreshold, hs.firstPinThreshold)   // stable per player
        XCTAssertTrue((67...186).contains(hs.firstPinThreshold))
    }

    @MainActor
    func testFirstPinComesAtThresholdThroughDeeper() {
        let hs = huntStore()
        let t = hs.firstPinThreshold
        let e = engine(hs)
        var now = 0.0
        for d in 1...t {
            e.deeper()
            now = run(e, frames: 3, from: now)
            if d < t { XCTAssertFalse(hs.bodyUnlocked, "no pin before Deeper \(t)") }
        }
        XCTAssertTrue(hs.bodyUnlocked)
        XCTAssertTrue(e.hunt.bookOpen)
        XCTAssertEqual(hs.lifetimeDeepers, t)
    }

    @MainActor
    func testStaySavesThenResumes() {
        let hs = huntStore()
        hs.lifetimeDeepers = hs.firstPinThreshold - 3
        let e = engine(hs)
        _ = run(e, frames: 90)
        e.stay()
        XCTAssertEqual(e.lastStay, .saved)
        XCTAssertNotNil(hs.staySave)
        e.stay()
        XCTAssertEqual(e.lastStay, .resumed)
        XCTAssertNil(hs.staySave)
        XCTAssertGreaterThan(e.hunt.carry, 0)
    }

    @MainActor
    func testBodyPersistsAcrossEnginesAndEnough() {
        let hs = huntStore()
        hs.thresholdOverride = 1
        let e = engine(hs)
        e.deeper()
        _ = run(e, frames: 2)
        XCTAssertTrue(e.hunt.bodyVisible)
        e.enough()
        XCTAssertFalse(e.hunt.bookOpen)
        hs.thresholdOverride = nil
        XCTAssertTrue(engine(hs, seed: 99).hunt.bodyVisible)
    }

    @MainActor
    func testProximityCurveAndTiers() {
        XCTAssertEqual(BBSIHunt.liveProximity(align: 1, lifetimeDeepers: 0, threshold: 100, bodyUnlocked: false, depth: 0), 0)
        XCTAssertLessThanOrEqual(BBSIHunt.liveProximity(align: 1, lifetimeDeepers: 99, threshold: 100, bodyUnlocked: false, depth: 9),
                                 BBSIHuntRules.preFirstCap)
        XCTAssertEqual(BBSIHunt.liveProximity(align: 0, lifetimeDeepers: 100, threshold: 100, bodyUnlocked: false, depth: 0), 1)
        XCTAssertLessThan(BBSIHunt.liveProximity(align: 0.9, lifetimeDeepers: 400, threshold: 100, bodyUnlocked: true, depth: 10),
                          BBSIHuntRules.open)
        let order: [BBSIZoeyTier] = [0.0, 0.2, 0.5, 0.8, 0.95].map { BBSIHuntRules.zoeyTier(proximity: $0, depth: 0) }
        XCTAssertEqual(order, [.none, .far, .close, .superClose, .inYourEar])
        for i in 0...100 { XCTAssertLessThan(BBSIHuntRules.flashHz(proximity: Double(i) / 100, reduce: false), 3) }
    }

    @MainActor
    func testOnlineIsOffAndSendsOnlyASquare() throws {
        XCTAssertFalse(BloodbookOnline.enabled)
        let a = BBOnlineSquare.from(latitude: 40.7128, longitude: -74.0060)
        let b = BBOnlineSquare.from(latitude: 40.7129, longitude: -74.0061)   // ~15 m away
        let far = BBOnlineSquare.from(latitude: 40.80, longitude: -74.0060)   // ~10 km north
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, far)
        let hello = BBOnlineHello(square: a, session: .fresh())
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(hello)) as! [String: Any]
        XCTAssertEqual(Set(json.keys), ["square", "session"])
        XCTAssertNotEqual(BBOnlineSessionID.fresh(), BBOnlineSessionID.fresh())
        XCTAssertEqual(BBPostReach.rings(for: .sameSquare), 0)
        XCTAssertGreaterThan(BBPostReach.rings(for: .confirmed(metres: 0.5)), BBPostReach.rings(for: .confirmed(metres: 5)))
        XCTAssertEqual(a.neighbourhood(rings: 1).count, 9)
    }
}

// MARK: - Section: Bloodbook pin world through the engine (Enough reshuffle)
// Old file: InlyHubTests/BBSIPinTests.swift

nonisolated final class HubSuiteIOSPinEngineTests: XCTestCase {
    private let at = Date(timeIntervalSince1970: 0)

    @MainActor
    private func run(_ e: BBSIFeedEngine, seconds: Double, from start: Double = 0, dt: Double = 1.0 / 60) -> Double {
        var now = start
        let end = start + seconds
        while now < end {
            now += dt
            _ = e.frame(now: now)
        }
        return now
    }

    @MainActor
    private func finish(_ e: BBSIFeedEngine, until mode: BBSIFeedEngine.Mode, from start: Double) -> Double {
        e.enough()
        e.demoSpeed = 50
        var now = start
        var guardCount = 0
        while e.mode != mode, guardCount < 200_000 {
            now += 0.1
            _ = e.frame(now: now)
            guardCount += 1
        }
        return now
    }

    @MainActor
    private func tempStore() -> BBSIStore {
        BBSIStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bbsi-pin-\(UUID().uuidString)"))
    }

    @MainActor
    func testSameSeedSamePinsAndCountChangesAcrossSeeds() {
        let a = BBSIPinWorld.build(seed: 271_058, at: at)
        let b = BBSIPinWorld.build(seed: 271_058, at: at)
        XCTAssertEqual(a.pins.map(\.position), b.pins.map(\.position))
        var counts = Set<Int>()
        for s in 1...200 { counts.insert(BBSIPinWorld.build(seed: UInt64(s), at: at).pins.count) }
        XCTAssertGreaterThanOrEqual(counts.count, 2)
        XCTAssertTrue(counts.isSubset(of: Set(4...6)))
    }

    @MainActor
    func testPublicEnoughReshufflesPinsFromNewSessionSeed() {
        let e = BBSIFeedEngine(store: tempStore(), seed: 4242, audio: false)
        XCTAssertTrue(e.playsOnAfterEnough)
        let before = e.pinWorld.pins.map(\.position)
        XCTAssertEqual(e.pinWorld.seed, 4242)
        var now = run(e, seconds: 2)
        _ = finish(e, until: .forward, from: now)
        XCTAssertEqual(e.mode, .forward)
        XCTAssertNotEqual(e.params.seed, 4242)
        XCTAssertEqual(e.pinWorld.seed, e.params.seed)
        XCTAssertNotEqual(e.pinWorld.pins.map(\.position), before)
        XCTAssertTrue(e.foundPins.isEmpty)
    }

    @MainActor
    func testAdminEnoughLeavesPinsUnchanged() {
        let e = BBSIFeedEngine(store: tempStore(), seed: 4242, audio: false)
        e.playsOnAfterEnough = false
        let before = e.pinWorld.pins.map(\.position)
        var now = run(e, seconds: 2)
        _ = finish(e, until: .closed, from: now)
        XCTAssertEqual(e.mode, .closed)
        XCTAssertEqual(e.params.seed, 4242)
        XCTAssertEqual(e.pinWorld.pins.map(\.position), before)
        XCTAssertEqual(e.pinWorld.seed, 4242)
    }
}

// MARK: - Section: on-device engine routing and retry policy
// Old file: InlyHubTests/EngineRoutingTests.swift

nonisolated final class HubSuiteIOSEngineRoutingTests: XCTestCase {
    @MainActor
    private func context(budget: Int = 8_000) -> RouteContext {
        RouteContext(
            basic: EngineStats(available: true, latencyMs: 12, failureRate: 0),
            thermal: .nominal,
            lowPower: false,
            hasLesson: false,
            remainingBudgetMs: budget
        )
    }

    @MainActor
    func testRetryClassification() {
        XCTAssertEqual(RetryPolicy.classify(.rateLimited), .retryWithDelay)
        XCTAssertEqual(RetryPolicy.classify(.concurrentRequests), .retryWithDelay)
        XCTAssertEqual(RetryPolicy.classify(.timeout), .failOverNow)
        XCTAssertEqual(RetryPolicy.classify(.contextTooLong), .failOverNow)
        XCTAssertEqual(RetryPolicy.classify(.guardrail), .neverRetry)
        XCTAssertEqual(RetryPolicy.classify(.crisis), .neverRetry)
        XCTAssertEqual(RetryPolicy.classify(.cancelled), .neverRetry)
    }

    @MainActor
    func testNeverRetryStopsImmediately() {
        let decision = RetryPolicy.decide(kind: .guardrail, attempt: 0, elapsedMs: 0, jitter: 0)
        XCTAssertEqual(decision.action, .neverRetry)
        XCTAssertEqual(decision.delayMs, 0)
        XCTAssertTrue(decision.stopSignal)
        let turn = RetryPolicy.runTurn(errors: [.crisis], jitter: 0)
        XCTAssertEqual(turn.action, .neverRetry)
        XCTAssertEqual(turn.attempts, 0)
        XCTAssertFalse(turn.recovered)
    }

    @MainActor
    func testProvidedDelayAndTimeBudget() {
        let waited = RetryPolicy.decide(kind: .rateLimited, attempt: 0, elapsedMs: 0, providedDelayMs: 250, jitter: 0)
        XCTAssertEqual(waited.action, .retryWithDelay)
        XCTAssertEqual(waited.delayMs, 250)
        let exhausted = RetryPolicy.decide(kind: .rateLimited, attempt: 0, elapsedMs: RetryPolicy.timeBudgetMs, jitter: 0)
        XCTAssertEqual(exhausted.action, .failOverNow)
        XCTAssertTrue(exhausted.stopSignal)
        let capped = RetryPolicy.decide(kind: .rateLimited, attempt: RetryPolicy.maxRetries, elapsedMs: 0, jitter: 0)
        XCTAssertEqual(capped.action, .failOverNow)
    }

    @MainActor
    func testRouterStaysOnBuiltInReplies() {
        let choice = EngineRouter.pick(context())
        XCTAssertEqual(choice.engine, .basic)
        XCTAssertNil(choice.fallback)
        XCTAssertFalse(EngineRouter.makesNetworkCalls)
        let decision = RetryPolicy.decide(kind: .timeout, attempt: 0, elapsedMs: 0, jitter: 0)
        let failedOver = EngineRouter.failover(from: .basic, decision: decision, context: context())
        XCTAssertEqual(failedOver.engine, .basic)
        XCTAssertTrue(failedOver.withinBudget)
        let outOfBudget = EngineRouter.failover(from: .basic, decision: decision, context: context(budget: -1))
        XCTAssertFalse(outOfBudget.withinBudget)
    }
}

// MARK: - Section: onboarding memory and first-use gates
// Old file: InlyHubTests/InlyOnboardingMemoryTests.swift

import Foundation

nonisolated final class HubSuiteIOSOnboardingTests: XCTestCase {
    func testOnboardingShowsOnce() {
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

// MARK: - Section: real phone erase (simulator only)
// Old file: InlyHubTests/InlyPhoneEraseTests.swift

// A no-op step leaves its store full.

import Foundation
import Security
import SwiftData
import UserNotifications
#if targetEnvironment(simulator)
import UIKit
#endif

#if targetEnvironment(simulator)
nonisolated final class HubSuiteIOSPhoneEraseTests: XCTestCase {
    override func setUp() async throws {
        try XCTSkipUnless(Self.onSimulator, "Inly erase tests run only in the simulator.")
    }

    private static var onSimulator: Bool {
        ProcessInfo.processInfo.environment["SIMULATOR_UDID"] != nil
    }

    func testRealEraseEmptiesPhoneStores() async throws {
        try XCTSkipUnless(Self.onSimulator, "Inly erase tests run only in the simulator.")
        try await Self.seedAndErase()
    }

    @MainActor
    private static func seedAndErase() async throws {
        let context = InlyStore.container.mainContext
        let defaults = UserDefaults.standard
        let keys = [
            InlySettingsKey.seenOpen.rawValue,
            InlySettingsKey.pendingStartCalm.rawValue,
            InlySettingsKey.chatReaction.rawValue,
            InlySettingsKey.agePassed.rawValue,
        ]
        for key in keys { defaults.set("probe", forKey: key) }
        defaults.set(true, forKey: InlySettingsKey.ageStopped.rawValue)

        let account = "inly.erase.probe"
        let service = InlyVault.service
        let secret = Data("probe-secret".utf8)
        let existing: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(existing as CFDictionary)
        var add = existing
        add[kSecValueData as String] = secret
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let added = SecItemAdd(add as CFDictionary, nil)
        // An unsigned simulator build has no keychain entitlement, so the seed
        // cannot land. The erase must report that instead of claiming success.
        let keychainUsable = added == errSecSuccess
        if !keychainUsable {
            XCTAssertEqual(added, errSecMissingEntitlement)
        }

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let file = docs.appendingPathComponent("inly-erase-probe.txt")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        try Data("a journal line that should leave".utf8).write(to: file)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        let importedDir = InlyHubFileTools.filesDirectory()
        try FileManager.default.createDirectory(at: importedDir, withIntermediateDirectories: true)
        let imported = importedDir.appendingPathComponent("inly-erase-import.txt")
        try Data("imported page".utf8).write(to: imported)
        XCTAssertTrue(FileManager.default.fileExists(atPath: imported.path))

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32))
        let image = renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        }
        XCTAssertNotNil(IntroMemory.savePhoto(image))
        XCTAssertTrue(IntroMemory.hasPhoto)

        let journalText = "Can this stay between us?"
        AccessLog.record(.journal, detail: journalText, in: context)
        let chat = ChatSession(title: "probe chat")
        context.insert(chat)
        context.insert(ChatMessage(role: .me, text: "hello from the probe", session: chat.id))
        context.insert(JournalEntry(text: "a probe page", source: .manual))
        try context.save()
        XCTAssertFalse(AccessLog.all(in: context).filter { $0.detail.contains(journalText) }.isEmpty)

        InlyOutboundLog.record(capability: "shazam", purpose: "Identifying this song", host: "shazam.apple.com", allowed: true)
        XCTAssertFalse(InlyOutboundLog.features().isEmpty)

        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = "Erase probe"
        content.body = "This notice should not stay."
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        let request = UNNotificationRequest(identifier: "com.inly.hub.erase-probe", content: content, trigger: trigger)
        var noticeScheduled = false
        do {
            try await center.add(request)
            noticeScheduled = true
        } catch {
            // A fresh simulator can refuse the request. The rest of the erase is still checked.
        }

        let outcome = await InlyLocalWipe.erase(in: context, options: InlyEraseOptions(includeICloud: false))
        if keychainUsable {
            XCTAssertTrue(outcome.failures.isEmpty, "local erase failed: \(outcome.failures.map(\.store))")
        } else {
            let reported = Set(outcome.failures.map(\.store))
            XCTAssertEqual(reported, [InlyDataErase.Store.nameAndBio.rawValue, InlyDataErase.Store.keychain.rawValue])
        }
        XCTAssertEqual(outcome.skipped, [.iCloud])

        for key in keys {
            XCTAssertNil(defaults.object(forKey: key), "\(key) is still stored")
        }
        XCTAssertTrue(defaults.bool(forKey: InlySettingsKey.ageStopped.rawValue))
        if keychainUsable {
            var out: CFTypeRef?
            let status = SecItemCopyMatching(existing as CFDictionary, &out)
            XCTAssertEqual(status, errSecItemNotFound)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: imported.path))
        XCTAssertFalse(IntroMemory.hasPhoto)
        XCTAssertTrue(InlyOutboundLog.features().isEmpty)
        XCTAssertTrue(AccessLog.all(in: context).filter { $0.detail.contains(journalText) }.isEmpty)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<AccessLogEntry>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ChatMessage>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ChatSession>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<JournalEntry>()), 0)
        if noticeScheduled {
            let pending = await center.pendingNotificationRequests()
            XCTAssertFalse(pending.contains { $0.identifier == "com.inly.hub.erase-probe" })
            let delivered = await center.deliveredNotifications()
            XCTAssertFalse(delivered.contains { $0.request.identifier == "com.inly.hub.erase-probe" })
        }
    }
}
#else
nonisolated final class HubSuiteIOSPhoneEraseTests: XCTestCase {
    override func setUp() async throws {
        throw XCTSkip("Inly erase tests run only in the simulator.")
    }

    func testRealEraseEmptiesPhoneStores() throws {
        throw XCTSkip("Inly erase tests run only in the simulator.")
    }
}
#endif

// MARK: - Section: settings keys and delete-all
// Old file: InlyHubTests/InlySettingsKeyTests.swift

import Foundation

nonisolated final class HubSuiteIOSSettingsKeyTests: XCTestCase {
    func testNoDuplicateValues() {
        let values = InlySettingsKey.allCases.map(\.rawValue)
        let dupes = Dictionary(grouping: values, by: { $0 }).filter { $0.value.count > 1 }.map(\.key).sorted()
        XCTAssertEqual(dupes, [], "duplicate UserDefaults values: \(dupes)")
        XCTAssertEqual(Set(values).count, values.count)
        XCTAssertEqual(values.count, InlySettingsKey.allCases.count)
    }

    func testDeleteAllCanEnumerateEveryKey() {
        let enumerated = InlySettingsKey.deleteAllKeys
        let cleared = InlySettingsKey.allCases
            .filter { !InlySettingsKey.preservedOnDelete.contains($0) }
            .map(\.rawValue)
        XCTAssertEqual(enumerated, cleared)
        XCTAssertEqual(Set(enumerated), Set(cleared))
        XCTAssertTrue(enumerated.contains(InlySettingsKey.agePassed.rawValue))
        XCTAssertFalse(enumerated.contains(InlySettingsKey.ageStopped.rawValue))
        for key in InlySettingsKey.allCases where key != .ageStopped {
            XCTAssertTrue(enumerated.contains(key.rawValue), key.rawValue)
        }
        // Keys clearLocalPreferences still names by hand. They have to be in the list it can walk.
        let namedByClearLocalPreferences = [
            "inlyLearningPaused",
            "inlyCurrentSession",
            "inlyLearnedThrough",
            "inly-bb-rsi",
            "inly-bb-seasons",
            "inly-bb-kinds",
            "inly-hand-bb",
            "inly.recentPoems",
        ]
        for key in namedByClearLocalPreferences {
            XCTAssertTrue(enumerated.contains(key), key)
        }
    }

    func testDeleteAllEnumerationClearsEveryStoredKey() {
        let suite = "inly.settings.keys.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        XCTAssertNotNil(defaults)
        guard let defaults else { return }
        defer { defaults.removePersistentDomain(forName: suite) }
        for key in InlySettingsKey.allCases {
            defaults.set("kept", forKey: key.rawValue)
        }
        for stored in InlySettingsKey.deleteAllKeys {
            defaults.removeObject(forKey: stored)
        }
        for key in InlySettingsKey.allCases where key != .ageStopped {
            XCTAssertNil(defaults.object(forKey: key.rawValue), key.rawValue)
        }
        XCTAssertNil(defaults.object(forKey: InlySettingsKey.agePassed.rawValue))
        XCTAssertEqual(defaults.string(forKey: InlySettingsKey.ageStopped.rawValue), "kept")
    }

    func testDeleteAllClearsAgePassedAndKeepsAgeStopped() {
        XCTAssertTrue(InlyDataErase.flagKeys.contains(InlySettingsKey.agePassed.rawValue))
        XCTAssertFalse(InlyDataErase.flagKeys.contains(InlySettingsKey.ageStopped.rawValue))
        XCTAssertTrue(InlySettingsKey.deleteAllKeys.contains(InlySettingsKey.agePassed.rawValue))
        XCTAssertFalse(InlySettingsKey.deleteAllKeys.contains(InlySettingsKey.ageStopped.rawValue))

        var phone = InlyDataErase.seeded()
        XCTAssertEqual(phone.flags[InlySettingsKey.agePassed.rawValue], "1")
        XCTAssertEqual(phone.flags[InlySettingsKey.ageStopped.rawValue], "1")
        let failures = InlyDataErase.eraseAll(&phone)
        XCTAssertTrue(failures.isEmpty)
        XCTAssertNil(phone.flags[InlySettingsKey.agePassed.rawValue])
        XCTAssertEqual(phone.flags[InlySettingsKey.ageStopped.rawValue], "1")
        XCTAssertTrue(InlyDataErase.isEmpty(phone, .flags))
    }

    func testStoredStringsStayByteIdentical() {
        XCTAssertEqual(InlySettingsKey.profileName.rawValue, "inly.profileName")
        XCTAssertEqual(InlySettingsKey.profileBio.rawValue, "inly.profileBio")
        XCTAssertEqual(InlySettingsKey.openRoute.rawValue, "inlyOpen")
        XCTAssertEqual(InlySettingsKey.seenOpen.rawValue, "inly.seenOpen")
        XCTAssertEqual(InlySettingsKey.seenInlySI.rawValue, "inly.seenInlySI")
        XCTAssertEqual(InlySettingsKey.workFocusActive.rawValue, "inly.workFocus.active")
        XCTAssertEqual(InlySettingsKey.bbsiReduceFlashing.rawValue, "bbsi.reduceFlashing")
        XCTAssertEqual(InlySettingsKey.networkLedgerReset.rawValue, "inlyNetworkLedgerReset")
        XCTAssertEqual(InlySettingsKey.accessHealth.rawValue, "inly.access.health")
        XCTAssertEqual(InlySettingsKey.accessPhotos.rawValue, "inly.access.photos")
        XCTAssertEqual(InlySettingsKey.accessCamera.rawValue, "inly.access.camera")
        XCTAssertEqual(InlySettingsKey.accessMicrophone.rawValue, "inly.access.microphone")
        XCTAssertEqual(InlySettingsKey.accessJournal.rawValue, "inly.access.journal")
        XCTAssertEqual(InlySettingsKey.accessPhotosDefaultAskV1.rawValue, "inly.access.photosDefaultAsk.v1")
        XCTAssertEqual(InlySettingsKey.agePassed.rawValue, "inly.agePassed")
        XCTAssertEqual(InlySettingsKey.ageStopped.rawValue, "inly.ageStopped")
        XCTAssertEqual(InlySettingsKey.pendingStartCalm.rawValue, "inly.pendingStartCalm")
        XCTAssertEqual(InlyOnboardingMemory.seenKey, InlySettingsKey.seenOpen.rawValue)
        XCTAssertEqual(InlyOnboardingMemory.legacyNameKey, InlySettingsKey.profileName.rawValue)
        XCTAssertEqual(InlyAgeGate.passKey, InlySettingsKey.agePassed.rawValue)
        XCTAssertEqual(InlyAgeGate.stoppedKey, InlySettingsKey.ageStopped.rawValue)
        XCTAssertEqual(InlySIIntroMemory.seenKey, InlySettingsKey.seenInlySI.rawValue)
    }
}

// MARK: - Section: standalone unit hosts (activity, chat style, home pull, age gate, relay, next step)
// Old file: InlyHubTests/StandaloneHostTests.swift

nonisolated final class HubSuiteIOSStandaloneHostTests: XCTestCase {
    func testActivityCenter() async {
        let failures = await ActivityCenterChecks.run()
        XCTAssertEqual(failures, 0)
    }

    func testCompanionChatStyle() async {
        let failures = await CompanionChatStyleChecks.run()
        XCTAssertEqual(failures, 0)
    }

    func testHomePull() async {
        let failures = await HomePullChecks.run()
        XCTAssertEqual(failures, 0)
    }

    func testAgeGate() {
        XCTAssertEqual(InlyAgeGateChecks.run(), 0)
    }

    func testRelayConfig() async {
        let failures = await InlyRelayConfigChecks.run()
        XCTAssertEqual(failures, 0)
    }

    func testNextStep() async {
        let failures = await NextStepChecks.run()
        XCTAssertEqual(failures, 0)
    }
}


// MARK: - Section: Your sessions share card renders at both sizes
nonisolated final class HubSuiteIOSSessionsShareRenderTests: XCTestCase {
    @MainActor
    func testTheSessionsCardRendersAt1080x1350And1080x1920() throws {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
        let now = Date()
        let sessions: [(start: Date, duration: TimeInterval)] = (0..<9).map { i in
            (start: cal.date(byAdding: .day, value: -i, to: now)!, duration: Double(300 + 90 * i))
        }
        let stats = InlySessionsShareStats.make(sessions, now: now, calendar: cal)
        for (format, w, h) in [(InlyShareFormat.feed, 1080, 1350), (InlyShareFormat.story, 1080, 1920)] {
            let image = try XCTUnwrap(InlyShareRenderer.image(InlySessionsShareCard(stats: stats, format: format), format: format))
            XCTAssertEqual(Int((image.size.width * image.scale).rounded()), w)
            XCTAssertEqual(Int((image.size.height * image.scale).rounded()), h)
            XCTAssertNotNil(image.pngData())
        }
    }

    @MainActor
    func testSharedPersonOfTheDayCardStillRendersAtBothSizes() throws {
        let entry = try XCTUnwrap(DailyStore.shared.person(on: Date(), calendar: .current))
        for (format, w, h) in [(InlyShareFormat.feed, 1080, 1350), (InlyShareFormat.story, 1080, 1920)] {
            let card = DailyShareCard(payload: .person(entry, date: Date(), calendar: .current), format: format)
            let image = try XCTUnwrap(InlyShareRenderer.image(card, format: format))
            XCTAssertEqual(Int((image.size.width * image.scale).rounded()), w)
            XCTAssertEqual(Int((image.size.height * image.scale).rounded()), h)
        }
    }
}

// MARK: - Section: Hub Wrapped protection (Ry, 6 Dec 2026: "Wrapped data also gets protected")
// Real file attributes on the sealed counters and the temp pictures, and the real wipe. The simulator reports Data
// Protection attributes, so these read what is set; a device enforces them.

nonisolated final class HubSuiteWrappedIOSTests: XCTestCase {
    @MainActor
    func testCountersAreSealedCompleteProtectedAndKeptOutOfBackups() throws {
        InlyWrappedStore.clear()
        defer { InlyWrappedStore.clear() }
        var ledger = InlyWrappedLedger()
        ledger.recordLuvLookSaved()
        XCTAssertTrue(InlyWrappedStore.save(ledger))
        let url = InlySealedStore.fileURL(.wrapped)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        if let level = attrs[.protectionKey] as? FileProtectionType {
            XCTAssertEqual(level, .complete, "NSFileProtectionComplete")
        }
        XCTAssertTrue(InlyWrappedFiles.isExcludedFromBackup(url), "no iCloud / device backup")
        let raw = try Data(contentsOf: url)
        XCTAssertNil(String(data: raw, encoding: .utf8)?.range(of: "luvLooksSaved"), "the file is encrypted, not JSON")
        XCTAssertEqual(InlyWrappedStore.load(), ledger)
    }

    @MainActor
    func testRenderedPicturesLiveOnlyInTheProtectedTempFolderAndAreDeleted() throws {
        InlyWrappedFiles.clearTemp()
        let card = InlyWrappedCard(kind: .closing, lines: [InlyWrappedStory.closingLine], figure: nil)
        let image = try XCTUnwrap(InlyWrappedRenderer.image(card, year: 2026, size: .story))
        let url = try InlyWrappedFiles.writeTemp(try XCTUnwrap(image.pngData()), name: InlyWrappedSize.story.fileName(card: card.id))
        XCTAssertTrue(url.path.hasPrefix(FileManager.default.temporaryDirectory.path))
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, InlyWrappedFiles.tempFolderName)
        if let complete = InlyWrappedFiles.isCompleteProtected(url) { XCTAssertTrue(complete) }
        XCTAssertTrue(InlyWrappedFiles.isExcludedFromBackup(url))
        XCTAssertTrue(InlyWrappedFiles.isExcludedFromBackup(InlyWrappedFiles.tempDirectory()))
        InlyWrappedFiles.clearTemp()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "deleted after the share or the save")
        XCTAssertTrue(InlyWrappedFiles.tempFiles().isEmpty)
    }

    @MainActor
    func testDeleteAllMyDataWipesTheCountersAndThePictures() throws {
        var ledger = InlyWrappedLedger()
        ledger.recordWorldBuilt()
        XCTAssertTrue(InlyWrappedStore.save(ledger))
        _ = try InlyWrappedFiles.writeTemp(Data([1, 2, 3]), name: "Inly-wrapped-x-story.png")
        InlySessionLog.clear()   // what every erase path calls
        XCTAssertFalse(InlySealedStore.stillHas(.wrapped))
        XCTAssertTrue(InlyWrappedFiles.tempFiles().isEmpty)
        XCTAssertEqual(InlyWrappedStore.load(), InlyWrappedLedger())

        XCTAssertTrue(InlyWrappedStore.save(ledger))
        XCTAssertTrue(InlySealedStore.removeAllFiles(), "the preferences erase")
        XCTAssertFalse(InlySealedStore.stillHas(.wrapped))
    }
}
