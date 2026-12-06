// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Sync v2 (DRAFT, not wired): hybrid X25519 + ML-KEM-768 pairing, silent re-key of v1 pairings, and v2 session
// keys. Spec: INLY-SYNC-PROTOCOL.md section 12 and docs/PQ-HYBRID-KEY-EXCHANGE.md. Vectors: TESTING/unit/vectors/.
//
// Why first: a v1 pairing derives the long-term key K from X25519 plus a 6-digit code. Someone who recorded the
// pairing and can later break X25519 tries all 10^6 codes and gets K, and with it every session ever keyed from K.
// v2 adds an ML-KEM-768 secret to K, so a recording alone is not enough.
//
// Self-contained (CryptoKit + Foundation, the same lp/H/MAC helpers as InlySyncCrypto) so it can sit next to
// InlySyncCore in Inly Admin and the Mac relay once Ry OKs touching those. Not part of any build target today;
// TESTING/unit/run-pq-hybrid-tests.sh compiles it for the tests.
// Secrets: shared secrets, ikm and long-term keys live in InlySyncSecret (one heap copy, zeroed on wipe and deinit);
// session keys are CryptoKit SymmetricKeys. Nothing here logs, prints or shows anything to the user.
import CryptoKit
import Foundation
#if canImport(Darwin)
import Darwin
#endif

public nonisolated enum InlySyncPQError: Error, Equatable {
    case badInput, auth, downgradeRefused, wiped, noRekeyInFlight
}

/// Fixed-size secret buffer: one copy, zeroed on wipe() and deinit.
public nonisolated final class InlySyncSecret: @unchecked Sendable {
    private let buffer: UnsafeMutableRawBufferPointer
    private let lock = NSLock()
    private var wipedFlag = false
    public let count: Int

    public init(count: Int) {
        self.count = count
        buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: max(count, 1), alignment: 16)
        buffer.initializeMemory(as: UInt8.self, repeating: 0)
    }

    public convenience init(copying bytes: some ContiguousBytes) {
        let n = bytes.withUnsafeBytes { $0.count }
        self.init(count: n)
        bytes.withUnsafeBytes { src in if n > 0 { buffer.baseAddress!.copyMemory(from: src.baseAddress!, byteCount: n) } }
    }

    /// Concatenation of several secrets/byte ranges into one buffer (no intermediate Data).
    static func joined(_ parts: [UnsafeRawBufferPointer]) -> InlySyncSecret {
        let s = InlySyncSecret(count: parts.reduce(0) { $0 + $1.count })
        var off = 0
        for p in parts where p.count > 0 {
            (s.buffer.baseAddress! + off).copyMemory(from: p.baseAddress!, byteCount: p.count)
            off += p.count
        }
        return s
    }

    public var isWiped: Bool { lock.lock(); defer { lock.unlock() }; return wipedFlag }

    public func withBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) throws -> R {
        lock.lock(); defer { lock.unlock() }
        guard !wipedFlag else { throw InlySyncPQError.wiped }
        return try body(UnsafeRawBufferPointer(rebasing: buffer[0..<count]))
    }

    public func symmetricKey() throws -> SymmetricKey { try withBytes { SymmetricKey(data: $0) } }

    public func wipe() {
        lock.lock(); defer { lock.unlock() }
        Self.zero(buffer)
        wipedFlag = true
    }

    public func allZero() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return UnsafeRawBufferPointer(rebasing: buffer[0..<count]).allSatisfy { $0 == 0 }
    }

    static func zero(_ b: UnsafeMutableRawBufferPointer) {
        guard let base = b.baseAddress, b.count > 0 else { return }
        #if canImport(Darwin)
        _ = memset_s(base, b.count, 0, b.count)
        #else
        memset(base, 0, b.count)
        #endif
    }

    deinit { Self.zero(buffer); buffer.deallocate() }
}

