// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Who's asking: request tokens (valid, expired, replayed, forged, wrong component, unknown, purpose), the encrypted
// decision log, and Brain B holding unverified requests. Fixed test keys; never the real Keychain.

import CryptoKit
import XCTest
@testable import InlySICore

final class RequesterIdentityTests: XCTestCase {
    private let keys = InlyFixedRequesterKey(Data(repeating: 0x42, count: 32))
    private let otherKeys = InlyFixedRequesterKey(Data(repeating: 0x24, count: 32))
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testValidTokenIdentifiesTheRequester() {
        let tok = InlyRequestIssuer(.bloodbook, keys: keys).issue(.inlySIReply, now: t0)!
        let c = InlyRequestVerifier(keys: keys).check(tok, expected: .bloodbook, purpose: .inlySIReply, now: t0.addingTimeInterval(2))
        XCTAssertEqual(c.verdict, .ok)
        XCTAssertEqual(c.requester, .bloodbook)
        XCTAssertTrue(c.idCode.hasPrefix("BB-"), c.idCode)
    }

    func testIdCodeIsDynamicAndUnique() {
        let a = InlyRequestIssuer(.journal, keys: keys), b = InlyRequestIssuer(.journal, keys: keys)
        XCTAssertNotEqual(a.instance, b.instance, "Each launch of a part gets its own instance")
        let t1 = a.issue(.readJournal, now: t0)!, t2 = a.issue(.readJournal, now: t0)!
        XCTAssertNotEqual(t1.idCode, t2.idCode)
        XCTAssertNotEqual(t1.nonce, t2.nonce)
    }

    func testExpiredTokenIsRejected() {
        let tok = InlyRequestIssuer(.inlySIChat, keys: keys).issue(.inlySIReply, now: t0)!
        let c = InlyRequestVerifier(keys: keys).check(tok, expected: .inlySIChat, now: t0.addingTimeInterval(InlyRequestIssuer.lifetime + 10))
        XCTAssertEqual(c.verdict, .expired)
    }

    func testFutureTokenIsRejected() {
        let tok = InlyRequestIssuer(.inlySIChat, keys: keys).issue(.inlySIReply, now: t0.addingTimeInterval(120))!
        XCTAssertEqual(InlyRequestVerifier(keys: keys).check(tok, now: t0).verdict, .notYetValid)
    }

    func testReplayedTokenIsRejected() {
        let v = InlyRequestVerifier(keys: keys)
        let tok = InlyRequestIssuer(.journal, keys: keys).issue(.readJournal, now: t0)!
        XCTAssertEqual(v.check(tok, now: t0).verdict, .ok)
        XCTAssertEqual(v.check(tok, now: t0.addingTimeInterval(1)).verdict, .replayed)
    }

    func testForgedTokensAreRejected() {
        let v = InlyRequestVerifier(keys: keys)
        // Signed with a different master key.
        let foreign = InlyRequestIssuer(.admin, keys: otherKeys).issue(.deleteData, now: t0)!
        XCTAssertEqual(v.check(foreign, now: t0).verdict, .forged)
        // Widget token re-labelled as Admin to borrow Admin's rights.
        var relabeled = InlyRequestIssuer(.widgets, keys: keys).issue(.showGlance, now: t0)!
        relabeled.component = InlyRequester.admin.rawValue
        XCTAssertEqual(v.check(relabeled, now: t0).verdict, .forged)
        // Purpose changed after signing.
        var repurposed = InlyRequestIssuer(.widgets, keys: keys).issue(.showGlance, now: t0)!
        repurposed.purpose = InlyRequestPurpose.readJournal.rawValue
        XCTAssertEqual(v.check(repurposed, now: t0).verdict, .forged)
        // Expiry stretched after signing.
        var stretched = InlyRequestIssuer(.journal, keys: keys).issue(.readJournal, now: t0)!
        stretched.expiresAt += 3600
        XCTAssertEqual(v.check(stretched, now: t0.addingTimeInterval(600)).verdict, .forged)
        // Garbage signature.
        var junk = InlyRequestIssuer(.journal, keys: keys).issue(.readJournal, now: t0)!
        junk.mac = String(repeating: "0", count: 64)
        XCTAssertEqual(v.check(junk, now: t0).verdict, .forged)
        junk.mac = "zz"
        XCTAssertEqual(v.check(junk, now: t0).verdict, .forged)
    }

    func testWrongComponentIsRejected() {
        let tok = InlyRequestIssuer(.widgets, keys: keys).issue(.showGlance, now: t0)!
        XCTAssertEqual(InlyRequestVerifier(keys: keys).check(tok, expected: .inlySIChat, now: t0).verdict, .wrongComponent)
    }

    func testUnknownComponentIsRejected() {
        var tok = InlyRequestIssuer(.journal, keys: keys).issue(.readJournal, now: t0)!
        tok.component = "notAnInlyPart"
        XCTAssertEqual(InlyRequestVerifier(keys: keys).check(tok, now: t0).verdict, .unknownComponent)
    }

