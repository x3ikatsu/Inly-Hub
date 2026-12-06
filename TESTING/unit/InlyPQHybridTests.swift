// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for the hybrid X25519 + ML-KEM-768 port: inly-comsec/v2 (InlyComsecHybrid.swift) and the Inly Sync v2
// draft (Shared/sync-protocol/InlySyncPQ.swift). Run: TESTING/unit/run-pq-hybrid-tests.sh (needs -D DEBUG for the
// test-only constructors).
// Vectors (TEST-ONLY keys) in TESTING/unit/vectors/: comsec-v2 is a byte copy of the Python reference's
// ios-plan/comsec-v2-test-vectors.json; sync-v2 comes from vectors/make_pq_hybrid_vectors.py (pyca/cryptography), a
// cross-library check only (no separate Python Sync implementation exists).
// Set INLY_PQ_EXPORT=<path> to also write fresh Swift-made handshakes for `make_pq_hybrid_vectors.py --verify-swift`.
import CryptoKit
import Foundation

@main
struct InlyPQHybridTests {
    static func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }
    static func unhex(_ s: String) -> Data {
        var d = Data(); var i = s.startIndex
        while i < s.endIndex { let j = s.index(i, offsetBy: 2); d.append(UInt8(s[i..<j], radix: 16)!); i = j }
        return d
    }
    static func bytes(_ b: InlySecureBytes) -> Data { (try? b.withBytes { Data($0) }) ?? Data() }
    static func sha(_ d: Data) -> String { hex(Data(SHA256.hash(data: d))) }
    static func flip(_ d: Data, _ i: Int) -> Data { var c = Data(d); c[c.startIndex + i] ^= 0x01; return c }

    static func vectors(_ name: String) -> [String: Any] {
        let dir = ProcessInfo.processInfo.environment["INLY_PQ_VECTORS"]
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("vectors").path
        let data = try! Data(contentsOf: URL(fileURLWithPath: dir).appendingPathComponent(name))
        return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    static func main() {
        var passed = 0, failed = 0
        func check(_ n: String, _ ok: Bool) { if ok { passed += 1; print("PASS \(n)") } else { failed += 1; print("FAIL \(n)") } }
        func throwsErr<E: Error & Equatable>(_ e: E, _ body: () throws -> Void) -> Bool {
            do { try body(); return false } catch let x as E { return x == e } catch { return false }
        }
        let v1 = InlyComsecVersion.v1, v2 = InlyComsecVersion.v2
        let t0 = Date(timeIntervalSince1970: 1000)

        // ================= COMSEC v2: Python reference vectors (byte for byte) =================
        let cv = vectors("comsec-v2-test-vectors.json")
        let cs = cv["session"] as! [String: Any], cr = cv["record"] as! [String: Any]
        let vSync = InlySecureBytes(copying: unhex(cv["sync_key"] as! String))
        let fixedPhone = try! InlyHybridKEM.Initiator.fixed(x: unhex(cs["eph_i_priv"] as! String),
                                                           kemSeed: unhex(cs["kem_seed_d_z"] as! String))
        let ephR = try! Curve25519.KeyAgreement.PrivateKey(rawRepresentation: unhex(cs["eph_r_priv"] as! String))
        let vCT = Data(base64Encoded: cs["kem_ct_b64"] as! String)!
        let vSid = unhex(cs["sid"] as! String)
        check("c2 vector: eph_i_pub", hex(fixedPhone.xPublic) == cs["eph_i_pub"] as! String)
        check("c2 vector: eph_r_pub", hex(ephR.publicKey.rawRepresentation) == cs["eph_r_pub"] as! String)
        check("c2 vector: ML-KEM ek from seed (sha256)", sha(fixedPhone.encapsulationKey) == cs["kem_ek_sha256"] as! String)
        check("c2 vector: ML-KEM decapsulation of the Python ciphertext",
              (try? fixedPhone.kem.decapsulate(vCT)).map { k in k.withUnsafeBytes { hex(Data($0)) } } == cs["kem_ss"] as? String)
        check("c2 vector: X25519 secret", (try? InlyHybridKEM.x25519(fixedPhone.x, ephR.publicKey.rawRepresentation)).map(hex) == cs["x25519_ss"] as? String)
        let vTr = try! InlyComsecHybrid.transcript(sid: vSid, offer: cs["offer"] as! [String], selected: v2, ephI: fixedPhone.xPublic,
                                                  ephR: ephR.publicKey.rawRepresentation, kemEK: fixedPhone.encapsulationKey, kemCT: vCT)
        check("c2 vector: transcript length and sha256", vTr.count == cs["transcript_len"] as! Int && sha(vTr) == cs["transcript_sha256"] as! String)
        let vk = try! InlyComsecHybrid.deriveKeys(ikm: try! fixedPhone.finish(peerX: ephR.publicKey.rawRepresentation, ciphertext: vCT, extra: vSync), transcript: vTr)
        check("c2 vector: k_i2r", hex(bytes(vk.i2r)) == cs["k_i2r"] as! String)
        check("c2 vector: k_r2i", hex(bytes(vk.r2i)) == cs["k_r2i"] as! String)
        check("c2 vector: k_confirm", hex(bytes(vk.confirm)) == cs["k_confirm"] as! String)
        do {
            let st = try! InlyComsecHybrid.initiate(hybrid: fixedPhone, sid: vSid).state
            let reply = InlyComsecReply(version: v2, eph: ephR.publicKey.rawRepresentation, kemCT: vCT, confirm: unhex(cs["confirm_r"] as! String))
            let pol = InlyComsecPolicy()
            let done = try? InlyComsecHybrid.complete(st, syncKey: vSync, reply: reply, peer: "mind", policy: pol)
            check("c2 vector: confirm_r accepted, confirm_i matches", done.map { hex($0.confirmI) } == cs["confirm_i"] as? String)
            if let s = done?.session {
                let r = try! s.seal(try! InlyTransec.pad(Data((cr["plaintext_utf8"] as! String).utf8)))
                check("c2 vector: record seq/len", r.seq == UInt64(cr["seq"] as! Int) && r.ct.count == cr["ct_len"] as! Int)
                check("c2 vector: record ciphertext (v2 AAD) sha256", sha(r.ct) == cr["ct_sha256"] as! String)
                check("c2 vector: session proto v2, phone pinned the Mind", s.proto == v2 && pol.pinned == ["mind"])
            } else { check("c2 vector: session", false) }
            // Mind side from the same fixed keys must give the same reply (except its own fresh ML-KEM ciphertext).
            let hello = InlyComsecHello(sid: vSid, eph: fixedPhone.xPublic, kemEK: fixedPhone.encapsulationKey, offer: [v2, v1])
            let m = try? InlyComsecHybrid.respond(syncKey: vSync, hello: hello, deviceId: "d", policy: InlyComsecPolicy(), priv: ephR)
            check("c2: Swift Mind side encapsulates to the Python-seeded key; phone completes",
                  m.map { (try? InlyComsecHybrid.complete(InlyComsecHybrid.initiate(hybrid: fixedPhone, sid: vSid).state, syncKey: vSync,
                                                         reply: $0.reply, peer: "m", policy: InlyComsecPolicy())) != nil } == true)
        }

        // ================= COMSEC v2: live handshakes =================
        let syncKey = InlySecureBytes(copying: Data((100..<132).map { UInt8($0) }))
        struct Pair { let phone: InlyComsecSession; let mind: InlyComsecSession }
        func handshake(phonePol: InlyComsecPolicy = .init(), mindPol: InlyComsecPolicy = .init(), offer: [String] = InlyComsecVersion.supported,
                       mindKey: InlySecureBytes? = nil, editHello: (inout InlyComsecHello) -> Void = { _ in },
                       editReply: (inout InlyComsecReply) -> Void = { _ in }) throws -> Pair {
            let (st, h0) = try InlyComsecHybrid.initiate(offer: offer)
            var hello = h0; editHello(&hello)
            let m = try InlyComsecHybrid.respond(syncKey: mindKey ?? syncKey, hello: hello, deviceId: "iphone-1", policy: mindPol, now: t0)
            var reply = m.reply; editReply(&reply)
            let p = try InlyComsecHybrid.complete(st, syncKey: syncKey, reply: reply, peer: "mind-1", policy: phonePol, now: t0)
            try InlyComsecHybrid.finish(m.session, confirmI: p.confirmI, policy: mindPol)
            return Pair(phone: p.session, mind: m.session)
        }
        let pp = InlyComsecPolicy(), mp = InlyComsecPolicy()
        if let s = try? handshake(phonePol: pp, mindPol: mp) {
            let now = t0.addingTimeInterval(1)
            let a = try! s.phone.seal(Data("hi".utf8), now: now)
            let b = try! s.mind.seal(Data("yo".utf8), now: now)
            check("c2 live: round trip both ways", (try? s.mind.open(seq: a.seq, ct: a.ct, now: now)) == Data("hi".utf8)
                  && (try? s.phone.open(seq: b.seq, ct: b.ct, now: now)) == Data("yo".utf8))
            check("c2 live: both sides v2 and pinned", s.phone.proto == v2 && s.mind.proto == v2
                  && pp.pinned == ["mind-1"] && mp.pinned == ["iphone-1"])
            check("c2 live: replay refused", throwsErr(InlyComsecError.replay) { _ = try s.mind.open(seq: a.seq, ct: a.ct, now: now) })
            let c = try! s.phone.seal(Data("x".utf8), now: now)
            check("c2 live: record tamper refused", throwsErr(InlyComsecError.openFailed) { _ = try s.mind.open(seq: c.seq, ct: flip(c.ct, 0), now: now) })
            check("c2 live: audit ring has no key material", pp.audit.allSatisfy { $0.event.count < 32 && $0.peer.count < 32 })
        } else { check("c2 live: handshake", false) }
        if let s1 = try? handshake(), let s2 = try? handshake() {
            let a = try! s1.phone.seal(Data("hi".utf8), now: t0), b = try! s2.phone.seal(Data("hi".utf8), now: t0)
            check("c2 live: fresh keys per session", a.ct != b.ct)
        }
        // R1: a session carries data only after the peer's confirm tag verified
        do {
            let (st, hello) = try! InlyComsecHybrid.initiate()
            let m = try! InlyComsecHybrid.respond(syncKey: syncKey, hello: hello, deviceId: "iphone-r1", policy: .init(), now: t0)
            check("R1: responder session unconfirmed: seal and open throw", !m.session.confirmed
                  && throwsErr(InlyComsecError.notConfirmed) { _ = try m.session.seal(Data("x".utf8), now: t0) }
                  && throwsErr(InlyComsecError.notConfirmed) { _ = try m.session.open(seq: 1, ct: Data(count: 32), now: t0) })
            let p = try! InlyComsecHybrid.complete(st, syncKey: syncKey, reply: m.reply, peer: "m", policy: .init(), now: t0)
            check("R1: phone confirmed after confirm_r verified", p.session.confirmed)
            check("R1: responder can't confirm itself with its own tag", throwsErr(InlyComsecError.badConfirm) {
                try m.session.checkConfirm("r", try m.session.confirmTag("r")) } && !m.session.confirmed)
            let early = try! p.session.seal(Data("early".utf8), now: t0)
            check("R1: bad confirm_i leaves the responder unusable", throwsErr(InlyComsecError.badConfirm) {
                try InlyComsecHybrid.finish(m.session, confirmI: flip(p.confirmI, 0), policy: .init()) }
                && throwsErr(InlyComsecError.closed) { _ = try m.session.open(seq: early.seq, ct: early.ct, now: t0) })
            let (st2, hello2) = try! InlyComsecHybrid.initiate()
            let m2 = try! InlyComsecHybrid.respond(syncKey: syncKey, hello: hello2, deviceId: "iphone-r1", policy: .init(), now: t0)
            let p2 = try! InlyComsecHybrid.complete(st2, syncKey: syncKey, reply: m2.reply, peer: "m", policy: .init(), now: t0)
            try! InlyComsecHybrid.finish(m2.session, confirmI: p2.confirmI, policy: .init())
            let r = try! p2.session.seal(Data("ok".utf8), now: t0)
            check("R1: responder confirmed after confirm_i verified, data flows", m2.session.confirmed
                  && (try? m2.session.open(seq: r.seq, ct: r.ct, now: t0)) == Data("ok".utf8))
            let v1r = try! InlyComsecSession.respond(syncKey: syncKey, sid: hello2.sid, ephIPub: Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation, now: t0)
            check("R1: v1 responder also unconfirmed until confirm_i", throwsErr(InlyComsecError.notConfirmed) { _ = try v1r.session.seal(Data("x".utf8), now: t0) })
        }

        // hybrid property: keys change if either secret changes
        do {
            let base = Data(repeating: 7, count: 96)
            func k(_ d: Data) -> Data { bytes(try! InlyComsecHybrid.deriveKeys(ikm: InlySecureBytes(copying: d), transcript: vTr).i2r) }
            check("c2 combiner: depends on the ML-KEM secret", k(base) != k(flip(base, 3)))
            check("c2 combiner: depends on the X25519 secret", k(base) != k(flip(base, 40)))
            check("c2 combiner: depends on sync_key", k(base) != k(flip(base, 70)))
            let tr2 = try! InlyComsecHybrid.transcript(sid: vSid, offer: [v2], selected: v2, ephI: fixedPhone.xPublic,
                                                      ephR: ephR.publicKey.rawRepresentation, kemEK: fixedPhone.encapsulationKey, kemCT: vCT)
            check("c2 combiner: offer list is bound", sha(tr2) != sha(vTr)
                  && bytes(try! InlyComsecHybrid.deriveKeys(ikm: InlySecureBytes(copying: base), transcript: tr2).i2r) != k(base))
        }
        // v1 / v2 AAD separation (same keys, different proto)
        do {
            func sess(_ role: InlyComsecSession.Role, _ proto: String) -> InlyComsecSession {
                let a = InlySecureBytes(copying: Data(repeating: 1, count: 32)), b = InlySecureBytes(copying: Data(repeating: 2, count: 32))
                return InlyComsecSession.testOnlySession(role: role, sid: vSid, send: role == .initiator ? a : b,
                                                         recv: role == .initiator ? b : a,
                                                         confirm: InlySecureBytes(copying: Data(repeating: 3, count: 32)), now: t0, proto: proto)
            }
            let r = try! sess(.initiator, v2).seal(Data("x".utf8), now: t0)
            check("c2: a v2 record does not open as v1", throwsErr(InlyComsecError.openFailed) { _ = try sess(.responder, v1).open(seq: r.seq, ct: r.ct, now: t0) })
            check("c2: a v2 record opens as v2", (try? sess(.responder, v2).open(seq: r.seq, ct: r.ct, now: t0)) == Data("x".utf8))
            check("S2: key schedule only mints v1/v2 sessions", throwsErr(InlyComsecError.badHandshake) {
                _ = try InlyComsecDerivedKeys.derive(ikm: InlySecureBytes(copying: Data(repeating: 1, count: 64)), transcript: Data(), proto: "inly-comsec/v9") })
            let ck = try! InlyComsecDerivedKeys.derive(ikm: InlySecureBytes(copying: Data(repeating: 1, count: 64)), transcript: Data("t".utf8), proto: v2)
            let cs1 = InlyComsecSession.established(ck, role: .initiator, sid: vSid, deviceId: "", now: t0, maxAge: 900, maxMessages: 1024)
            let good = try! cs1.confirmTag("r")
            check("S1: constant-time confirm check accepts the right tag only", (try? cs1.isValidConfirm("r", good)) == true
                  && (try? cs1.isValidConfirm("r", flip(good, 31))) == false && (try? cs1.isValidConfirm("r", good.prefix(16))) == false
                  && (try? cs1.isValidConfirm("i", good)) == false)
            check("c1: v1 AAD bytes unchanged", InlyComsecSession.aad("i2r", sid: vSid, seq: 1) == Data("inly-comsec/v1|i2r|".utf8) + vSid + Data([0,0,0,0,0,0,0,1]))
        }

        // ---- v1 / v2 interop ----
        do {
            let mpol = InlyComsecPolicy()
            let s = try? handshake(mindPol: mpol, offer: [v1])
            check("interop: v1 phone <-> v2 Mind uses exact v1", s?.mind.proto == v1 && s?.phone.proto == v1 && mpol.pinned.isEmpty)
            // v2 phone <-> v1-only Mind: the Mind answers with the plain v1 reply
            let ppol = InlyComsecPolicy()
            let (st, hello) = try! InlyComsecHybrid.initiate()
            let old = try! InlyComsecSession.respond(syncKey: syncKey, sid: hello.sid, ephIPub: hello.eph, now: t0)
            let r = try? InlyComsecHybrid.complete(st, syncKey: syncKey, reply: InlyComsecReply(eph: old.ephRPub, confirm: old.confirmR),
                                                  peer: "old-mind", policy: ppol, now: t0)
            check("interop: v2 phone falls back to v1 with an unpinned v1 Mind (recorded)", r?.session.proto == v1
                  && ppol.audit.last?.event == "v1_fallback" && ppol.pinned.isEmpty)
        }

        // ---- downgrade ----
        do {
            let ppol = InlyComsecPolicy(pinned: ["old-mind"])
            let (st, hello) = try! InlyComsecHybrid.initiate()
            let old = try! InlyComsecSession.respond(syncKey: syncKey, sid: hello.sid, ephIPub: hello.eph, now: t0)
            check("downgrade: pinned Mind answering v1 is refused", throwsErr(InlyComsecHandshakeError.downgradeRefused) {
                _ = try InlyComsecHybrid.complete(st, syncKey: syncKey, reply: InlyComsecReply(eph: old.ephRPub, confirm: old.confirmR),
                                                  peer: "old-mind", policy: ppol, now: t0) })
            let (st2, hello2) = try! InlyComsecHybrid.initiate()
            let old2 = try! InlyComsecSession.respond(syncKey: syncKey, sid: hello2.sid, ephIPub: hello2.eph, now: t0)
            check("downgrade: requireV2 phone refuses any v1 reply", throwsErr(InlyComsecHandshakeError.downgradeRefused) {
                _ = try InlyComsecHybrid.complete(st2, syncKey: syncKey, reply: InlyComsecReply(eph: old2.ephRPub, confirm: old2.confirmR),
                                                  peer: "new", policy: InlyComsecPolicy(requireV2: true), now: t0) })
            check("downgrade: pinned device's stripped (v1) hello refused by Mind", throwsErr(InlyComsecHandshakeError.downgradeRefused) {
                _ = try handshake(mindPol: InlyComsecPolicy(pinned: ["iphone-1"]), offer: [v1]) })
            check("downgrade: requireV2 Mind refuses v1 hello", throwsErr(InlyComsecHandshakeError.downgradeRefused) {
                _ = try handshake(mindPol: InlyComsecPolicy(requireV2: true), offer: [v1]) })
            check("downgrade: hello offering v2 is never answered v1 (even when v1 allowed)",
                  (try? InlyComsecHybrid.chooseVersion(InlyComsecHello(sid: vSid, eph: fixedPhone.xPublic, kemEK: fixedPhone.encapsulationKey,
                                                                       offer: [v1, v2]), peer: "x", policy: .init())) == v2)
            check("downgrade: edited offer list fails key confirmation", throwsErr(InlyComsecError.badConfirm) {
                _ = try handshake(editHello: { $0.offer = [v2] }) })
            check("downgrade: v2 offered without kem_ek refused", throwsErr(InlyComsecError.badHandshake) {
                _ = try handshake(editHello: { $0.kemEK = nil }) })
            check("downgrade: kem_ek without v2 offered refused", throwsErr(InlyComsecError.badHandshake) {
                _ = try handshake(editHello: { $0.offer = [v1] }) })
            check("downgrade: reply 'v2' without kem_ct refused", throwsErr(InlyComsecError.badHandshake) {
                _ = try handshake(editReply: { $0.kemCT = nil }) })
            check("downgrade: v1-shaped reply carrying kem_ct refused", throwsErr(InlyComsecError.badHandshake) {
                _ = try handshake(editReply: { $0.version = nil }) })
            check("downgrade: reply picking an un-offered version refused", throwsErr(InlyComsecError.badHandshake) {
                let (st, _) = try InlyComsecHybrid.initiate(offer: [v1])
                _ = try InlyComsecHybrid.complete(st, syncKey: syncKey, reply: InlyComsecReply(version: v2, eph: fixedPhone.xPublic,
                                                  kemCT: vCT, confirm: Data(count: 32)), peer: "m", policy: .init()) })
            for (n, o) in [("unknown version", [v2, "inly-comsec/v9"]), ("duplicate version", [v2, v2]), ("empty offer", [String]())] {
                check("downgrade: malformed offer (\(n)) refused", throwsErr(InlyComsecError.badHandshake) { _ = try handshake(editHello: { $0.offer = o }) })
            }
            let unpinned = InlyComsecPolicy()
            _ = try? handshake(mindPol: unpinned, editReply: { $0.confirm = flip($0.confirm, 0) })
            check("downgrade: bad handshake does not pin anything", unpinned.pinned.isEmpty)
        }

        // ---- tamper ----
        for pos in [0, 543, 1087] {
            check("tamper: ML-KEM ciphertext bit flip @\(pos) fails confirm", throwsErr(InlyComsecError.badConfirm) {
                _ = try handshake(editReply: { $0.kemCT = flip($0.kemCT!, pos) }) })
        }
        check("tamper: truncated ML-KEM ciphertext refused", throwsErr(InlyComsecError.badHandshake) {
            _ = try handshake(editReply: { $0.kemCT = $0.kemCT!.prefix(1000) }) })
        check("tamper: attacker swaps in its own ML-KEM key", throwsErr(InlyComsecError.badConfirm) {
            let evil = try MLKEM768.PrivateKey()
            _ = try handshake(editHello: { $0.kemEK = evil.publicKey.rawRepresentation }) })
        check("tamper: Mind's X25519 key changed", throwsErr(InlyComsecError.badConfirm) {
            _ = try handshake(editReply: { $0.eph = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation }) })
        check("tamper: confirm_r changed", throwsErr(InlyComsecError.badConfirm) {
            _ = try handshake(editReply: { $0.confirm = flip($0.confirm, 31) }) })
        check("tamper: low-order X25519 point refused", throwsErr(InlyComsecError.badHandshake) {
            _ = try handshake(editHello: { $0.eph = Data(count: 32) }) })
        // M6: the all-zero check itself, independent of whether the X25519 backend already refuses low-order points
        check("M6: COMSEC all-zero X25519 result refused", throwsErr(InlyComsecError.badHandshake) {
            var z = Data(count: 32); try InlyHybridKEM.checkedX25519(&z) })
        check("M6: COMSEC short X25519 result refused and wiped", { () -> Bool in
            var short = Data(repeating: 7, count: 31)
            let threw = throwsErr(InlyComsecError.badHandshake) { try InlyHybridKEM.checkedX25519(&short) }
            return threw && InlyZeroize.isZero(short) }())
        check("M6: COMSEC non-zero X25519 result kept", { () -> Bool in
            var ok = Data(repeating: 9, count: 32)
            return (try? InlyHybridKEM.checkedX25519(&ok)) != nil && ok == Data(repeating: 9, count: 32) }())
        check("tamper: invalid ML-KEM key (bad modulus) refused", throwsErr(InlyComsecError.badHandshake) {
            _ = try handshake(editHello: { $0.kemEK = Data(repeating: 0xFF, count: 1184) }) })
        do {
            let mpol = InlyComsecPolicy()
            let (st, hello) = try! InlyComsecHybrid.initiate()
            let m = try! InlyComsecHybrid.respond(syncKey: syncKey, hello: hello, deviceId: "iphone-1", policy: mpol, now: t0)
            let p = try! InlyComsecHybrid.complete(st, syncKey: syncKey, reply: m.reply, peer: "m", policy: .init(), now: t0)
            check("tamper: bad confirm_i refused, device not pinned", throwsErr(InlyComsecError.badConfirm) {
                try InlyComsecHybrid.finish(m.session, confirmI: flip(p.confirmI, 5), policy: mpol) } && mpol.pinned.isEmpty)
            check("N2: phone handshake keys dropped after use", st.wiped)
            let (bad, badHello) = try! InlyComsecHybrid.initiate()
            let mb = try! InlyComsecHybrid.respond(syncKey: syncKey, hello: badHello, deviceId: "x", policy: .init(), now: t0)
            var br = mb.reply; br.confirm = flip(br.confirm, 1)
            _ = try? InlyComsecHybrid.complete(bad, syncKey: syncKey, reply: br, peer: "m", policy: .init(), now: t0)
            check("N2: phone handshake keys dropped after a failed handshake", bad.wiped)
            check("state: one reply per hello", throwsErr(InlyComsecError.badHandshake) {
                _ = try InlyComsecHybrid.complete(st, syncKey: syncKey, reply: m.reply, peer: "m", policy: .init(), now: t0) })
        }

        // ---- wrong key ----
        check("wrong key: Mind with another sync_key fails confirm", throwsErr(InlyComsecError.badConfirm) {
            _ = try handshake(mindKey: InlySecureBytes(copying: Data(repeating: 9, count: 32))) })
        check("wrong key: ciphertext for another ML-KEM key fails confirm", throwsErr(InlyComsecError.badConfirm) {
            let other = try InlyHybridKEM.Initiator.generate()
            let enc = try other.kem.publicKey.encapsulate()
            _ = try handshake(editReply: { $0.kemCT = enc.encapsulated }) })

        // ---- wire + policy persistence ----
        do {
            let (_, hello) = try! InlyComsecHybrid.initiate()
            check("wire: hello JSON round trip", (try? InlyComsecHello(json: try hello.json())) == hello)
            var o = try! JSONSerialization.jsonObject(with: try! hello.json()) as! [String: Any]; o["extra"] = "x"
            check("wire: unknown hello field refused", throwsErr(InlyComsecError.badHandshake) {
                _ = try InlyComsecHello(json: try JSONSerialization.data(withJSONObject: o)) })
            let rep = InlyComsecReply(version: v2, eph: Data(count: 32), kemCT: vCT, confirm: Data(count: 32))
            check("wire: reply JSON round trip", (try? InlyComsecReply(json: try rep.json())) == rep)
            let pol = InlyComsecPolicy(requireV2: false, pinned: ["mind-1"])
            let enc = pol.encoded()
            let back = InlyComsecPolicy.decode(enc)
            check("policy: persists pins and cutover flag, nothing else", back.pinned == ["mind-1"] && !back.requireV2
                  && Set((try! JSONSerialization.jsonObject(with: enc) as! [String: Any]).keys) == ["pinned", "require_v2"])
            let suite = "inly.pq.test.\(UUID().uuidString)"
            let d = UserDefaults(suiteName: suite)!
            let live = InlyComsecPolicy.load(d)
            live.pin("mind-9")
            check("policy: pin survives relaunch", InlyComsecPolicy.load(d).pinned == ["mind-9"])
            d.removePersistentDomain(forName: suite)
        }

        // ================= Inly Sync v2: cross-library vectors (pyca reference in vectors/) =================
        let sv = vectors("sync-v2-test-vectors.json")
        let si = sv["inputs"] as! [String: Any]
        let iKeys = try! InlySyncPQ.Initiator.fixed(x: unhex(si["x_i_priv"] as! String), kemSeed: unhex(si["kem_seed_d_z"] as! String))
        let aX = try! Curve25519.KeyAgreement.PrivateKey(rawRepresentation: unhex(si["x_a_priv"] as! String))
        let pkA = aX.publicKey.rawRepresentation
        let idI = si["id_i"] as! String, idA = si["id_a"] as! String, code = si["code"] as! String
        let devI = InlySyncPQ.Device(id: idI, name: si["name_i"] as! String, kind: si["kind_i"] as! String)
        let devA = InlySyncPQ.Device(id: idA, name: si["name_a"] as! String, kind: si["kind_a"] as! String)
        let offer = try! InlySyncPQ.encodeOffer(si["offer"] as! [Int])
        func sbytes(_ k: InlySyncSecret) -> Data { (try? k.withBytes { Data($0) }) ?? Data() }
        func kbytes(_ k: SymmetricKey) -> Data { k.withUnsafeBytes { Data($0) } }
        let oldKeyHex = si["old_key"] as! String
        check("s2 vector: pk_i / pk_a / ek", hex(iKeys.pk) == si["pk_i"] as! String && hex(pkA) == si["pk_a"] as! String
              && sha(iKeys.ek) == si["ek_sha256"] as! String)
        do {
            let p = sv["pair"] as! [String: Any]
            let ct = Data(base64Encoded: p["ct_b64"] as! String)!
            let ikm = try! iKeys.ikm(pkA: pkA, ctA: ct)
            check("s2 vector: pair ikm = ML-KEM ss || X25519 ss", hex(sbytes(ikm)) == (p["kem_ss"] as! String) + (p["x25519_ss"] as! String))
            let T = InlySyncPQ.pairTranscript(pkI: iKeys.pk, pkA: pkA, ekI: iKeys.ek, ctA: ct, i: devI, a: devA, offer: offer)
            let K = try! InlySyncPQ.pairKey(ikm: ikm, transcript: T, code: code)
            check("S5: pair ikm wiped after use", ikm.isWiped)
            check("s2 vector: pair transcript (ids, names, kinds, sent offer)", hex(T) == p["transcript"] as! String)
            check("s2 vector: offer actually sent is bound", hex(InlySyncPQ.pairTranscript(pkI: iKeys.pk, pkA: pkA, ekI: iKeys.ek, ctA: ct,
                  i: devI, a: devA, offer: try! InlySyncPQ.encodeOffer([2]))) == p["transcript_offer_2_only"] as! String)
            check("s2: name/kind bound", InlySyncPQ.pairTranscript(pkI: iKeys.pk, pkA: pkA, ekI: iKeys.ek, ctA: ct, i: devI,
                  a: InlySyncPQ.Device(id: idA, name: devA.name, kind: "browser"), offer: offer) != T)
            check("s2 vector: pair key K", hex(sbytes(K)) == p["key"] as! String)
            check("s2 vector: pok i-ok / a-ok", (try? InlySyncPQ.ok("i", key: K, transcript: T)).map(hex) == p["i_ok"] as? String
                  && (try? InlySyncPQ.checkOK("a", key: K, transcript: T, tag: unhex(p["a_ok"] as! String))) == true)
            let n = unhex(si["digit_nonce"] as! String), cs = Array(code)
            check("s2 vector: digit commits bind ek, ct and the sent offer",
                  hex(InlySyncPQ.digitCommit(side: "i", round: 0, digit: cs[0], nonce: n, pkI: iKeys.pk, pkA: pkA, ekI: iKeys.ek, ctA: ct, offer: offer)) == p["commit_i_r0"] as! String
                  && hex(InlySyncPQ.digitCommit(side: "a", round: 5, digit: cs[5], nonce: n, pkI: iKeys.pk, pkA: pkA, ekI: iKeys.ek, ctA: ct, offer: offer)) == p["commit_a_r5"] as! String)
            check("s2: commit changes if ct is swapped", InlySyncPQ.digitCommit(side: "i", round: 0, digit: cs[0], nonce: n, pkI: iKeys.pk, pkA: pkA,
                  ekI: iKeys.ek, ctA: flip(ct, 9), offer: offer) != unhex(p["commit_i_r0"] as! String))
            check("s2 wrong code: different K", (try? InlySyncPQ.pairKey(ikm: try iKeys.ikm(pkA: pkA, ctA: ct), transcript: T, code: "246811")).map(sbytes).map(hex) != p["key"] as? String)
            let badK = try! InlySyncPQ.pairKey(ikm: try! iKeys.ikm(pkA: pkA, ctA: flip(ct, 100)), transcript: T, code: code)
            check("s2 tamper: flipped ct gives a different K (pok fails)", (try? InlySyncPQ.checkOK("a", key: badK, transcript: T, tag: unhex(p["a_ok"] as! String))) == false)

            let r = sv["rekey"] as! [String: Any]
            let rct = Data(base64Encoded: r["ct_b64"] as! String)!
            let old = InlySyncSecret(copying: unhex(oldKeyHex))
            let rT = try! InlySyncPQ.rekeyTranscript(idI: idI, idA: idA, pkI: iKeys.pk, pkA: pkA, ekI: iKeys.ek, ctA: rct, oldKey: old)
            let K2 = try! InlySyncPQ.rekeyKey(ikm: try! iKeys.ikm(pkA: pkA, ctA: rct), oldKey: old, transcript: rT)
            check("s2 vector: re-key transcript and K2", hex(rT) == r["transcript"] as! String && hex(sbytes(K2)) == r["key"] as! String)
            check("s2 vector: re-key oks", (try? InlySyncPQ.ok("i", key: K2, transcript: rT)).map(hex) == r["i_ok"] as? String
                  && (try? InlySyncPQ.ok("a", key: K2, transcript: rT)).map(hex) == r["a_ok"] as? String)

            let s = sv["session"] as! [String: Any]
            let sct = Data(base64Encoded: s["ct_b64"] as! String)!
            let sT = InlySyncPQ.sessionTranscript(idI: idI, idA: idA, epkI: iKeys.pk, epkA: pkA, ekI: iKeys.ek, ctA: sct,
                                                  nI: unhex(si["n_i"] as! String), nA: unhex(si["n_a"] as! String))
            let sk = try! InlySyncPQ.sessionKeys(ikm: try! iKeys.ikm(pkA: pkA, ctA: sct), pairKey: K, transcript: sT)
            check("s2 vector: session transcript and keys", hex(sT) == s["transcript"] as! String
                  && hex(kbytes(sk.i2a)) == s["k_i2a"] as! String && hex(kbytes(sk.a2i)) == s["k_a2i"] as! String)
            check("s2 vector: v2 session proof covers the v2 transcript",
                  (try? InlySyncPQ.checkSessionProof(pairKey: K, transcript: sT, tag: unhex(s["proof_a_ok"] as! String))) == true
                  && (try? InlySyncPQ.checkSessionProof(pairKey: K, transcript: InlySyncPQ.sessionTranscript(idI: idI, idA: idA, epkI: iKeys.pk,
                        epkA: pkA, ekI: iKeys.ek, ctA: flip(sct, 3), nI: unhex(si["n_i"] as! String), nA: unhex(si["n_a"] as! String)),
                        tag: unhex(s["proof_a_ok"] as! String))) == false)
        }

        // ---- Sync v2 live ----
        do {
            let pI = InlySyncPQ.Device(id: "p", name: "Phone", kind: "iphone"), pA = InlySyncPQ.Device(id: "m", name: "Mac", kind: "mac")
            let i = try! InlySyncPQ.Initiator()
            let a = try! InlySyncPQ.accept(pkI: i.pk, ekI: i.ek)
            let T = InlySyncPQ.pairTranscript(pkI: i.pk, pkA: a.pkA, ekI: i.ek, ctA: a.ctA, i: pI, a: pA, offer: offer)
            let kI = try! InlySyncPQ.pairKey(ikm: try! i.ikm(pkA: a.pkA, ctA: a.ctA), transcript: T, code: "135790")
            let kA = try! InlySyncPQ.pairKey(ikm: a.ikm, transcript: T, code: "135790")
            check("s2 live: both sides derive the same K", sbytes(kI) == sbytes(kA) && kI.count == 32)
            let evil = try! InlySyncPQ.Initiator()
            let mitm = try! InlySyncPQ.accept(pkI: i.pk, ekI: evil.ek)
            check("s2 live: ciphertext for a swapped ek gives a different K",
                  sbytes(try! InlySyncPQ.pairKey(ikm: try! i.ikm(pkA: mitm.pkA, ctA: mitm.ctA), transcript: T, code: "135790"))
                  != sbytes(try! InlySyncPQ.pairKey(ikm: mitm.ikm, transcript: T, code: "135790")))
            check("s2: low-order X25519 refused", throwsErr(InlySyncPQError.badInput) { _ = try InlySyncPQ.accept(pkI: Data(count: 32), ekI: i.ek) })
            // M21: the Sync all-zero check itself (BoringSSL already refuses the low-order point above)
            check("M21: Sync all-zero X25519 result refused", throwsErr(InlySyncPQError.badInput) { try InlySyncPQ.requireNonZero(Data(count: 32)) })
            check("M21: Sync non-zero X25519 result accepted", (try? InlySyncPQ.requireNonZero(Data([0, 0, 1] + Data(count: 29)))) != nil)
            check("s2: invalid ek refused", throwsErr(InlySyncPQError.badInput) { _ = try InlySyncPQ.accept(pkI: i.pk, ekI: Data(repeating: 0xFF, count: 1184)) })
            check("s2: short ct refused", throwsErr(InlySyncPQError.badInput) { _ = try i.ikm(pkA: a.pkA, ctA: a.ctA.prefix(10)) })
            check("s2: malformed offers refused", [[], [2, 2], [3, 1], [2, 1, 2]].allSatisfy { o in throwsErr(InlySyncPQError.badInput) { _ = try InlySyncPQ.encodeOffer(o) } })
            let sec = InlySyncSecret(copying: Data(repeating: 7, count: 32)); sec.wipe()
            check("S5: wiped secret is zero and unusable", sec.allZero() && throwsErr(InlySyncPQError.wiped) { _ = try sec.symmetricKey() })

            // negotiation: v1 only by this device's own user choice
            check("s2 negotiation: v2 offer + ct -> v2", (try? InlySyncPQ.initiatorAccepts(pair2Version: 2, hasCiphertext: true, intent: .device)) == 2)
            check("s2 negotiation: v1 pair2 refused unless the user chose to pair a browser here",
                  throwsErr(InlySyncPQError.downgradeRefused) { _ = try InlySyncPQ.initiatorAccepts(pair2Version: 1, hasCiphertext: false, intent: .device) }
                  && (try? InlySyncPQ.initiatorAccepts(pair2Version: 1, hasCiphertext: false, intent: .browserChosenByUser)) == 1
                  && throwsErr(InlySyncPQError.downgradeRefused) { _ = try InlySyncPQ.initiatorAccepts(pair2Version: 1, hasCiphertext: false, intent: .browserChosenByUser, requireV2: true) })
            check("s2 negotiation: 'v2' without ct / v1 with ct refused",
                  throwsErr(InlySyncPQError.badInput) { _ = try InlySyncPQ.initiatorAccepts(pair2Version: 2, hasCiphertext: false, intent: .browserChosenByUser) }
                  && throwsErr(InlySyncPQError.badInput) { _ = try InlySyncPQ.initiatorAccepts(pair2Version: 1, hasCiphertext: true, intent: .browserChosenByUser) })
            check("s2 negotiation: acceptor answers a v2 pair1 with v2 only; v1 only in a user-opened browser window",
                  (try? InlySyncPQ.acceptorVersion(pair1Version: 2, offer: [2, 1], hasEK: true, intent: .browserChosenByUser)) == 2
                  && throwsErr(InlySyncPQError.badInput) { _ = try InlySyncPQ.acceptorVersion(pair1Version: 2, offer: [2, 1], hasEK: false, intent: .device) }
                  && throwsErr(InlySyncPQError.badInput) { _ = try InlySyncPQ.acceptorVersion(pair1Version: 1, offer: [1], hasEK: true, intent: .device) }
                  && throwsErr(InlySyncPQError.downgradeRefused) { _ = try InlySyncPQ.acceptorVersion(pair1Version: 1, offer: nil, hasEK: false, intent: .device) }
                  && (try? InlySyncPQ.acceptorVersion(pair1Version: 1, offer: nil, hasEK: false, intent: .browserChosenByUser)) == 1)
            check("s2 sessions: pq=2 peer never accepted with a v1 session",
                  !InlySyncPQ.sessionAllowed(peerPQ: 2, helloVersion: 1, requireV2: false)
                  && InlySyncPQ.sessionAllowed(peerPQ: 1, helloVersion: 1, requireV2: false)
                  && !InlySyncPQ.sessionAllowed(peerPQ: 1, helloVersion: 1, requireV2: true)
                  && InlySyncPQ.sessionAllowed(peerPQ: 2, helloVersion: 2, requireV2: true))

            // ---- re-key state machines ----
            nonisolated final class Events: @unchecked Sendable {
                private let lock = NSLock(); private var items: [String] = []
                var list: [String] { get { lock.lock(); defer { lock.unlock() }; return items } set { lock.lock(); items = newValue; lock.unlock() } }
                func add(_ e: String) { lock.lock(); items.append(e); lock.unlock() }
            }
            let ev = Events()
            func pairOld() -> (InlySyncSecret, InlySyncSecret) {
                let raw = InlyComsecSession.randomBytes(32)
                return (InlySyncSecret(copying: raw), InlySyncSecret(copying: raw))
            }
            var (oldI, oldA) = pairOld()
            var ri = InlySyncPQ.RekeyInitiator(oldKey: oldI, idI: "p", idA: "m", onSecurityEvent: { ev.add($0) })
            var ra = InlySyncPQ.RekeyAcceptor(oldKey: oldA, idI: "p", idA: "m")
            var o = try! ri.startOnOldKeySession()!
            var ans = try! ra.answer(pkI: o.pk, ekI: o.ek)
            let iok = try! ri.handleAccept(pkA: ans.pkA, ctA: ans.ctA, aOK: ans.aOK)
            check("rekey: I holds K2 but keeps K_old until K2 is proven", ri.newKey != nil && ri.oldKey != nil && !oldI.isWiped)
            let k2A = try! ra.confirm(iOK: iok)
            check("rekey: A stores K2, wipes K_old at once, refuses K_old sessions", oldA.isWiped && !ra.acceptsOldKeySession)
            let k2I = ri.newKeySessionSucceeded()!
            check("rekey: same K2 both sides; I wipes K_old on the first K2 session", sbytes(k2I) == sbytes(k2A) && oldI.isWiped && ri.upgraded)
            var noMore = false
            do { noMore = try ri.startOnOldKeySession() == nil } catch { noMore = false }
            check("rekey: no new re-key once upgraded", noMore)

            // dropped pq-rekey3: A stays on K_old; I retries on the next K_old session, one in flight
            (oldI, oldA) = pairOld()
            ri = InlySyncPQ.RekeyInitiator(oldKey: oldI, idI: "p", idA: "m", onSecurityEvent: { ev.add($0) })
            ra = InlySyncPQ.RekeyAcceptor(oldKey: oldA, idI: "p", idA: "m")
            o = try! ri.startOnOldKeySession()!
            ans = try! ra.answer(pkI: o.pk, ekI: o.ek)
            _ = try! ri.handleAccept(pkA: ans.pkA, ctA: ans.ctA, aOK: ans.aOK)   // pq-rekey3 lost
            check("rekey: lost pq-rekey3 leaves A on K_old", ra.acceptsOldKeySession && !oldA.isWiped)
            o = try! ri.startOnOldKeySession()!                                   // next K_old session retries
            check("rekey: retry discards the unconfirmed K2, one attempt in flight", ri.newKey == nil && ri.inFlightCount == 1 && ri.failures == 1)
            ans = try! ra.answer(pkI: o.pk, ekI: o.ek)
            let k2 = try! ra.confirm(iOK: try! ri.handleAccept(pkA: ans.pkA, ctA: ans.ctA, aOK: ans.aOK))
            check("rekey: retry completes", sbytes(ri.newKeySessionSucceeded()!) == sbytes(k2) && oldI.isWiped && oldA.isWiped)

            // refusal path: A already on K2 refuses a K_old hello -> I drops K_old
            (oldI, oldA) = pairOld()
            ri = InlySyncPQ.RekeyInitiator(oldKey: oldI, idI: "p", idA: "m")
            ra = InlySyncPQ.RekeyAcceptor(oldKey: oldA, idI: "p", idA: "m")
            o = try! ri.startOnOldKeySession()!
            ans = try! ra.answer(pkI: o.pk, ekI: o.ek)
            let k2ofA = try! ra.confirm(iOK: try! ri.handleAccept(pkA: ans.pkA, ctA: ans.ctA, aOK: ans.aOK))
            let tryK2 = ri.keyAfterOldKeyRefused()
            check("R2: a refusal alone wipes nothing", tryK2 != nil && !oldI.isWiped && !ri.upgraded)
            let sT = InlySyncPQ.sessionTranscript(idI: "p", idA: "m", epkI: Data(repeating: 1, count: 32), epkA: Data(repeating: 2, count: 32),
                                                  ekI: Data(), ctA: Data(), nI: Data(count: 32), nA: Data(count: 32))
            let proofFromA = try! InlySyncPQ.sessionProof(pairKey: k2ofA, transcript: sT)
            check("R2: K2 session proof verifies", (try? InlySyncPQ.checkSessionProof(pairKey: tryK2!, transcript: sT, tag: proofFromA)) == true)
            check("R2: K_old wiped only after the K2 session succeeds", ri.newKeySessionSucceeded() != nil && oldI.isWiped && ri.upgraded)

            // forged refusal: A never got pq-rekey3, an attacker sends a refusal
            (oldI, oldA) = pairOld()
            ri = InlySyncPQ.RekeyInitiator(oldKey: oldI, idI: "p", idA: "m")
            ra = InlySyncPQ.RekeyAcceptor(oldKey: oldA, idI: "p", idA: "m")
            o = try! ri.startOnOldKeySession()!
            ans = try! ra.answer(pkI: o.pk, ekI: o.ek)
            _ = try! ri.handleAccept(pkA: ans.pkA, ctA: ans.ctA, aOK: ans.aOK)   // pq-rekey3 dropped
            let forged = ri.keyAfterOldKeyRefused()!
            let proofOld = try! InlySyncPQ.sessionProof(pairKey: oldA, transcript: sT)  // A still answers with K_old
            let k2ok = (try? InlySyncPQ.checkSessionProof(pairKey: forged, transcript: sT, tag: proofOld)) == true
            if !k2ok { ri.newKeySessionFailed() }
            check("R3: forged refusal -> K2 session fails, counted, K2 and K_old both kept", !k2ok && !oldI.isWiped
                  && ri.oldKey != nil && ri.newKey != nil && ri.failures == 1 && ra.acceptsOldKeySession
                  && (try? InlySyncPQ.checkSessionProof(pairKey: oldI, transcript: sT, tag: proofOld)) == true)
            ri.newKeySessionFailed()
            check("R3: a repeated K2 failure on the same K2 isn't counted twice", ri.failures == 1 && ri.newKey != nil)
            check("R3: K2 dropped only when a K_old session succeeds; re-key retried, not double-counted",
                  (try? ri.startOnOldKeySession()) != nil && ri.newKey == nil && ri.oldKey != nil && ri.failures == 1 && ri.inFlightCount == 1)

            // R3: A already stored K2 (wiped K_old); forged refusal + one blocked K2 session must leave the pair recoverable
            (oldI, oldA) = pairOld()
            ri = InlySyncPQ.RekeyInitiator(oldKey: oldI, idI: "p", idA: "m")
            ra = InlySyncPQ.RekeyAcceptor(oldKey: oldA, idI: "p", idA: "m")
            o = try! ri.startOnOldKeySession()!
            ans = try! ra.answer(pkI: o.pk, ekI: o.ek)
            let k2Stored = try! ra.confirm(iOK: try! ri.handleAccept(pkA: ans.pkA, ctA: ans.ctA, aOK: ans.aOK))
            _ = ri.keyAfterOldKeyRefused()!          // forged refusal
            ri.newKeySessionFailed()                 // K2 hello2 blocked by the attacker
            check("R3: after forged refusal + blocked K2 session, I still holds K2 and K_old", !ra.acceptsOldKeySession
                  && ri.newKey != nil && ri.oldKey != nil && !oldI.isWiped && ri.failures == 1)
            let retryK2 = ri.keyAfterOldKeyRefused()!  // A refuses the next K_old hello for real -> try K2 again
            let proofK2 = try! InlySyncPQ.sessionProof(pairKey: k2Stored, transcript: sT)
            check("R3: next K2 session succeeds, pair recovers, K_old wiped", (try? InlySyncPQ.checkSessionProof(pairKey: retryK2, transcript: sT, tag: proofK2)) == true
                  && ri.newKeySessionSucceeded() != nil && ri.upgraded && oldI.isWiped)

            // M15: an attempt nobody answered is abandoned (and counted) by the next K_old session; one in flight
            let ev15 = Events()
            (oldI, oldA) = pairOld()
            ri = InlySyncPQ.RekeyInitiator(oldKey: oldI, idI: "p", idA: "m", onSecurityEvent: { ev15.add($0) })
            ra = InlySyncPQ.RekeyAcceptor(oldKey: oldA, idI: "p", idA: "m")
            let o15a = try! ri.startOnOldKeySession()!                                // pq-rekey1 lost
            check("M15: a fresh attempt is not a failure yet", ri.failures == 0 && ri.inFlightCount == 1)
            let o15b = try! ri.startOnOldKeySession()!                                // next K_old session
            check("M15: unanswered attempt abandoned and counted, one in flight", ri.failures == 1 && ri.inFlightCount == 1 && o15b.ek != o15a.ek)
            let stale = try! ra.answer(pkI: o15a.pk, ekI: o15a.ek)                    // late pq-rekey2 for the old attempt
            check("M15: late answer to the abandoned attempt refused, K_old kept",
                  throwsErr(InlySyncPQError.auth) { _ = try ri.handleAccept(pkA: stale.pkA, ctA: stale.ctA, aOK: stale.aOK) }
                  && ri.newKey == nil && !oldI.isWiped && ri.failures == 2)
            _ = try! ri.startOnOldKeySession()!                                       // in flight was cleared: not counted
            _ = try! ri.startOnOldKeySession()!                                       // abandoned again: counted
            check("M15: abandoned attempts reach the threshold, one internal event", ri.failures == 3 && ev15.list == ["sync_rekey_failing"])
            let o15c = try! ri.startOnOldKeySession()!
            let ans15 = try! ra.answer(pkI: o15c.pk, ekI: o15c.ek)
            let k15 = try! ra.confirm(iOK: try! ri.handleAccept(pkA: ans15.pkA, ctA: ans15.ctA, aOK: ans15.aOK))
            check("M15: the newest attempt still completes", sbytes(ri.newKeySessionSucceeded()!) == sbytes(k15) && ri.upgraded && oldI.isWiped)

            // R3h: a K_old session resets "K2 failure counted", so a failure on the next K2 is counted again
            (oldI, oldA) = pairOld()
            ri = InlySyncPQ.RekeyInitiator(oldKey: oldI, idI: "p", idA: "m")
            ra = InlySyncPQ.RekeyAcceptor(oldKey: oldA, idI: "p", idA: "m")
            o = try! ri.startOnOldKeySession()!
            ans = try! ra.answer(pkI: o.pk, ekI: o.ek)
            _ = try! ri.handleAccept(pkA: ans.pkA, ctA: ans.ctA, aOK: ans.aOK)        // pq-rekey3 lost: A stays on K_old
            ri.newKeySessionFailed()                                                  // K2 session fails: counted once
            check("R3h: first K2 failure counted", ri.failures == 1)
            o = try! ri.startOnOldKeySession()!                                       // K_old session OK: K2 dropped
            check("R3h: K_old session drops K2 without double-counting", ri.newKey == nil && ri.failures == 1)
            ans = try! ra.answer(pkI: o.pk, ekI: o.ek)
            _ = try! ri.handleAccept(pkA: ans.pkA, ctA: ans.ctA, aOK: ans.aOK)        // a new K2', pq-rekey3 lost again
            ri.newKeySessionFailed()
            check("R3h: a failure on the new K2 is counted (flag was reset)", ri.failures == 2 && ri.newKey != nil && !oldI.isWiped)
            _ = try! ri.startOnOldKeySession()!
            check("R3h: and not counted twice on the next K_old session", ri.failures == 2 && ri.newKey == nil)

            // tamper / wrong key / repeated failures -> one internal event, nothing user-visible
            ev.list = []
            (oldI, oldA) = pairOld()
            ri = InlySyncPQ.RekeyInitiator(oldKey: oldI, idI: "p", idA: "m", onSecurityEvent: { ev.add($0) })
            let wrongA = InlySyncPQ.RekeyAcceptor(oldKey: InlySyncSecret(copying: Data(repeating: 1, count: 32)), idI: "p", idA: "m")
            var authFails = 0
            for _ in 0..<4 {
                let off = try! ri.startOnOldKeySession()!
                let w = try! wrongA.answer(pkI: off.pk, ekI: off.ek)
                if throwsErr(InlySyncPQError.auth, { _ = try ri.handleAccept(pkA: w.pkA, ctA: w.ctA, aOK: w.aOK) }) { authFails += 1 }
            }
            check("rekey wrong old key: every attempt refused, K_old kept", authFails == 4 && ri.newKey == nil && !oldI.isWiped)
            check("rekey: one internal event after 3 failures", ri.failures == 4 && ev.list == ["sync_rekey_failing"])
            let off = try! ri.startOnOldKeySession()!
            let rightA = InlySyncPQ.RekeyAcceptor(oldKey: InlySyncSecret(copying: sbytes(oldI)), idI: "p", idA: "m")
            let good = try! rightA.answer(pkI: off.pk, ekI: off.ek)
            check("rekey tamper: flipped ct refused", throwsErr(InlySyncPQError.auth) { _ = try ri.handleAccept(pkA: good.pkA, ctA: flip(good.ctA, 5), aOK: good.aOK) })
            check("rekey: accept without an offer in flight refused", throwsErr(InlySyncPQError.noRekeyInFlight) { _ = try ri.handleAccept(pkA: good.pkA, ctA: good.ctA, aOK: good.aOK) })
            let ra2 = InlySyncPQ.RekeyAcceptor(oldKey: InlySyncSecret(copying: Data(repeating: 2, count: 32)), idI: "p", idA: "m")
            let ri2 = InlySyncPQ.RekeyInitiator(oldKey: InlySyncSecret(copying: Data(repeating: 2, count: 32)), idI: "p", idA: "m")
            let o2 = try! ri2.startOnOldKeySession()!
            _ = try! ra2.answer(pkI: o2.pk, ekI: o2.ek)
            check("rekey: bad i-ok refused, A keeps K_old", throwsErr(InlySyncPQError.auth) { _ = try ra2.confirm(iOK: Data(count: 32)) } && ra2.acceptsOldKeySession)
        }

        // ================= InlyPQRoute: admit() on real handshakes =================
        do {
            let host = "api.inly-si.com"
            let sk = InlySecureBytes(copying: InlyComsecSession.randomBytes(32))
            func handshake(offer: [String], mindPolicy: InlyComsecPolicy) throws -> (InlyComsecSession, InlyComsecSession) {
                let (st, hello) = try InlyComsecHybrid.initiate(offer: offer)
                let m = try InlyComsecHybrid.respond(syncKey: sk, hello: hello, deviceId: "d", policy: mindPolicy)
                let c = try InlyComsecHybrid.complete(st, syncKey: sk, reply: m.reply, peer: "mind", policy: InlyComsecPolicy())
                return (c.session, m.session)
            }
            let (hy, _) = try! handshake(offer: [v2, v1], mindPolicy: InlyComsecPolicy())
            check("route: hybrid session admitted for an Inly host", (try? InlyPQRoute.admit(hy, host: host)) == .hybridX25519MLKEM768)
            check("route: admitting twice is allowed and logs once", (try? InlyPQRoute.admit(hy, host: host)) == .hybridX25519MLKEM768)
            let (cl, _) = try! handshake(offer: [v1], mindPolicy: InlyComsecPolicy())
            check("route: classical session to an Inly host refused (downgrade)",
                  throwsErr(InlyComsecHandshakeError.downgradeRefused) { try InlyPQRoute.admit(cl, host: host) })
            check("route: refused session is closed", throwsErr(InlyComsecError.closed) { _ = try cl.seal(Data([1])) })
            let (cl2, _) = try! handshake(offer: [v1], mindPolicy: InlyComsecPolicy())
            check("route: classical session to a non-Inly host is not this layer's call", (try? InlyPQRoute.admit(cl2, host: "example.org")) == .classicalX25519)
            check("route: hybrid suite label", InlyPQRoute.suite(forProto: v2) == .hybridX25519MLKEM768 && InlyPQRoute.suite(forProto: "x") == .classicalX25519)
            // tamper: a flipped ML-KEM ciphertext never yields a session to admit
            let (st, hello) = try! InlyComsecHybrid.initiate(offer: [v2, v1])
            let m = try! InlyComsecHybrid.respond(syncKey: sk, hello: hello, deviceId: "d", policy: InlyComsecPolicy())
            let bad = InlyComsecReply(version: m.reply.version, eph: m.reply.eph, kemCT: flip(m.reply.kemCT!, 7), confirm: m.reply.confirm)
            check("route: tampered ciphertext gives no session", (try? InlyComsecHybrid.complete(st, syncKey: sk, reply: bad, peer: "mind", policy: InlyComsecPolicy())) == nil)
        }

        // ---- export Swift-made handshakes for the Python cross-check ----
        if let path = ProcessInfo.processInfo.environment["INLY_PQ_EXPORT"] {
            var comsec: [[String: Any]] = [], pairs: [[String: Any]] = []
            for _ in 0..<3 {
                let sk = InlySecureBytes(copying: InlyComsecSession.randomBytes(32))
                let sid = InlyComsecSession.randomBytes(16)
                let hello = InlyComsecHello(sid: sid, eph: fixedPhone.xPublic, kemEK: fixedPhone.encapsulationKey, offer: [v2, v1])
                let m = try! InlyComsecHybrid.respond(syncKey: sk, hello: hello, deviceId: "d", policy: .init())
                let tr = try! InlyComsecHybrid.transcript(sid: sid, offer: [v2, v1], selected: v2, ephI: fixedPhone.xPublic,
                                                         ephR: m.reply.eph, kemEK: fixedPhone.encapsulationKey, kemCT: m.reply.kemCT!)
                let k = try! InlyComsecHybrid.deriveKeys(ikm: try! fixedPhone.finish(peerX: m.reply.eph, ciphertext: m.reply.kemCT!, extra: sk), transcript: tr)
                comsec.append(["sid": hex(sid), "eph_r": hex(m.reply.eph), "kem_ct": hex(m.reply.kemCT!), "sync_key": hex(bytes(sk)),
                               "offer": [v2, v1], "selected": v2, "k_i2r": hex(bytes(k.i2r)), "k_r2i": hex(bytes(k.r2i)),
                               "k_confirm": hex(bytes(k.confirm)), "confirm_r": hex(m.reply.confirm)])
                let a = try! InlySyncPQ.accept(pkI: iKeys.pk, ekI: iKeys.ek)
                let T = InlySyncPQ.pairTranscript(pkI: iKeys.pk, pkA: a.pkA, ekI: iKeys.ek, ctA: a.ctA, i: devI, a: devA, offer: offer)
                let K = try! InlySyncPQ.pairKey(ikm: a.ikm, transcript: T, code: code)
                pairs.append(["pk_a": hex(a.pkA), "ct": hex(a.ctA), "transcript": hex(T), "key": hex(sbytes(K)),
                              "a_ok": hex(try! InlySyncPQ.ok("a", key: K, transcript: T))])
            }
            let doc: [String: Any] = ["note": "TEST-ONLY", "comsec": comsec, "sync_pair": pairs]
            try! JSONSerialization.data(withJSONObject: doc, options: [.sortedKeys]).write(to: URL(fileURLWithPath: path))
            print("exported \(comsec.count + pairs.count) Swift-made handshakes")
        }

        print("\(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