public nonisolated enum InlySyncPQ {
    public static let pairInfo = Data("inlysync/pair/v2".utf8)
    public static let rekeyInfo = Data("inlysync/rekey/v2".utf8)
    public static let sessionLabel = Data("inlysync/session/v2".utf8)
    /// What this build offers in pair1. Whatever offer was actually sent/received is what gets bound.
    public static let defaultOffer = [2, 1]
    public static let x25519Length = 32, ekLength = 1184, ctLength = 1088

    // MARK: helpers (same encoding as InlySyncCrypto)

    static func lpHeader(_ n: Int) -> Data { var b = UInt32(n).bigEndian; return Data(bytes: &b, count: 4) }
    static func lp(_ p: Data) -> Data { lpHeader(p.count) + p }

    public static func sha256(_ parts: [Data]) -> Data {
        var h = SHA256()
        for p in parts { h.update(data: lp(p)) }
        return Data(h.finalize())
    }

    public static func hmac(key: SymmetricKey, _ parts: [Data]) -> Data {
        var m = HMAC<SHA256>(key: key)
        for p in parts { m.update(data: lp(p)) }
        return Data(m.finalize())
    }

    public static func same(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        var d: UInt8 = 0
        for (x, y) in zip(a, b) { d |= x ^ y }
        return d == 0
    }

    /// Wire form of an offer: one byte per version, in the order sent. 1-8 distinct versions from {1, 2}.
    public static func encodeOffer(_ o: [Int]) throws -> Data {
        guard !o.isEmpty, o.count <= 8, Set(o).count == o.count, o.allSatisfy({ $0 == 1 || $0 == 2 }) else {
            throw InlySyncPQError.badInput
        }
        return Data(o.map { UInt8($0) })
    }

    static func hkdf(_ ikm: InlySyncSecret, salt: Data, info: Data) throws -> SymmetricKey {
        try ikm.withBytes { HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: $0), salt: salt, info: info, outputByteCount: 32) }
    }

    static func secret(_ k: SymmetricKey) -> InlySyncSecret { k.withUnsafeBytes { InlySyncSecret(copying: $0) } }

    /// H(["inlysync/fp", K]) without copying K into a Data.
    static func keyHash(_ k: InlySyncSecret) throws -> Data {
        let label = Data("inlysync/fp".utf8)
        var h = SHA256()
        h.update(data: lp(label))
        try k.withBytes { raw in h.update(data: lpHeader(raw.count)); h.update(bufferPointer: raw) }
        return Data(h.finalize())
    }

    // MARK: hybrid KEM (CryptoKit only)

    /// The side that sends the ML-KEM encapsulation key (I in pairing and re-key). One per handshake.
    public nonisolated final class Initiator: @unchecked Sendable {
        let x: Curve25519.KeyAgreement.PrivateKey
        let kem: MLKEM768.PrivateKey
        public var pk: Data { x.publicKey.rawRepresentation }
        public var ek: Data { kem.publicKey.rawRepresentation }

        public init() throws { x = .init(); kem = try MLKEM768.PrivateKey() }
        init(x: Curve25519.KeyAgreement.PrivateKey, kem: MLKEM768.PrivateKey) { self.x = x; self.kem = kem }

        #if DEBUG
        /// Test vectors only. Not in Release builds.
        static func fixed(x: Data, kemSeed: Data) throws -> Initiator {
            Initiator(x: try .init(rawRepresentation: x), kem: try .init(seedRepresentation: kemSeed, publicKey: nil))
        }
        #endif

        /// ML-KEM ss || X25519 ss (64 bytes). Tampered ct -> unrelated secret -> the MAC check fails.
        public func ikm(pkA: Data, ctA: Data) throws -> InlySyncSecret {
            guard pkA.count == x25519Length, ctA.count == ctLength else { throw InlySyncPQError.badInput }
            let xs = try InlySyncPQ.x25519(x, pkA)
            let ks: SymmetricKey
            do { ks = try kem.decapsulate(ctA) } catch { throw InlySyncPQError.badInput }
            return ks.withUnsafeBytes { k in xs.withUnsafeBytes { InlySyncSecret.joined([k, $0]) } }
        }
    }

    static func x25519(_ priv: Curve25519.KeyAgreement.PrivateKey, _ peer: Data) throws -> SharedSecret {
        guard peer.count == x25519Length,
              let s = try? priv.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: peer)) else {
            throw InlySyncPQError.badInput
        }
        try requireNonZero(s)
        return s
    }

    /// Refuses an all-zero X25519 result (low-order peer point). Separate from the backend call so the check itself
    /// is tested (BoringSSL already refuses it on Linux; Inly does not rely on CryptoKit doing the same).
    static func requireNonZero(_ s: some ContiguousBytes) throws {
        guard s.withUnsafeBytes({ $0.contains { $0 != 0 } }) else { throw InlySyncPQError.badInput }  // low-order point
    }

    /// The side that receives ek (A). Returns its X25519 public key, the ML-KEM ciphertext and ML-KEM ss || X25519 ss.
    public static func accept(pkI: Data, ekI: Data, x: Curve25519.KeyAgreement.PrivateKey = .init())
        throws -> (pkA: Data, ctA: Data, ikm: InlySyncSecret) {
        guard ekI.count == ekLength, let pub = try? MLKEM768.PublicKey(rawRepresentation: ekI) else {
            throw InlySyncPQError.badInput
        }
        let xs = try x25519(x, pkI)
        guard let enc = try? pub.encapsulate() else { throw InlySyncPQError.badInput }
        let ikm = enc.sharedSecret.withUnsafeBytes { k in xs.withUnsafeBytes { InlySyncSecret.joined([k, $0]) } }
        return (x.publicKey.rawRepresentation, enc.encapsulated, ikm)
    }

    // MARK: pairing v2 (6-digit code, same commit/reveal as v1, bound to the ML-KEM values and the offer sent)

    public struct Device: Sendable, Equatable {
        public let id: String, name: String, kind: String
        public init(id: String, name: String, kind: String) { self.id = id; self.name = name; self.kind = kind }
        var parts: [Data] { [Data(id.utf8), Data(name.utf8), Data(kind.utf8)] }
    }

    /// HMAC(nonce, side, round, digit, pkI, pkA, ekI, ctA, offer). `offer` is the encoded pair1 offer as sent.
    public static func digitCommit(side: String, round: Int, digit: Character, nonce: Data,
                                   pkI: Data, pkA: Data, ekI: Data, ctA: Data, offer: Data) -> Data {
        hmac(key: SymmetricKey(data: nonce), [Data(side.utf8), Data("\(round)".utf8), Data(String(digit).utf8),
                                              pkI, pkA, ekI, ctA, offer])
    }

    /// T = H(["inlysync/pair/v2", pkI, pkA, ekI, ctA, idI, nameI, kindI, idA, nameA, kindA, offer, [2]])
    public static func pairTranscript(pkI: Data, pkA: Data, ekI: Data, ctA: Data, i: Device, a: Device, offer: Data) -> Data {
        sha256([pairInfo, pkI, pkA, ekI, ctA] + i.parts + a.parts + [offer, Data([2])])
    }

    /// K = HKDF-SHA256(ikm = ML-KEM ss || X25519 ss, salt = T || code, info = "inlysync/pair/v2"). Wipes ikm.
    public static func pairKey(ikm: InlySyncSecret, transcript: Data, code: String) throws -> InlySyncSecret {
        defer { ikm.wipe() }
        guard ikm.count == 64 else { throw InlySyncPQError.badInput }
        return secret(try hkdf(ikm, salt: transcript + Data(code.utf8), info: pairInfo))
    }

    /// MAC(K, ["<side>-ok", T]): pok for pairing and re-key, and the v2 session proof (hello2).
    public static func ok(_ side: String, key: InlySyncSecret, transcript: Data) throws -> Data {
        hmac(key: try key.symmetricKey(), [Data("\(side)-ok".utf8), transcript])
    }

    public static func checkOK(_ side: String, key: InlySyncSecret, transcript: Data, tag: Data) throws -> Bool {
        same(try ok(side, key: key, transcript: transcript), tag)
    }

    /// Where a v1 pairing may be allowed. Comes only from this device's own UI (the user chose "pair a browser"),
    /// never from anything the peer sends (its kind/name are unauthenticated until the code check).
    public enum LocalIntent: Sendable { case device, browserChosenByUser }

    /// I side. A v2 offer gets v2 back or pairing stops; v1 only when the user chose to pair a browser here.
    public static func initiatorAccepts(pair2Version: Int, hasCiphertext: Bool, intent: LocalIntent,
                                        requireV2: Bool = false) throws -> Int {
        switch (pair2Version, hasCiphertext) {
        case (2, true): return 2
        case (1, false) where intent == .browserChosenByUser && !requireV2: return 1
        case (1, false): throw InlySyncPQError.downgradeRefused
        default: throw InlySyncPQError.badInput  // "v2" without ct, or ct on a v1 reply
        }
    }

    /// A side. A pair1 that offers v2 is answered with v2 or refused, never v1. A v1 pair1 is accepted only while this
    /// device's user has a browser-pairing window open.
    public static func acceptorVersion(pair1Version: Int, offer: [Int]?, hasEK: Bool, intent: LocalIntent,
                                       requireV2: Bool = false) throws -> Int {
        let o = offer ?? [1]
        _ = try encodeOffer(o)
        let v2 = o.contains(2)
        guard v2 == hasEK, v2 == (pair1Version == 2) else { throw InlySyncPQError.badInput }
        if v2 { return 2 }
        guard intent == .browserChosenByUser, !requireV2 else { throw InlySyncPQError.downgradeRefused }
        return 1
    }

    // MARK: silent re-key (upgrades an existing v1 pairing; no code, nothing shown)

    /// T = H(["inlysync/rekey/v2", idI, idA, pkI, pkA, ekI, ctA, H(["inlysync/fp", K_old])])
    public static func rekeyTranscript(idI: String, idA: String, pkI: Data, pkA: Data, ekI: Data, ctA: Data,
                                       oldKey: InlySyncSecret) throws -> Data {
        sha256([rekeyInfo, Data(idI.utf8), Data(idA.utf8), pkI, pkA, ekI, ctA, try keyHash(oldKey)])
    }

    /// K2 = HKDF-SHA256(ikm = ML-KEM ss || X25519 ss || K_old, salt = T, info = "inlysync/rekey/v2"). Wipes ikm.
    public static func rekeyKey(ikm: InlySyncSecret, oldKey: InlySyncSecret, transcript: Data) throws -> InlySyncSecret {
        defer { ikm.wipe() }
        guard ikm.count == 64, oldKey.count == 32 else { throw InlySyncPQError.badInput }
        let m = try ikm.withBytes { a in try oldKey.withBytes { InlySyncSecret.joined([a, $0]) } }
        defer { m.wipe() }
        return secret(try hkdf(m, salt: transcript, info: rekeyInfo))
    }

    /// Re-key, I side (one per peer). Rules: one re-key in flight; a fresh one on every session that still ran under
    /// K_old; K_old is wiped only after a session under K2 succeeds. A refusal of a K_old hello is unauthenticated, so
    /// it only means "try K2 now" (`keyAfterOldKeyRefused`), never "wipe K_old". After `failureThreshold` failed
    /// attempts an internal event goes to `onSecurityEvent` (audit only, never shown).
    public nonisolated final class RekeyInitiator: @unchecked Sendable {
        public static let failureThreshold = 3
        public let idI: String, idA: String
        private(set) var oldKey: InlySyncSecret?
        private(set) var newKey: InlySyncSecret?
        public private(set) var failures = 0
        private var inFlight: Initiator?
        /// The held K2 already had a failed session counted (so the next K_old session doesn't count it twice).
        private var newKeyFailureCounted = false
        private let onSecurityEvent: @Sendable (String) -> Void
        private let lock = NSLock()

        public init(oldKey: InlySyncSecret, idI: String, idA: String,
                    onSecurityEvent: @escaping @Sendable (String) -> Void = { _ in }) {
            self.oldKey = oldKey; self.idI = idI; self.idA = idA; self.onSecurityEvent = onSecurityEvent
        }

        public var upgraded: Bool { lock.lock(); defer { lock.unlock() }; return oldKey == nil && newKey != nil }
        public var inFlightCount: Int { lock.lock(); defer { lock.unlock() }; return inFlight == nil ? 0 : 1 }

        private func failLocked() {
            failures += 1
            if failures == Self.failureThreshold { onSecurityEvent("sync_rekey_failing") }
        }

        /// Call after every session that ran under K_old. Abandons any unfinished attempt (and an unconfirmed K2,
        /// since A evidently never stored it), counts it as a failure, and returns a fresh pq-rekey1 {pk, ek}.
        public func startOnOldKeySession() throws -> (pk: Data, ek: Data)? {
            lock.lock(); defer { lock.unlock() }
            guard oldKey != nil else { return nil }  // already upgraded
            if inFlight != nil || (newKey != nil && !newKeyFailureCounted) { failLocked() }
            newKey?.wipe(); newKey = nil; newKeyFailureCounted = false
            let i = try Initiator()
            inFlight = i
            return (i.pk, i.ek)
        }

        /// pq-rekey2 {pk, ct, value} -> pq-rekey3 value. K2 is held but K_old kept until K2 is proven in a session.
        public func handleAccept(pkA: Data, ctA: Data, aOK: Data) throws -> Data {
            lock.lock(); defer { lock.unlock() }
            guard let i = inFlight, let old = oldKey else { throw InlySyncPQError.noRekeyInFlight }
            inFlight = nil
            do {
                let ikm = try i.ikm(pkA: pkA, ctA: ctA)
                let t = try rekeyTranscript(idI: idI, idA: idA, pkI: i.pk, pkA: pkA, ekI: i.ek, ctA: ctA, oldKey: old)
                let k2 = try rekeyKey(ikm: ikm, oldKey: old, transcript: t)
                guard try checkOK("a", key: k2, transcript: t, tag: aOK) else { k2.wipe(); throw InlySyncPQError.auth }
                newKey = k2
                return try ok("i", key: k2, transcript: t)
            } catch { failLocked(); throw error }
        }

        /// A refused a K_old hello. The refusal is unauthenticated, so nothing is wiped: returns K2 to try a session
        /// with (nil if there is no K2, in which case K_old stays and the next K_old session retries the re-key).
        public func keyAfterOldKeyRefused() -> InlySyncSecret? {
            lock.lock(); defer { lock.unlock() }
            return newKey
        }

        /// A session under K2 succeeded (its proof verified): K2 is the pairing key now, wipe K_old at once.
        public func newKeySessionSucceeded() -> InlySyncSecret? {
            lock.lock(); defer { lock.unlock() }
            guard let k = newKey else { return nil }
            oldKey?.wipe(); oldKey = nil; newKeyFailureCounted = false
            return k
        }

        /// A session under K2 failed. Counted, but K2 is kept: A may have stored K2 already (a forged refusal plus a
        /// blocked K2 session must not strand the pair). K2 is dropped only when a K_old session succeeds, which
        /// proves A still has K_old (`startOnOldKeySession`).
        public func newKeySessionFailed() {
            lock.lock(); defer { lock.unlock() }
            guard newKey != nil, !newKeyFailureCounted else { return }
            newKeyFailureCounted = true
            failLocked()
        }
    }

    /// Re-key, A side. One candidate at a time; K_old is wiped the moment K2 is confirmed, and K_old sessions are
    /// refused from then on.
    public nonisolated final class RekeyAcceptor: @unchecked Sendable {
        public let idI: String, idA: String
        private(set) var oldKey: InlySyncSecret?
        private(set) var newKey: InlySyncSecret?
        private var candidate: (key: InlySyncSecret, transcript: Data)?
        private let lock = NSLock()

        public init(oldKey: InlySyncSecret, idI: String, idA: String) { self.oldKey = oldKey; self.idI = idI; self.idA = idA }

        public var acceptsOldKeySession: Bool { lock.lock(); defer { lock.unlock() }; return oldKey != nil }

        /// pq-rekey1 {pk, ek} -> pq-rekey2 {pk, ct, value}. A newer offer replaces (and wipes) an unconfirmed one.
        public func answer(pkI: Data, ekI: Data) throws -> (pkA: Data, ctA: Data, aOK: Data) {
            lock.lock(); defer { lock.unlock() }
            guard let old = oldKey else { throw InlySyncPQError.badInput }  // already on K2
            candidate?.key.wipe(); candidate = nil
            let r = try accept(pkI: pkI, ekI: ekI)
            let t = try rekeyTranscript(idI: idI, idA: idA, pkI: pkI, pkA: r.pkA, ekI: ekI, ctA: r.ctA, oldKey: old)
            let k2 = try rekeyKey(ikm: r.ikm, oldKey: old, transcript: t)
            candidate = (k2, t)
            return (r.pkA, r.ctA, try ok("a", key: k2, transcript: t))
        }

        /// pq-rekey3. On success K2 is stored (pq: 2) and K_old wiped at once.
        public func confirm(iOK: Data) throws -> InlySyncSecret {
            lock.lock(); defer { lock.unlock() }
            guard let c = candidate else { throw InlySyncPQError.noRekeyInFlight }
            candidate = nil
            guard try checkOK("i", key: c.key, transcript: c.transcript, tag: iOK) else { c.key.wipe(); throw InlySyncPQError.auth }
            oldKey?.wipe(); oldKey = nil
            newKey = c.key
            return c.key
        }
    }

    // MARK: session v2 (per-session ML-KEM on top of K)

    /// T = H(["inlysync/session/v2", idI, idA, epkI, epkA, ekI, ctA, nI, nA]). hello2 carries
    /// sessionProof = MAC(K, ["a-ok", T]) over this v2 transcript, so ctA is authenticated by K.
    public static func sessionTranscript(idI: String, idA: String, epkI: Data, epkA: Data, ekI: Data, ctA: Data,
                                         nI: Data, nA: Data) -> Data {
        sha256([sessionLabel, Data(idI.utf8), Data(idA.utf8), epkI, epkA, ekI, ctA, nI, nA])
    }

    public static func sessionProof(pairKey: InlySyncSecret, transcript: Data) throws -> Data {
        try ok("a", key: pairKey, transcript: transcript)
    }

    public static func checkSessionProof(pairKey: InlySyncSecret, transcript: Data, tag: Data) throws -> Bool {
        try checkOK("a", key: pairKey, transcript: transcript, tag: tag)
    }

    /// ikm = ML-KEM ss || X25519 ss || K; k_i2a / k_a2i = HKDF(ikm, salt T, info "i2a" / "a2i"). Wipes ikm.
    public static func sessionKeys(ikm: InlySyncSecret, pairKey: InlySyncSecret, transcript: Data)
        throws -> (i2a: SymmetricKey, a2i: SymmetricKey) {
        defer { ikm.wipe() }
        guard ikm.count == 64, pairKey.count == 32 else { throw InlySyncPQError.badInput }
        let m = try ikm.withBytes { a in try pairKey.withBytes { InlySyncSecret.joined([a, $0]) } }
        defer { m.wipe() }
        return (try hkdf(m, salt: transcript, info: Data("i2a".utf8)), try hkdf(m, salt: transcript, info: Data("a2i".utf8)))
    }

    /// A peer whose record says pq = 2 (v2 pairing or finished re-key) is never accepted with a v1 session hello.
    public static func sessionAllowed(peerPQ: Int, helloVersion: Int, requireV2: Bool) -> Bool {
        if helloVersion == 2 { return true }
        return helloVersion == 1 && peerPQ < 2 && !requireV2
    }
}
