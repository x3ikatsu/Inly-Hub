// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for Bloodbook 30-45 min Deeper|Stay|Enough loop, auto-Enough Stay lock,
// and ISS-gated Zoey personal-context taunt filter (Inly Security Guard Spec §5).

import XCTest
@testable import InlyHub

nonisolated final class BBSIStayLockTests: XCTestCase {

    private func makeTempPermissionStore() -> InlyHubPermissionStore {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("inly-bb-staylock-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("surface-permissions.json")
        return InlyHubPermissionStore(storageURL: url)
    }

    func testTimeCapClampsTo30Through45MinutesAndAutoSelectsEnoughThenLocksInStay() {
        var engine = BBSIStayLockEngine(timeCapSeconds: 10, hasUnlockedStayFeature: true)
        XCTAssertEqual(engine.timeCapSeconds, 30 * 60)

        engine.advance(by: 30 * 60)
        XCTAssertEqual(engine.phase, .autoEnoughPlaying)
        XCTAssertEqual(engine.currentChoice, .enough)

        engine.finishEnoughPhase()
        XCTAssertEqual(engine.phase, .lockedInStay)
        XCTAssertEqual(engine.currentChoice, .stay)

        let store = makeTempPermissionStore()
        for choice in BBSIRoutineChoice.allCases {
            let taunt = engine.select(choice, candidates: [], permissionStore: store)
            XCTAssertNotNil(taunt)
            XCTAssertEqual(engine.phase, .lockedInStay)
            XCTAssertEqual(engine.currentChoice, .stay)
        }
    }

    func testFailsClosedToGenericTauntWithoutBloodbookMemoryReadGrant() {
        let store = makeTempPermissionStore()
        // Grant on another surface must NOT unlock Bloodbook.
        store.grant(.memoryRead, on: .feed)

        let safeNote = BBSILocalMemoryCandidate(text: "Practicing the midnight guitar riff")
        let taunt = BBSIZoeyPersonalContextFilter.makeTaunt(
            attemptedChoice: .deeper,
            candidates: [safeNote],
            permissionStore: store
        )
        XCTAssertFalse(taunt.usedPersonalContext)
        XCTAssertNil(taunt.sourceNoteID)
    }

    func testExcludesForgottenDeletedStaleAndVirginiaSensitiveNotes() {
        let store = makeTempPermissionStore()
        store.grant(.memoryRead, on: .bloodbook)

        let now = Date()
        let staleDate = now.addingTimeInterval(-120 * 24 * 3600)

        let blockedCandidates: [BBSILocalMemoryCandidate] = [
            BBSILocalMemoryCandidate(text: "Working on my sketch", lastConfirmedAt: now, forgottenAt: now),
            BBSILocalMemoryCandidate(text: "Deleted studio note", lastConfirmedAt: now, isDeleted: true),
            BBSILocalMemoryCandidate(text: "Old unconfirmed note", lastConfirmedAt: staleDate),
            BBSILocalMemoryCandidate(text: "Doctor prescribed new asthma medication", lastConfirmedAt: now),
            BBSILocalMemoryCandidate(text: "Going to church prayer group Sunday", lastConfirmedAt: now),
            BBSILocalMemoryCandidate(text: "Struggling with anxiety and therapist visit", lastConfirmedAt: now),
            BBSILocalMemoryCandidate(text: "My Robinhood account number and credit card", lastConfirmedAt: now),
            BBSILocalMemoryCandidate(text: "Home address 123 Main Street", lastConfirmedAt: now),
            BBSILocalMemoryCandidate(text: "Email me at test@example.com or 512-555-0199", lastConfirmedAt: now),
            BBSILocalMemoryCandidate(text: "Vault recovery code and chat pin: 4821", lastConfirmedAt: now)
        ]

        let fallback = BBSIZoeyPersonalContextFilter.makeTaunt(
            attemptedChoice: .stay,
            candidates: blockedCandidates,
            permissionStore: store,
            now: now
        )
        XCTAssertFalse(fallback.usedPersonalContext)
        XCTAssertNil(fallback.sourceNoteID)
    }

    func testUsesSafeLocalNoteOnlyWhenBloodbookMemoryReadGranted() {
        let store = makeTempPermissionStore()
        store.grant(.memoryRead, on: .bloodbook)

        let now = Date()
        let safeNote = BBSILocalMemoryCandidate(text: "Finishing the midnight synth demo", lastConfirmedAt: now)
        let taunt = BBSIZoeyPersonalContextFilter.makeTaunt(
            attemptedChoice: .deeper,
            candidates: [safeNote],
            permissionStore: store,
            now: now
        )
        XCTAssertTrue(taunt.usedPersonalContext)
        XCTAssertEqual(taunt.sourceNoteID, safeNote.id)
        XCTAssertTrue(taunt.line.contains("Finishing the midnight synth demo"))
    }

    func testTwoHourCooldownKeepsStayLockActiveUntilWindowElapses() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var engine = BBSIStayLockEngine(timeCapSeconds: 30 * 60, hasUnlockedStayFeature: true)
        engine.advance(by: 30 * 60)
        engine.finishEnoughPhase(now: t0)
        XCTAssertEqual(engine.phase, .lockedInStay)
        XCTAssertEqual(engine.remainingCooldownSeconds(now: t0), 2 * 60 * 60, accuracy: 0.5)

        // Still locked 1h59m later.
        let beforeExpiry = t0.addingTimeInterval(2 * 60 * 60 - 60)
        XCTAssertFalse(engine.tryUnlockNextSession(now: beforeExpiry))
        XCTAssertEqual(engine.phase, .lockedInStay)

        // Unlocks cleanly at 2h mark for the next 30-45 min session.
        let atExpiry = t0.addingTimeInterval(2 * 60 * 60)
        XCTAssertTrue(engine.tryUnlockNextSession(now: atExpiry))
        XCTAssertEqual(engine.phase, .active)
        XCTAssertEqual(engine.elapsedSeconds, 0)
    }
}
