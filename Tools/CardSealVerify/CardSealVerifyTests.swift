// Inly Hub card seal verification tests (CONCEPT, Dec 13 2026). Linux-runnable with swift-crypto standing in for CryptoKit:
// Tools/CardSealVerify/run.sh. Same file can be dropped into the InlyHubTests target (module InlyHub) on a Mac.
// Test keypairs are generated in memory at test time; no private key is stored anywhere in the repo.
import Foundation
import XCTest
import CryptoKit
#if canImport(InlyHub)
@testable import InlyHub
#else
@testable import CardSealCore
#endif

nonisolated final class CardSealVerifyTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }

    /// A throwaway issuer standing in for Inly's server (which alone holds the real private keys).
    nonisolated struct TestIssuer {
        let keyID: String
        let ed = Curve25519.Signing.PrivateKey()
        let pq = try! MLDSA65.PrivateKey()
        var publicKey: CardSealPublicKey {
            CardSealPublicKey(keyID: keyID, ed25519: ed.publicKey.rawRepresentation, mldsa65: pq.publicKey.rawRepresentation, revoked: false)
        }
        func issue(card: String = "INLY-0001-0001", username: String = "ry", issued: String = "12/06/2026", code: String = "K7Q2M9") throws -> CardSealRecord {
            var r = CardSealRecord(cardID: card, username: username, issued: issued, sealCode: code, keyID: keyID,
                                   ed25519Signature: Data(), mldsa65Signature: Data())
            let msg = try r.signingBytes()
            r.ed25519Signature = try ed.signature(for: msg)
            r.mldsa65Signature = try pq.signature(for: msg)
            return r
        }
    }

    private func verifier(_ issuers: TestIssuer...) -> CardSealVerifier {
        CardSealVerifier(ring: CardSealKeyRing(keys: issuers.map(\.publicKey)))
    }
    private func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }

    // MARK: Required cases

    func testValidRecordVerifies() throws {
        let a = TestIssuer(keyID: "seal-test-a")
        XCTAssertEqual(verifier(a).verify(record: try a.issue()), .genuine(keyID: "seal-test-a"))
    }

    func testSignedJSONRoundTripVerifies() throws {
        let a = TestIssuer(keyID: "seal-test-a")
        let json = try a.issue(username: "José 日本語").signedJSON()
        XCTAssertEqual(verifier(a).verify(signedJSON: json), .genuine(keyID: "seal-test-a"))
    }

    func testEveryTamperedFieldFails() throws {
        let a = TestIssuer(keyID: "seal-test-a"), v = verifier(a)
        let good = try a.issue()
        var t = good; t.cardID = "INLY-0001-0002"; XCTAssertEqual(v.verify(record: t), .rejected(.badBothSignatures))
        t = good; t.username = "rz"; XCTAssertEqual(v.verify(record: t), .rejected(.badBothSignatures))
        t = good; t.issued = "12/07/2026"; XCTAssertEqual(v.verify(record: t), .rejected(.badBothSignatures))
        t = good; t.sealCode = "K7Q2M8"; XCTAssertEqual(v.verify(record: t), .rejected(.badBothSignatures))
    }

    func testWrongKeyIDFails() throws {
        let a = TestIssuer(keyID: "seal-test-a")
        var r = try a.issue()
        r.keyID = "seal-test-b"
        XCTAssertEqual(verifier(a).verify(record: r), .rejected(.unknownKey))
        // Even if the other ID is in the ring (with another key), the ID is signed, so it still fails.
        let b = TestIssuer(keyID: "seal-test-b")
        XCTAssertFalse(verifier(a, b).verify(record: r).isGenuine)
        // A record signed by an unrelated key claiming a's ID fails too.
        let impostor = TestIssuer(keyID: "seal-test-a")
        XCTAssertFalse(verifier(a).verify(record: try impostor.issue()).isGenuine)
    }

    func testTruncatedOrMissingSignatureFails() throws {
        let a = TestIssuer(keyID: "seal-test-a"), v = verifier(a)
        let good = try a.issue()
        for cut in [0, 1, 63, 3308] {
            var t = good; t.ed25519Signature = good.ed25519Signature.prefix(min(cut, 63)); XCTAssertEqual(v.verify(record: t), .rejected(.badSignatureLength))
            t = good; t.mldsa65Signature = good.mldsa65Signature.prefix(cut); XCTAssertEqual(v.verify(record: t), .rejected(.badSignatureLength))
        }
        var t = good; t.mldsa65Signature = good.mldsa65Signature + Data([0]); XCTAssertEqual(v.verify(record: t), .rejected(.badSignatureLength))
        t = good; t.ed25519Signature = Data(); t.mldsa65Signature = Data(); XCTAssertEqual(v.verify(record: t), .rejected(.badSignatureLength))
    }

    func testHybridNeedsBothSignatures() throws {
        let a = TestIssuer(keyID: "seal-test-a"), v = verifier(a)
        let good = try a.issue(), other = try a.issue(card: "INLY-0001-0009")
        var t = good; t.ed25519Signature = other.ed25519Signature
        XCTAssertEqual(v.verify(record: t), .rejected(.badEd25519), "good ML-DSA alone must not pass")
        t = good; t.mldsa65Signature = other.mldsa65Signature
        XCTAssertEqual(v.verify(record: t), .rejected(.badMLDSA65), "good Ed25519 alone must not pass")
        var flipped = good.mldsa65Signature; flipped[100] ^= 1
        t = good; t.mldsa65Signature = flipped
        XCTAssertFalse(v.verify(record: t).isGenuine)
    }

    func testKeyRotation() throws {
        let old = TestIssuer(keyID: "seal-2026-12-v1"), new = TestIssuer(keyID: "seal-2027-06-v2")
        let oldCard = try old.issue(), newCard = try new.issue(card: "INLY-0002-0001")
        // Both keys listed: old cards keep working, new cards work.
        let both = verifier(old, new)
        XCTAssertTrue(both.verify(record: oldCard).isGenuine)
        XCTAssertTrue(both.verify(record: newCard).isGenuine)
        // An app that only knows the old key does not trust the new one, and vice versa.
        XCTAssertEqual(verifier(old).verify(record: newCard), .rejected(.unknownKey))
        XCTAssertEqual(verifier(new).verify(record: oldCard), .rejected(.unknownKey))
        // A key can be revoked on purpose.
        var revoked = old.publicKey; revoked = CardSealPublicKey(keyID: revoked.keyID, ed25519: revoked.ed25519, mldsa65: revoked.mldsa65, revoked: true)
        let rv = CardSealVerifier(ring: CardSealKeyRing(keys: [revoked, new.publicKey]))
        XCTAssertEqual(rv.verify(record: oldCard), .rejected(.revokedKey))
        XCTAssertTrue(rv.verify(record: newCard).isGenuine)
    }

    // MARK: Format

    func testCanonicalSigningBytesGoldenVectorMatchesSecuritysScript() throws {
        let r = CardSealRecord(cardID: "INLY-0001-0001", username: "ry", issued: "12/06/2026", sealCode: "K7Q2M9",
                               keyID: "seal-2026-12-v1", ed25519Signature: Data(), mldsa65Signature: Data())
        XCTAssertEqual(hex(try r.signingBytes()), "496e6c792063617264207365616c207265636f7264207631007365616c2d323032362d31322d7631007b22636172645f6964223a22494e4c592d303030312d30303031222c22697373756564223a2231322f30362f32303236222c227365616c5f636f6465223a224b3751324d39222c22757365726e616d65223a227279227d")
    }

    func testFieldShapesAreStrict() throws {
        let a = TestIssuer(keyID: "seal-test-a"), v = verifier(a)
        let bad: [(CardSealRecord.FormatError, (inout CardSealRecord) -> Void)] = [
            (.badCardID, { $0.cardID = "" }), (.badCardID, { $0.cardID = "a b" }), (.badCardID, { $0.cardID = String(repeating: "A", count: 65) }),
            (.badUsername, { $0.username = "" }), (.badUsername, { $0.username = "a\nb" }), (.badUsername, { $0.username = "e\u{0301}" }),
            (.badUsername, { $0.username = String(repeating: "x", count: 65) }),
            (.badIssued, { $0.issued = "2026-12-06" }), (.badIssued, { $0.issued = "02/30/2026" }), (.badIssued, { $0.issued = "13/01/2026" }),
            (.badIssued, { $0.issued = "2/6/2026" }), (.badIssued, { $0.issued = "02/29/2027" }), (.badIssued, { $0.issued = "12/06/2026 " }),
            (.badSealCode, { $0.sealCode = "k7q2m9" }), (.badSealCode, { $0.sealCode = "ABC" }), (.badSealCode, { $0.sealCode = String(repeating: "A", count: 17) }),
            (.badKeyID, { $0.keyID = "" }), (.badKeyID, { $0.keyID = "Seal A" }),
        ]
        for (err, f) in bad {
            var r = try a.issue(); f(&r)
            XCTAssertEqual(v.verify(record: r), .rejected(.malformed(err)), "\(err)")
        }
        XCTAssertTrue(CardSealRecord.isValidIssued("02/29/2028"))
    }

    func testSignedJSONMustBeExactlyTheFourFieldsAndTwoSignatures() throws {
        let a = TestIssuer(keyID: "seal-test-a"), v = verifier(a)
        let good = String(decoding: try a.issue().signedJSON(), as: UTF8.self)
        XCTAssertTrue(v.verify(signedJSON: Data(good.utf8)).isGenuine)
        let extra = good.replacingOccurrences(of: "\"record\":{", with: "\"record\":{\"status\":\"active\",")
        XCTAssertEqual(v.verify(signedJSON: Data(extra.utf8)), .rejected(.malformed(.notCanonical)))
        let missing = good.replacingOccurrences(of: "\"seal_code\":\"K7Q2M9\",", with: "")
        XCTAssertEqual(v.verify(signedJSON: Data(missing.utf8)), .rejected(.malformed(.notCanonical)))
        let number = good.replacingOccurrences(of: "\"issued\":\"12/06/2026\"", with: "\"issued\":12062026")
        XCTAssertEqual(v.verify(signedJSON: Data(number.utf8)), .rejected(.malformed(.notCanonical)))
        XCTAssertEqual(v.verify(signedJSON: Data("not json".utf8)), .rejected(.malformed(.notCanonical)))
        XCTAssertEqual(v.verify(signedJSON: Data()), .rejected(.malformed(.notCanonical)))
        let onlyOne = good.replacingOccurrences(of: "\"Ed25519\"", with: "\"Ed25519x\"")
        XCTAssertEqual(v.verify(signedJSON: Data(onlyOne.utf8)), .rejected(.malformed(.notCanonical)))
    }

    // MARK: Key list (public keys only, hybrid only, fails closed)

    func testKeyRingRefusesNonHybridOrMalformedEntries() throws {
        func ring(_ entry: String) throws -> CardSealKeyRing { try CardSealKeyRing.parse(json: Data("{\"version\":1,\"keys\":[\(entry)]}".utf8)) }
        let ed = Data(repeating: 1, count: 32).base64EncodedString(), pq = Data(repeating: 2, count: 1952).base64EncodedString()
        XCTAssertEqual(try ring("{\"keyID\":\"k1\",\"ed25519\":\"\(ed)\",\"mldsa65\":\"\(pq)\"}").keys.count, 1)
        XCTAssertThrowsError(try ring("{\"keyID\":\"k1\",\"ed25519\":\"\(ed)\"}"), "Ed25519-only entry must be refused")
        XCTAssertThrowsError(try ring("{\"keyID\":\"k1\",\"mldsa65\":\"\(pq)\"}"))
        XCTAssertThrowsError(try ring("{\"keyID\":\"k1\",\"ed25519\":\"\(Data(count: 31).base64EncodedString())\",\"mldsa65\":\"\(pq)\"}"))
        XCTAssertThrowsError(try ring("{\"keyID\":\"K 1\",\"ed25519\":\"\(ed)\",\"mldsa65\":\"\(pq)\"}"))
        let one = "{\"keyID\":\"k1\",\"ed25519\":\"\(ed)\",\"mldsa65\":\"\(pq)\"}"
        XCTAssertThrowsError(try ring(one + "," + one), "duplicate key IDs")
        XCTAssertThrowsError(try CardSealKeyRing.parse(json: Data("{\"version\":2,\"keys\":[]}".utf8)))
        let slot = try ring("{\"keyID\":\"production-slot\",\"placeholder\":true}")
        XCTAssertTrue(slot.keys.isEmpty); XCTAssertTrue(slot.hasEmptyProductionSlot)
        XCTAssertThrowsError(try ring("{\"keyID\":\"production-slot\",\"placeholder\":true,\"ed25519\":\"\(ed)\"}"))
    }

    func testEmptyOrMissingKeyListFailsClosed() throws {
        let a = TestIssuer(keyID: "seal-test-a")
        XCTAssertEqual(CardSealVerifier(ring: .empty).verify(record: try a.issue()), .rejected(.unknownKey))
        let missing = Bundle(path: NSTemporaryDirectory()) ?? Bundle.main
        XCTAssertTrue(CardSealKeyRing.loadBundled(missing).keys.isEmpty)
    }

    private func shippedRing() throws -> CardSealKeyRing {
        try CardSealKeyRing.parse(json: Data(contentsOf: root.appendingPathComponent("InlyHub/Hub/CardSeal/CardSealPublicKeys.json")))
    }

    /// Pins the shipped list to the fingerprints Inly Security published for key seal-2026-12-v1 (public keys only).
    func testShippedKeyListIsSecuritysProductionPublicKey() throws {
        let ring = try shippedRing()
        XCTAssertEqual(ring.keys.count, 1)
        let k = try XCTUnwrap(ring.key(for: "seal-2026-12-v1"))
        XCTAssertFalse(k.revoked)
        XCTAssertEqual(k.ed25519.count, 32); XCTAssertEqual(k.mldsa65.count, 1952)
        let fpEd = hex(Data(SHA256.hash(data: k.ed25519))), fpPQ = hex(Data(SHA256.hash(data: k.mldsa65)))
        XCTAssertEqual(fpEd, "c32b816d58c6b134db375f97a4b2392d86579c7256e9b5fadc34044a65479644")
        XCTAssertEqual(fpPQ, "22d0540b0668f8f3186f761dade130225606546d48767e00b3afdf57f39182f8")
        XCTAssertNotNil(try? Curve25519.Signing.PublicKey(rawRepresentation: k.ed25519))
        XCTAssertNotNil(try? MLDSA65.PublicKey(rawRepresentation: k.mldsa65))
    }

    func testShippedKeyListHoldsOnlyPublicKeyFields() throws {
        let data = try Data(contentsOf: root.appendingPathComponent("InlyHub/Hub/CardSeal/CardSealPublicKeys.json"))
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(obj.keys), ["version", "keys"])
        for e in try XCTUnwrap(obj["keys"] as? [[String: Any]]) {
            XCTAssertTrue(Set(e.keys).isSubset(of: ["keyID", "ed25519", "mldsa65", "revoked", "placeholder", "note"]), "\(e.keys)")
        }
        // The shipped production key alone does not accept a record from an unrelated test key.
        let a = TestIssuer(keyID: "seal-2026-12-v1")
        XCTAssertFalse(CardSealVerifier(ring: try shippedRing()).verify(record: try a.issue()).isGenuine)
    }

    // MARK: Cross-check with Security's real sign_record.py (throwaway keys; see make-vectors.sh)

    private struct Vectors: Decodable {
        struct V: Decodable { let name: String; let signed: Signed }
        struct Signed: Codable { let key_id: String; let record: [String: String]; let signatures: [String: String] }
        let key_id: String; let ed25519: String; let mldsa65: String; let vectors: [V]
    }
    private func crossCheck() throws -> (CardSealVerifier, [Vectors.V]) {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("vectors/crosscheck-vectors.json")
        let d = try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
        let key = CardSealPublicKey(keyID: d.key_id, ed25519: Data(base64Encoded: d.ed25519)!, mldsa65: Data(base64Encoded: d.mldsa65)!, revoked: false)
        return (CardSealVerifier(ring: CardSealKeyRing(keys: [key])), d.vectors)
    }
    private func wire(_ s: Vectors.Signed) throws -> Data { try JSONEncoder().encode(s) }

    func testSecuritysSignerOutputVerifiesInSwift() throws {
        let (v, vectors) = try crossCheck()
        XCTAssertGreaterThanOrEqual(vectors.count, 5)
        for x in vectors { XCTAssertEqual(v.verify(signedJSON: try wire(x.signed)), .genuine(keyID: "seal-2026-12-v1"), x.name) }
    }

    func testTamperedCopiesOfSecuritysRecordsAreRejected() throws {
        let (v, vectors) = try crossCheck()
        for x in vectors {
            for field in x.signed.record.keys {
                var t = x.signed; t = .init(key_id: t.key_id, record: t.record.merging([field: field == "username" ? "mallory" : (t.record[field]! == "ZZ99" ? "ZZ98" : String(t.record[field]!.dropLast()) + "0")]) { $1 }, signatures: t.signatures)
                if t.record == x.signed.record { continue }
                XCTAssertFalse(v.verify(signedJSON: try wire(t)).isGenuine, "\(x.name) \(field)")
            }
            for alg in ["ML-DSA-65", "Ed25519"] {
                var sigs = x.signed.signatures
                var b = Data(base64Encoded: sigs[alg]!)!; b[b.count / 2] ^= 1; sigs[alg] = b.base64EncodedString()
                XCTAssertFalse(v.verify(signedJSON: try wire(.init(key_id: x.signed.key_id, record: x.signed.record, signatures: sigs))).isGenuine, "\(x.name) flip \(alg)")
                sigs = x.signed.signatures
                sigs[alg] = Data(base64Encoded: sigs[alg]!)!.dropLast().base64EncodedString()
                XCTAssertFalse(v.verify(signedJSON: try wire(.init(key_id: x.signed.key_id, record: x.signed.record, signatures: sigs))).isGenuine, "\(x.name) truncate \(alg)")
            }
            XCTAssertFalse(v.verify(signedJSON: try wire(.init(key_id: "seal-other", record: x.signed.record, signatures: x.signed.signatures))).isGenuine)
        }
        // Signatures swapped between two genuine records: each half is genuine for the OTHER record only.
        let a = vectors[0].signed, b = vectors[1].signed
        XCTAssertFalse(v.verify(signedJSON: try wire(.init(key_id: a.key_id, record: a.record, signatures: ["ML-DSA-65": a.signatures["ML-DSA-65"]!, "Ed25519": b.signatures["Ed25519"]!]))).isGenuine)
        XCTAssertFalse(v.verify(signedJSON: try wire(.init(key_id: a.key_id, record: a.record, signatures: ["ML-DSA-65": b.signatures["ML-DSA-65"]!, "Ed25519": a.signatures["Ed25519"]!]))).isGenuine)
    }

    // MARK: Cost (negligible, invisible)

    func testVerificationIsFast() throws {
        let a = TestIssuer(keyID: "seal-test-a"), v = verifier(a)
        let r = try a.issue()
        let t0 = Date()
        for _ in 0..<20 { XCTAssertTrue(v.verify(record: r).isGenuine) }
        let per = Date().timeIntervalSince(t0) / 20
        XCTAssertLessThan(per, 0.05, "one verification took \(per * 1000) ms")
        print("card seal verify: \(Int(per * 1_000_000)) µs each (hybrid Ed25519 + ML-DSA-65, Linux debug build)")
    }
}
