// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// inly-comsec/v2, client side (Inly Hub): hybrid X25519 + ML-KEM-768 session handshake with explicit v1/v2 handling.
// Byte-for-byte match with the Python reference (mind-gateway/inly_mind_comsec/hybrid.py, COMSEC-SPEC.md section 5;
// vectors copied to TESTING/unit/vectors/comsec-v2-test-vectors.json). Record layer, rotation and revocation are v1's;
// only the session IKM, transcript and record AAD prefix change.
//
// hello  (phone -> Mind) = {sid, eph, kem_ek, offer: [v2, v1]}
// reply  (Mind -> phone) = v2: {version: v2, eph, kem_ct, confirm}   v1: exactly the v1 reply {eph, confirm}
// finish (phone -> Mind) = confirm_i, checked before the session carries data
// transcript = "inly-comsec/v2|session|" || sid || enc(offer) || enc(selected) || eph_i || eph_r || kem_ek || kem_ct
// salt = SHA-256(transcript); ikm = ML-KEM ss || X25519 ss || sync_key; HKDF-SHA256 "inly-comsec/v2 session i2r|r2i|confirm"
//
// No silent downgrade:
//  * a hello that offers v2 is answered with v2 or refused (this side never answers it with v1);
//  * a reply that says v2 without kem_ct, mixes v1/v2 fields, or picks an un-offered version is refused;
//  * the whole offer and the selected version are in the transcript, so editing either fails key confirmation;
//  * a peer that completed one confirmed v2 session is pinned (persisted, no secrets) and v1 with it is refused;
//  * requireV2 is the global cutover once every paired device runs v2.
// Decisions go to an in-memory audit ring (no key material). Nothing here is shown to the user.
#if !INLY_ADMIN
import CryptoKit
import Foundation

nonisolated enum InlyComsecVersion {
    static let v1 = "inly-comsec/v1"
    static let v2 = "inly-comsec/v2"
    static let supported = [v2, v1]  // preference order
}

nonisolated enum InlyComsecHandshakeError: Error, Equatable {
    case downgradeRefused
}

// MARK: - Policy (the one place v1 vs v2 is decided)

nonisolated final class InlyComsecPolicy: @unchecked Sendable {
    struct Event: Equatable, Sendable { let event: String; let peer: String; let version: String? }
    static let defaultsKey = InlySettingsKey.comsecV2Policy.rawValue  // pins only; cleared with the other Hub settings

    private let lock = NSLock()
    private var _requireV2: Bool
    private var _pinned: Set<String>
    private var _audit: [Event] = []
    private let onChange: (@Sendable (Data) -> Void)?

    init(requireV2: Bool = false, pinned: Set<String> = [], onChange: (@Sendable (Data) -> Void)? = nil) {
        _requireV2 = requireV2; _pinned = pinned; self.onChange = onChange
    }

    var requireV2: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _requireV2 }
        set { lock.lock(); _requireV2 = newValue; lock.unlock(); persist() }
    }
    var pinned: Set<String> { lock.lock(); defer { lock.unlock() }; return _pinned }
    var audit: [Event] { lock.lock(); defer { lock.unlock() }; return _audit }

    func record(_ event: String, _ peer: String, _ version: String? = nil) {
        lock.lock(); defer { lock.unlock() }
        _audit.append(Event(event: event, peer: peer, version: version))
        if _audit.count > 256 { _audit.removeFirst(_audit.count - 256) }
    }

    func allowV1(_ peer: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return !_requireV2 && !_pinned.contains(peer)
    }

    func pin(_ peer: String) {
        guard !peer.isEmpty else { return }
        lock.lock(); let added = _pinned.insert(peer).inserted; lock.unlock()
        if added { persist() }
    }

    /// {"pinned": [...], "require_v2": bool}: same shape as the Python ComsecPolicy.to_dict(). No secrets.
    func encoded() -> Data {
        lock.lock(); defer { lock.unlock() }
        let obj: [String: Any] = ["require_v2": _requireV2, "pinned": _pinned.sorted()]
        return (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data()
    }

    static func decode(_ data: Data?, onChange: (@Sendable (Data) -> Void)? = nil) -> InlyComsecPolicy {
        guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return InlyComsecPolicy(onChange: onChange)
        }
        return InlyComsecPolicy(requireV2: obj["require_v2"] as? Bool ?? false,
                                pinned: Set(obj["pinned"] as? [String] ?? []), onChange: onChange)
    }

    /// Pins survive relaunch so a pinned Mind can never be talked down to v1 later.
    static func load(_ defaults: UserDefaults = .standard) -> InlyComsecPolicy {
        nonisolated(unsafe) let d = defaults
        return decode(defaults.data(forKey: defaultsKey)) { d.set($0, forKey: defaultsKey) }
    }

    private func persist() { onChange?(encoded()) }
}

