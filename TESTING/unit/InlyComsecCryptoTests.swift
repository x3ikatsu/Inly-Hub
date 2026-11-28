// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for InlyComsecCrypto (inly-comsec/v1). Run: TESTING/unit/run-comsec-tests.sh
// Vectors are byte-exact copies of mind-gateway/ios-plan/comsec-test-vectors.json (Python reference, test-only keys).
import CryptoKit
import Foundation

@main
struct InlyComsecCryptoTests {
    static func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }
    static func unhex(_ s: String) -> Data {
        var d = Data(); var i = s.startIndex
        while i < s.endIndex { let j = s.index(i, offsetBy: 2); d.append(UInt8(s[i..<j], radix: 16)!); i = j }
        return d
    }
    static func bytes(_ b: InlySecureBytes) -> Data { (try? b.withBytes { Data($0) }) ?? Data() }

    struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    static func main() {
        var passed = 0, failed = 0
        func check(_ n: String, _ ok: Bool) { if ok { passed += 1; print("PASS \(n)") } else { failed += 1; print("FAIL \(n)") } }
        func throwsErr(_ e: InlyComsecError, _ body: () throws -> Void) -> Bool {
            do { try body(); return false } catch let x as InlyComsecError { return x == e } catch { return false }
        }

        // ---- vectors (must equal the Python reference byte for byte) ----
        let root = InlySecureBytes(copying: unhex("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"))
        let vault = try! InlyComsecKeys.domainKey(root: root, .vault)
        let sync = try! InlyComsecKeys.domainKey(root: root, .sync)
        check("vector: vault domain key", hex(bytes(vault)) == "ef74ea33b1db43b384c6da868b1650d3889ded54f0cc873196a045cf2d49d447")
        check("vector: sync domain key", hex(bytes(sync)) == "4ff49e23042c5b4499a0b12f23b2d0c79509e7f72ba9243343854ca399208b46")
        check("domains: vault != sync", bytes(vault) != bytes(sync))
        check("domains: no admin case on Hub", InlyComsecKeyDomain.allCases.map(\.rawValue) == ["vault", "sync"])
        check("domains: short root refused", throwsErr(.badRoot) { _ = try InlyComsecKeys.domainKey(root: InlySecureBytes(count: 16), .vault) })

        let ephI = try! Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 0x11, count: 32))
        let ephR = try! Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 0x22, count: 32))
        let sid = Data(repeating: 0x33, count: 16)
        check("vector: eph_i_pub", hex(ephI.publicKey.rawRepresentation) == "7b4e909bbe7ffe44c465a220037d608ee35897d31ef972f07f74892cb0f73f13")
        check("vector: eph_r_pub", hex(ephR.publicKey.rawRepresentation) == "0faa684ed28867b97f4a6a2dee5df8ce974e76b7018e3f22a1c4cf2678570f20")
        let k = try! InlyComsecSession.deriveKeys(priv: ephI, peer: ephR.publicKey.rawRepresentation, syncKey: sync, sid: sid,
                                                  ephI: ephI.publicKey.rawRepresentation, ephR: ephR.publicKey.rawRepresentation)
        check("vector: transcript sha256", hex(Data(SHA256.hash(data: k.transcript))) == "0aa7da15015dc60a41f833dc1da2b69013019f25bc833292d179589043825698")
        check("vector: k_i2r", hex(bytes(k.i2r)) == "8ef810b27429cab3029839bcf03e76bb150d408825a7da3dbe7bb7e8e9672a1a")
        check("vector: k_r2i", hex(bytes(k.r2i)) == "1497abbcb55b55a3c8edcdd4c98701e7d0784c1c3229204a8e07395f1bbddc6e")
        check("vector: k_confirm", hex(bytes(k.confirm)) == "ac43fef1dc46fe9e976f65bddef58324463f04a7a308c2bf2b545a59c3c53072")
        let confirmR = unhex("4bd53e33a7600a0df378d9e28a01825951736c50167163816460438d9b7ec635")
        let done = try? InlyComsecSession.complete(priv: ephI, syncKey: sync, sid: sid, ephRPub: ephR.publicKey.rawRepresentation, confirmR: confirmR)
        check("vector: confirm_r accepted, confirm_i matches",
              done.map { hex($0.confirmI) } == "0ba6fb63add723bdc39a02804190cf1cb9931928a6214956af476afe3824957d")
        if let phone = done?.session {
            let r = try! phone.seal(try! InlyTransec.pad(Data("hello mind".utf8)))
            check("vector: first record seq 1, 1040 bytes", r.seq == 1 && r.ct.count == 1040)
            check("vector: record ciphertext sha256", hex(Data(SHA256.hash(data: r.ct))) == "5931b655c8d911ac3babcef1a68992bb0cd424e5742e4386153ab422ff323e0b")
        } else { check("vector: session", false) }

        // ---- live sessions ----
        let syncKey = InlySecureBytes(copying: Data((100..<132).map { UInt8($0) }))
        let t0 = Date(timeIntervalSince1970: 1000)
        func pair(maxMessages: Int = InlyComsec.rotateAfterMessages) -> (InlyComsecSession, InlyComsecSession)? {
            let h = InlyComsecSession.initiate()
            guard let m = try? InlyComsecSession.respond(syncKey: syncKey, sid: h.sid, ephIPub: h.ephPub, now: t0, maxMessages: maxMessages),
                  let p = try? InlyComsecSession.complete(priv: h.priv, syncKey: syncKey, sid: h.sid, ephRPub: m.ephRPub,
                                                          confirmR: m.confirmR, now: t0, maxMessages: maxMessages),
                  (try? m.session.checkConfirm("i", p.confirmI)) != nil else { return nil }
            return (p.session, m.session)
        }
        guard let (phone, mind) = pair(), let (phone2, _) = pair() else { check("pairing", false); exit(1) }
        let now = t0.addingTimeInterval(1)
        let rec = try! phone.seal(Data("hi".utf8), now: now)
        check("session: round trip", (try? mind.open(seq: rec.seq, ct: rec.ct, now: now)) == Data("hi".utf8))
        check("session: replay refused", throwsErr(.replay) { _ = try mind.open(seq: rec.seq, ct: rec.ct, now: now) })
        let back = try! mind.seal(Data("yo".utf8), now: now)
        check("session: reply direction", (try? phone.open(seq: back.seq, ct: back.ct, now: now)) == Data("yo".utf8))
        check("session: own record cannot be reopened (direction bound)", throwsErr(.openFailed) {
            let r = try phone.seal(Data("x".utf8), now: now); _ = try phone.open(seq: r.seq + 10, ct: r.ct, now: now) })
        var bad = try! phone.seal(Data("t".utf8), now: now)
        bad.ct[0] ^= 1
        check("session: tamper refused", throwsErr(.openFailed) { _ = try mind.open(seq: bad.seq, ct: bad.ct, now: now) })
        check("session: fresh keys per session (forward secrecy)", throwsErr(.openFailed) {
            let r = try phone2.seal(Data("z".utf8), now: now); _ = try mind.open(seq: r.seq + 100, ct: r.ct, now: now) })
        let h = InlyComsecSession.initiate()
        let evil = try! InlyComsecSession.respond(syncKey: InlySecureBytes(count: 32), sid: h.sid, ephIPub: h.ephPub)
        check("session: relay without paired key fails confirm", throwsErr(.badConfirm) {
            _ = try InlyComsecSession.complete(priv: h.priv, syncKey: syncKey, sid: h.sid, ephRPub: evil.ephRPub, confirmR: evil.confirmR) })
        check("rotation: not before 900 s", !phone.needsRotation(now: t0.addingTimeInterval(899)))
        check("rotation: at 900 s", phone.needsRotation(now: t0.addingTimeInterval(900)))
        if let (old, _) = pair() {
            check("rotation: seal refused after age", throwsErr(.rotateRequired) { _ = try old.seal(Data(), now: t0.addingTimeInterval(900)) })
            check("rotation: expired session zeroed immediately", old.closed && old.keysZeroed)
        }
        if let (p8, m8) = pair(maxMessages: 4) {
            let r = try! p8.seal(Data("x".utf8), now: now)
            _ = try? m8.open(seq: r.seq, ct: r.ct, now: now)
            check("rotation: counts actual records, not seq numbers", m8.messages == 1)
        }
        if let (p3, _) = pair(maxMessages: 2) {
            _ = try? p3.seal(Data(), now: now); _ = try? p3.seal(Data(), now: now)
            check("rotation: by message count", throwsErr(.rotateRequired) { _ = try p3.seal(Data(), now: now) })
        }
        check("constants: 900 s / 1024 records", InlyComsec.rotateAfterSeconds == 900 && InlyComsec.rotateAfterMessages == 1024)
        phone.close()
        check("zeroize: close wipes all keys", phone.keysZeroed)
        check("zeroize: closed session refuses", throwsErr(.closed) { _ = try phone.seal(Data(), now: now) })

        // ---- zeroization helpers ----
        var d = Data("plaintext secret".utf8)
        InlyZeroize.wipe(&d)
        check("zeroize: Data memset_s", d.count == 16 && InlyZeroize.isZero(d))
        var arr: [UInt8] = [1, 2, 3]
        InlyZeroize.wipe(&arr)
        check("zeroize: [UInt8]", arr == [0, 0, 0])
        var src = Data(repeating: 7, count: 32)
        let sb = InlySecureBytes(consuming: &src)
        check("zeroize: consuming scrubs caller copy", InlyZeroize.isZero(src) && bytes(sb) == Data(repeating: 7, count: 32))
        sb.wipe()
        check("zeroize: wiped buffer is zero and refuses use", sb.allZero() && throwsErr(.wiped) { _ = try sb.symmetricKey() })

        // ---- TRANSEC ----
        check("transec: buckets", InlyTransec.buckets == [1024, 4096, 16384, 65536, 262144])
        let cases: [(Int, Int)] = [(0, 1024), (1, 1024), (1020, 1024), (1021, 4096), (4092, 4096), (4093, 16384), (65532, 65536), (65533, 262144), (262140, 262144)]
        check("transec: bucket choice matches spec", cases.allSatisfy { (try? InlyTransec.pad(Data(count: $0.0)).count) == $0.1 })
        check("transec: too large refused", throwsErr(.tooLarge) { _ = try InlyTransec.pad(Data(count: 262141)) })
        let payload = Data((0..<5000).map { UInt8($0 % 251) })
        check("transec: pad/unpad round trip", (try? InlyTransec.unpad(InlyTransec.pad(payload))) == payload)
        var badPad = try! InlyTransec.pad(Data("abc".utf8)); badPad[1023] = 1
        check("transec: non-zero padding refused", throwsErr(.badPadding) { _ = try InlyTransec.unpad(badPad) })
        check("transec: non-bucket frame refused", throwsErr(.badPadding) { _ = try InlyTransec.unpad(Data(count: 1000)) })
        if let (p4, m4) = pair() {
            let e1 = try! InlyTransec.sealPadded(p4, Data("a".utf8), now: now)
            let e2 = try! InlyTransec.sealPadded(p4, Data(repeating: 65, count: 900), now: now)
            let o1 = try! JSONSerialization.jsonObject(with: e1) as! [String: Any]
            let o2 = try! JSONSerialization.jsonObject(with: e2) as! [String: Any]
            check("transec: envelope has exactly v/sid/seq/ct", Set(o1.keys) == InlyTransec.envelopeFields)
            check("transec: wire size hides message size", (o1["ct"] as! String).count == (o2["ct"] as! String).count)
            check("transec: open padded", (try? InlyTransec.openPadded(m4, e1, now: now)) == Data("a".utf8))
            var extra = o1; extra["ts"] = 5
            check("transec: extra outer field refused", throwsErr(.badEnvelope) {
                _ = try InlyTransec.parseEnvelope(try JSONSerialization.data(withJSONObject: extra)) })
            var boolSeq = o1; boolSeq["seq"] = true
            check("transec: boolean seq refused", throwsErr(.badEnvelope) {
                _ = try InlyTransec.parseEnvelope(try JSONSerialization.data(withJSONObject: boolSeq)) })
            check("transec: non-bucket ciphertext not sent", throwsErr(.badEnvelope) { _ = try InlyTransec.envelope(sid: sid, seq: 1, ct: Data(count: 100)) })
        }
        let inner = try! InlyTransec.innerPayload(kind: "memory", body: 1, meta: ["b": 1, "a": 2], ts: 7)
        check("transec: inner payload keys sorted", String(data: inner, encoding: .utf8) == #"{"body":1,"meta":{"a":2,"b":1},"t":"memory","ts":7}"#)

        // ---- jitter / batching (deterministic) ----
        var rng = SplitMix(state: 42)
        var b = InlySyncBatcher<String>(minDelay: 2, maxDelay: 12, maxBatch: 3)
        b.add("a", now: 100, using: &rng)
        let dl = b.deadline ?? 0
        check("jitter: deadline inside 2-12 s", dl >= 102 && dl <= 112)
        b.add("b", now: 100.5, using: &rng)
        check("jitter: not due before deadline", b.flush(now: dl - 0.01, using: &rng).isEmpty)
        check("jitter: flushes together at deadline", b.flush(now: dl, using: &rng) == ["a", "b"] && b.deadline == nil)
        for x in ["c", "d", "e"] { b.add(x, now: 200, using: &rng) }
        check("jitter: early flush at max batch", b.due(now: 200) && b.flush(now: 200, using: &rng) == ["c", "d", "e"])
        var r1 = SplitMix(state: 7), r2 = SplitMix(state: 7)
        let probe = InlySyncBatcher<Int>()
        check("jitter: same seed same schedule", (0..<5).map { _ in probe.nextDelay(using: &r1) } == (0..<5).map { _ in probe.nextDelay(using: &r2) })
        var r3 = SystemRandomNumberGenerator()
        let ds = (0..<200).map { _ in probe.nextDelay(using: &r3) }
        check("jitter: system RNG stays in window and varies", ds.allSatisfy { $0 >= 2 && $0 < 12 } && Set(ds).count > 150)

        // ---- revocation ----
        MainActor.assumeIsolated {
            let suite = "inly.comsec.tests.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            var deleted = 0
            let mgr = InlyComsecSyncManager(defaults: defaults, deleteSyncKeys: { deleted += 1 })
            guard let (p5, _) = pair() else { check("revoke: pair", false); return }
            mgr.install(p5)
            check("revoke: session usable before", mgr.usableSession(now: now) != nil)
            let other = mgr.handle(status: 403, body: Data(#"{"error":"bad_token"}"#.utf8))
            check("revoke: other 403 is not a revocation", !other && !mgr.syncPaused)
            check("revoke: 200 with revoked text ignored", !InlyComsecSyncManager.isRevocation(status: 200, body: Data(#"{"error":"device_revoked"}"#.utf8)))
            check("revoke: 401 + device_revoked recognised", InlyComsecSyncManager.isRevocation(status: 401, body: Data(#"{"error":"device_revoked"}"#.utf8)))
            let hit = mgr.handle(status: 403, body: Data(#"{"error":"device_revoked"}"#.utf8))
            check("revoke: 403 device_revoked pauses sync", hit && mgr.syncPaused)
            check("revoke: session keys zeroed and dropped", p5.keysZeroed && mgr.session == nil && mgr.usableSession(now: now) == nil)
            check("revoke: sync Keychain domain purged", deleted == 1)
            mgr.repaired()
            check("revoke: re-pair clears pause", !mgr.syncPaused)
            if let (p6, _) = pair() {
                mgr.install(p6)
                check("rotation: expired session zeroed by manager", mgr.usableSession(now: t0.addingTimeInterval(901)) == nil && p6.keysZeroed)
            }
            if let (p7, _) = pair() { mgr.install(p7); mgr.lock(); check("lock: zeroes live session", p7.keysZeroed) }
            defaults.removePersistentDomain(forName: suite)
        }

        // ---- keychain attributes (no Keychain writes in this test) ----
        let attrs = InlyComsecKeychain.addAttributes(.vault, account: "a", data: Data([1]))
        check("keychain: vault WhenUnlockedThisDeviceOnly",
              (attrs[kSecAttrAccessible as String] as! CFString) as String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        check("keychain: sync AfterFirstUnlockThisDeviceOnly",
              (InlyComsecKeychain.accessibility(.sync) as String) == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        check("keychain: separate services, never admin",
              InlyComsecKeychain.service(.vault) == "com.inly.hub.comsec.vault" && InlyComsecKeychain.service(.sync) == "com.inly.hub.comsec.sync"
              && !InlyComsecKeyDomain.allCases.contains { InlyComsecKeychain.service($0).contains("admin") })
        check("keychain: not synchronizable", (attrs[kSecAttrSynchronizable as String] as? Bool) == false)

        // ---- secure files (macOS run; the simulator run checks file protection too) ----
        let fm = FileManager.default
        let url = try! InlyComsecFiles.writeScratch(Data("journal plaintext".utf8), name: "comsec-test-\(UUID().uuidString).txt")
        check("files: scratch dir excluded from backup", InlyComsecFiles.isExcludedFromBackup(url.deletingLastPathComponent()))
        check("files: secure delete removes file", InlyComsecFiles.secureDelete(url) && !fm.fileExists(atPath: url.path))
        check("files: secure delete of missing file is false", !InlyComsecFiles.secureDelete(url))

        print("\(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