    func testPurposeNotAllowedForThatPart() {
        // Widgets may only show a glance, never read the journal, even with a perfectly signed token.
        let tok = InlyRequestIssuer(.widgets, keys: keys).issue(.readJournal, now: t0)!
        XCTAssertEqual(InlyRequestVerifier(keys: keys).check(tok, now: t0).verdict, .purposeNotAllowed)
        let tok2 = InlyRequestIssuer(.journal, keys: keys).issue(.readJournal, now: t0)!
        XCTAssertEqual(InlyRequestVerifier(keys: keys).check(tok2, purpose: .deleteData, now: t0).verdict, .purposeNotAllowed)
    }

    func testMissingTokenAndNoKeyAreHeld() {
        XCTAssertEqual(InlyRequestVerifier(keys: keys).check(nil, now: t0).verdict, .missing)
        struct NoKey: InlyRequesterKeySource { func masterKey() -> Data? { nil } }
        XCTAssertNil(InlyRequestIssuer(.journal, keys: NoKey()).issue(.readJournal, now: t0))
        let tok = InlyRequestIssuer(.journal, keys: keys).issue(.readJournal, now: t0)!
        XCTAssertEqual(InlyRequestVerifier(keys: NoKey()).check(tok, now: t0).verdict, .noKey)
    }

    func testKeysRotateEachEpoch() {
        let a = InlyRequesterCrypto.componentKey(master: Data(repeating: 1, count: 32), component: "journal", epoch: 10)
        let b = InlyRequesterCrypto.componentKey(master: Data(repeating: 1, count: 32), component: "journal", epoch: 11)
        let c = InlyRequesterCrypto.componentKey(master: Data(repeating: 1, count: 32), component: "bloodbook", epoch: 10)
        XCTAssertNotEqual(a, b); XCTAssertNotEqual(a, c)
    }

    func testDecisionLogIsEncryptedAndHasNoContent() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inly-req-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("requests.v1.sealed")
        let gate = InlyRequestGate(keys: keys, logURL: url)
        let tok = gate.token(for: .journal, .readJournal, now: t0)
        gate.check(tok, expected: .journal, purpose: .readJournal, decision: "allowed", now: t0)
        let raw = try Data(contentsOf: url)
        XCTAssertNil(raw.range(of: Data("journal".utf8)), "The log file must be ciphertext")
        let reopened = InlyRequestLog(url: url, keys: keys).recent()
        XCTAssertEqual(reopened.count, 1)
        XCTAssertEqual(reopened.first?.component, "journal")
        XCTAssertEqual(reopened.first?.verdict, .ok)
        XCTAssertEqual(InlyRequestLog(url: url, keys: otherKeys).recent().count, 0, "Wrong key can't read it")
        XCTAssertEqual(gate.liveRequests().count, 1)
    }

    func testBrainBHoldsUnverifiedRequestsAndNamesVerifiedOnes() async {
        let gate = InlyRequestGate(keys: keys, logURL: nil)
        let brains = ThreeBrains(model: nil)
        let unsure = "I'm not sure yet."
        let draft = "Leave by 8:23 AM to make it on time."
        let prompt = "Work at 8:30, 7 min walk. When should I leave?"

        let good = gate.token(for: .inlySIChat, .inlySIReply, now: t0)
        let ok = await brains.review(prompt: prompt, draft: draft, draftSource: "test", unsure: unsure, at: t0,
                                     request: good, from: .inlySIChat, gate: gate)
        XCTAssertEqual(ok.outcome, .sent)
        XCTAssertEqual(ok.requester?.verdict, .ok)
        XCTAssertTrue(ok.brainB?.reason.contains("Inly SI chat") ?? false)

        let replay = await brains.review(prompt: prompt, draft: draft, draftSource: "test", unsure: unsure, at: t0,
                                         request: good, from: .inlySIChat, gate: gate)
        XCTAssertEqual(replay.outcome, .heldUnsure)
        XCTAssertEqual(replay.shown, unsure)
        XCTAssertNil(replay.brainA, "Nothing else runs for an unverified requester")
        XCTAssertEqual(replay.requester?.verdict, .replayed)

        let none = await brains.review(prompt: prompt, draft: draft, draftSource: "test", unsure: unsure, at: t0,
                                       request: nil, from: .inlySIChat, gate: gate)
        XCTAssertEqual(none.outcome, .heldUnsure)

        let widget = gate.token(for: .widgets, .showGlance, now: t0)
        let wrong = await brains.review(prompt: prompt, draft: draft, draftSource: "test", unsure: unsure, at: t0,
                                        request: widget, from: .inlySIChat, gate: gate)
        XCTAssertEqual(wrong.requester?.verdict, .wrongComponent)
        XCTAssertEqual(wrong.outcome, .heldUnsure)

        let entries = gate.log.recent()
        XCTAssertEqual(entries.count, 4)
        XCTAssertFalse(entries.contains { $0.decision.contains("8:23") || $0.idCode.contains("Leave") }, "No content in the log")
    }

    func testOldRunsWithoutRequesterStillDecode() throws {
        let run = ThreeBrains.crisisRun(prompt: "p", shown: "s", source: "x")
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(run)) as! [String: Any]
        json.removeValue(forKey: "requester")
        let back = try JSONDecoder().decode(ThreeBrainsRun.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(back.requester)
    }
}