// MARK: - Wire messages (JSON, binary as base64; strict field sets)

nonisolated struct InlyComsecHello: Equatable, Sendable {
    var sid: Data
    var eph: Data
    var kemEK: Data?
    var offer: [String]?

    func json() throws -> Data {
        var o: [String: Any] = ["sid": sid.base64EncodedString(), "eph": eph.base64EncodedString()]
        if let kemEK { o["kem_ek"] = kemEK.base64EncodedString() }
        if let offer { o["offer"] = offer }
        return try JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])
    }

    init(sid: Data, eph: Data, kemEK: Data? = nil, offer: [String]? = nil) {
        self.sid = sid; self.eph = eph; self.kemEK = kemEK; self.offer = offer
    }

    init(json: Data) throws {
        guard let o = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              Set(o.keys).isSubset(of: ["sid", "eph", "kem_ek", "offer"]),
              let s = (o["sid"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let e = (o["eph"] as? String).flatMap({ Data(base64Encoded: $0) }) else { throw InlyComsecError.badHandshake }
        sid = s; eph = e
        if let k = o["kem_ek"] {
            guard let ks = k as? String, let kd = Data(base64Encoded: ks) else { throw InlyComsecError.badHandshake }
            kemEK = kd
        }
        if let f = o["offer"] {
            guard let fs = f as? [String] else { throw InlyComsecError.badHandshake }
            offer = fs
        }
    }
}

nonisolated struct InlyComsecReply: Equatable, Sendable {
    var version: String?
    var eph: Data
    var kemCT: Data?
    var confirm: Data

    init(version: String? = nil, eph: Data, kemCT: Data? = nil, confirm: Data) {
        self.version = version; self.eph = eph; self.kemCT = kemCT; self.confirm = confirm
    }

    func json() throws -> Data {
        var o: [String: Any] = ["eph": eph.base64EncodedString(), "confirm": confirm.base64EncodedString()]
        if let version { o["version"] = version }
        if let kemCT { o["kem_ct"] = kemCT.base64EncodedString() }
        return try JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])
    }

    init(json: Data) throws {
        guard let o = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              Set(o.keys).isSubset(of: ["version", "eph", "kem_ct", "confirm"]),
              let e = (o["eph"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let c = (o["confirm"] as? String).flatMap({ Data(base64Encoded: $0) }) else { throw InlyComsecError.badHandshake }
        eph = e; confirm = c
        if let v = o["version"] { guard let vs = v as? String else { throw InlyComsecError.badHandshake }; version = vs }
        if let k = o["kem_ct"] {
            guard let ks = k as? String, let kd = Data(base64Encoded: ks) else { throw InlyComsecError.badHandshake }
            kemCT = kd
        }
    }
}

// MARK: - Handshake

nonisolated enum InlyComsecHybrid {
    private static func encStr(_ s: String) throws -> Data {
        let b = Data(s.utf8)
        guard b.count <= 255 else { throw InlyComsecError.badHandshake }
        return Data([UInt8(b.count)]) + b
    }

    private static func encList(_ xs: [String]) throws -> Data {
        guard xs.count <= 255 else { throw InlyComsecError.badHandshake }
        return try xs.reduce(Data([UInt8(xs.count)])) { $0 + (try encStr($1)) }
    }

    static func transcript(sid: Data, offer: [String], selected: String, ephI: Data, ephR: Data,
                           kemEK: Data, kemCT: Data) throws -> Data {
        guard sid.count == InlyComsec.sidLength, ephI.count == InlyHybridKEM.x25519Length,
              ephR.count == InlyHybridKEM.x25519Length, kemEK.count == InlyHybridKEM.encapsulationKeyLength,
              kemCT.count == InlyHybridKEM.ciphertextLength else { throw InlyComsecError.badHandshake }
        return Data("\(InlyComsecVersion.v2)|session|".utf8) + sid + (try encList(offer)) + (try encStr(selected))
            + ephI + ephR + kemEK + kemCT
    }

    /// HKDF over ikm (ML-KEM ss || X25519 ss || sync_key) with salt = SHA-256(transcript).
    /// Labels "inly-comsec/v2 session i2r|r2i|confirm". Wipes ikm.
    static func deriveKeys(ikm: InlySecureBytes, transcript: Data) throws -> InlyComsecDerivedKeys {
        try InlyComsecDerivedKeys.derive(ikm: ikm, transcript: transcript, proto: InlyComsecVersion.v2)
    }

    static func validOffer(_ offer: [String]) -> Bool {
        !offer.isEmpty && Set(offer).count == offer.count && offer.allSatisfy(InlyComsecVersion.supported.contains)
    }

    /// Phone-side state for one handshake (ephemeral X25519 + one-time ML-KEM key).
    /// Phone-side state for one handshake. complete() drops both private keys when it returns or throws
    /// (CryptoKit zeroes key storage on release), so a failed handshake keeps nothing.
    nonisolated final class InitiatorState: @unchecked Sendable {
        let sid: Data
        let offer: [String]
        private(set) var v1Key: Curve25519.KeyAgreement.PrivateKey?
        private(set) var hybrid: InlyHybridKEM.Initiator?
        fileprivate(set) var used = false

        init(sid: Data, offer: [String], v1Key: Curve25519.KeyAgreement.PrivateKey, hybrid: InlyHybridKEM.Initiator?) {
            self.sid = sid; self.offer = offer; self.v1Key = v1Key; self.hybrid = hybrid
        }

        func wipe() { v1Key = nil; hybrid = nil }
        var wiped: Bool { v1Key == nil && hybrid == nil }
    }

    // MARK: phone (initiator)

    static func initiate(offer: [String] = InlyComsecVersion.supported, hybrid: InlyHybridKEM.Initiator? = nil,
                         sid: Data = InlyComsecSession.randomBytes(InlyComsec.sidLength))
        throws -> (state: InitiatorState, hello: InlyComsecHello) {
        guard validOffer(offer) else { throw InlyComsecError.badHandshake }
        if offer.contains(InlyComsecVersion.v2) {
            let h = try hybrid ?? InlyHybridKEM.Initiator.generate()
            let st = InitiatorState(sid: sid, offer: offer, v1Key: h.x, hybrid: h)
            return (st, InlyComsecHello(sid: sid, eph: h.xPublic, kemEK: h.encapsulationKey, offer: offer))
        }
        let k = hybrid?.x ?? Curve25519.KeyAgreement.PrivateKey()
        return (InitiatorState(sid: sid, offer: offer, v1Key: k, hybrid: nil),
                InlyComsecHello(sid: sid, eph: k.publicKey.rawRepresentation))
    }

    /// Phone side: checks Mind's reply, refuses downgrade and malformed replies, returns the session and confirm_i.
    /// `peer` is the Mind id used for pinning.
    static func complete(_ st: InitiatorState, syncKey: InlySecureBytes, reply: InlyComsecReply, peer: String,
                         policy: InlyComsecPolicy, deviceId: String = "", now: Date = .now,
                         maxAge: TimeInterval = InlyComsec.rotateAfterSeconds,
                         maxMessages: Int = InlyComsec.rotateAfterMessages)
        throws -> (session: InlyComsecSession, confirmI: Data) {
        guard !st.used else { throw InlyComsecError.badHandshake }  // one reply per hello
        st.used = true
        let v1Key = st.v1Key, hybrid = st.hybrid
        st.wipe()
        let version = reply.version ?? InlyComsecVersion.v1
        guard st.offer.contains(version) else { throw InlyComsecError.badHandshake }
        if version == InlyComsecVersion.v2 {
            guard let ct = reply.kemCT, ct.count == InlyHybridKEM.ciphertextLength,
                  reply.eph.count == InlyHybridKEM.x25519Length, let h = hybrid else {
                throw InlyComsecError.badHandshake  // "v2" that would complete only X25519 is refused
            }
            let tr = try transcript(sid: st.sid, offer: st.offer, selected: version, ephI: h.xPublic, ephR: reply.eph,
                                    kemEK: h.encapsulationKey, kemCT: ct)
            let ikm = try h.finish(peerX: reply.eph, ciphertext: ct, extra: syncKey)
            let k = try deriveKeys(ikm: ikm, transcript: tr)
            let s = InlyComsecSession.established(k, role: .initiator, sid: st.sid, deviceId: deviceId, now: now,
                                                  maxAge: maxAge, maxMessages: maxMessages)
            do { try s.checkConfirm("r", reply.confirm) } catch {  // marks the session confirmed on success
                s.close(); policy.record("bad_confirm", peer, version); throw InlyComsecError.badConfirm
            }
            policy.pin(peer)
            policy.record("session_v2", peer, version)
            return (s, try s.confirmTag("i"))
        }
        // v1 reply: must be exactly v1-shaped, and only if this peer may still use v1.
        guard reply.kemCT == nil, reply.version == nil || reply.version == InlyComsecVersion.v1 else {
            throw InlyComsecError.badHandshake
        }
        guard policy.allowV1(peer) else {
            policy.record("downgrade_refused", peer, InlyComsecVersion.v1)
            throw InlyComsecHandshakeError.downgradeRefused
        }
        guard let v1Key else { throw InlyComsecError.badHandshake }
        let r = try InlyComsecSession.complete(priv: v1Key, syncKey: syncKey, sid: st.sid, ephRPub: reply.eph,
                                               confirmR: reply.confirm, deviceId: deviceId, now: now,
                                               maxAge: maxAge, maxMessages: maxMessages)
        policy.record("v1_fallback", peer, InlyComsecVersion.v1)
        return r
    }

    // MARK: Mind (responder) - parity with the Python reference and for tests

    static func chooseVersion(_ hello: InlyComsecHello, peer: String, policy: InlyComsecPolicy) throws -> String {
        let offer = hello.offer ?? [InlyComsecVersion.v1]
        guard validOffer(offer) else { throw InlyComsecError.badHandshake }
        let v2Offered = offer.contains(InlyComsecVersion.v2)
        if v2Offered != (hello.kemEK != nil) { throw InlyComsecError.badHandshake }  // never ignore a PQ key
        if v2Offered { return InlyComsecVersion.v2 }  // advertised hybrid: v2 or nothing
        if policy.allowV1(peer) { return InlyComsecVersion.v1 }
        policy.record("downgrade_refused", peer, InlyComsecVersion.v1)
        throw InlyComsecHandshakeError.downgradeRefused
    }

    static func respond(syncKey: InlySecureBytes, hello: InlyComsecHello, deviceId: String, policy: InlyComsecPolicy,
                        now: Date = .now, priv: Curve25519.KeyAgreement.PrivateKey = .init(),
                        maxAge: TimeInterval = InlyComsec.rotateAfterSeconds,
                        maxMessages: Int = InlyComsec.rotateAfterMessages)
        throws -> (session: InlyComsecSession, reply: InlyComsecReply) {
        let version = try chooseVersion(hello, peer: deviceId, policy: policy)
        if version == InlyComsecVersion.v1 {
            policy.record("v1_peer", deviceId, version)
            let r = try InlyComsecSession.respond(syncKey: syncKey, sid: hello.sid, ephIPub: hello.eph, deviceId: deviceId,
                                                  now: now, priv: priv, maxAge: maxAge, maxMessages: maxMessages)
            return (r.session, InlyComsecReply(eph: r.ephRPub, confirm: r.confirmR))
        }
        guard let ek = hello.kemEK, hello.sid.count == InlyComsec.sidLength else { throw InlyComsecError.badHandshake }
        let offer = hello.offer ?? []
        let r = try InlyHybridKEM.respond(peerX: hello.eph, encapsulationKey: ek, x: priv, extra: syncKey)
        let tr: Data
        do {
            tr = try transcript(sid: hello.sid, offer: offer, selected: version, ephI: hello.eph, ephR: r.xPublic,
                                kemEK: ek, kemCT: r.ciphertext)
        } catch { r.ikm.wipe(); throw error }
        let k = try deriveKeys(ikm: r.ikm, transcript: tr)
        let s = InlyComsecSession.established(k, role: .responder, sid: hello.sid, deviceId: deviceId, now: now,
                                              maxAge: maxAge, maxMessages: maxMessages)
        return (s, InlyComsecReply(version: version, eph: r.xPublic, kemCT: r.ciphertext, confirm: try s.confirmTag("r")))
    }

    /// Responder: key confirmation from the phone; pins the device to v2 only after it succeeds.
    static func finish(_ s: InlyComsecSession, confirmI: Data, policy: InlyComsecPolicy) throws {
        do { try s.checkConfirm("i", confirmI) } catch {
            policy.record("bad_confirm", s.deviceId, s.proto); throw error
        }
        if s.proto == InlyComsecVersion.v2 {
            policy.pin(s.deviceId)
            policy.record("session_v2", s.deviceId, s.proto)
        }
    }
}
#endif
