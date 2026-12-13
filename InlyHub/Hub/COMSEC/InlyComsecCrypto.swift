// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// inly-comsec/v1, client side (Inly Hub only). COMSEC approved by Ry, 23 Nov 2026 ("i like it, add all of it").
// Byte-for-byte match with Inly SI Mind's reference: mind-gateway/docs/COMSEC-SPEC.md and
// mind-gateway/inly_mind_comsec/*.py (vectors: ios-plan/comsec-test-vectors.json).
// Proven primitives only (CryptoKit X25519, HKDF-SHA256, ChaCha20-Poly1305, HMAC-SHA256; memset_s). No network.
// Public Inly Hub only: the whole file compiles to nothing in Inly Admin, and it never touches Admin keys.
#if !INLY_ADMIN
import CryptoKit
import Foundation
#if canImport(Security)
import Security
#endif

nonisolated enum InlyComsec {
    static let proto = "inly-comsec/v1"
    static let domainSalt = Data("inly-comsec/v1|domains".utf8)
    static let labelI2R = Data("inly-comsec/v1 session i2r".utf8)
    static let labelR2I = Data("inly-comsec/v1 session r2i".utf8)
    static let labelConfirm = Data("inly-comsec/v1 session confirm".utf8)
    static let rotateAfterSeconds: TimeInterval = 900
    static let rotateAfterMessages = 1024
    static let sidLength = 16
    static let revokedError = "device_revoked"
}

nonisolated enum InlyComsecError: Error, Equatable {
    case badRoot, wiped, closed, rotateRequired, replay, openFailed, badConfirm, badHandshake
    case tooLarge, badPadding, badEnvelope, notConfirmed
}

// MARK: - Zeroization

nonisolated enum InlyZeroize {
    /// Overwrites the bytes of `data` with zeros in place (memset_s cannot be optimised away).
    /// Data is copy-on-write: this scrubs the storage `data` owns; keep secrets in InlySecureBytes so there is
    /// only ever one copy to scrub.
    static func wipe(_ data: inout Data) {
        guard !data.isEmpty else { return }
        data.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }
            _ = memset_s(base, raw.count, 0, raw.count)
        }
    }

    static func wipe(_ bytes: inout [UInt8]) {
        guard !bytes.isEmpty else { return }
        bytes.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }
            _ = memset_s(base, raw.count, 0, raw.count)
        }
    }

    static func isZero(_ data: Data) -> Bool { data.allSatisfy { $0 == 0 } }
}

/// A fixed heap buffer for key material: one copy, zeroed with memset_s on wipe() and on deinit.
nonisolated final class InlySecureBytes: @unchecked Sendable {
    private let buffer: UnsafeMutableRawBufferPointer
    private let lock = NSLock()
    private var wipedFlag = false
    let count: Int

    init(count: Int) {
        self.count = count
        buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: max(count, 1), alignment: 16)
        buffer.initializeMemory(as: UInt8.self, repeating: 0)
    }

    convenience init(copying bytes: some ContiguousBytes) {
        let n = bytes.withUnsafeBytes { $0.count }
        self.init(count: n)
        bytes.withUnsafeBytes { src in
            if n > 0 { buffer.baseAddress!.copyMemory(from: src.baseAddress!, byteCount: n) }
        }
    }

    /// Takes the bytes and scrubs the caller's Data.
    convenience init(consuming data: inout Data) {
        self.init(copying: data)
        InlyZeroize.wipe(&data)
    }

    var isWiped: Bool { lock.lock(); defer { lock.unlock() }; return wipedFlag }

    func withBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) throws -> R {
        lock.lock(); defer { lock.unlock() }
        guard !wipedFlag else { throw InlyComsecError.wiped }
        return try body(UnsafeRawBufferPointer(rebasing: buffer[0..<count]))
    }

    /// A short-lived CryptoKit key (CryptoKit zeroes its own copy when released).
    func symmetricKey() throws -> SymmetricKey { try withBytes { SymmetricKey(data: $0) } }

    func allZero() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return UnsafeRawBufferPointer(rebasing: buffer[0..<count]).allSatisfy { $0 == 0 }
    }

    func wipe() {
        lock.lock(); defer { lock.unlock() }
        if let base = buffer.baseAddress { _ = memset_s(base, buffer.count, 0, buffer.count) }
        wipedFlag = true
    }

    deinit {
        if let base = buffer.baseAddress { _ = memset_s(base, buffer.count, 0, buffer.count) }
        buffer.deallocate()
    }
}

// MARK: - Key domains (vault / sync; never admin)

/// Inly Hub can derive only these two. There is deliberately no `admin` case: Admin signing authority lives on
/// Mind / Inly Admin with a separate root and can never be derived from a Hub key.
nonisolated enum InlyComsecKeyDomain: String, CaseIterable, Sendable {
    case vault, sync
}

nonisolated enum InlyComsecKeys {
    static func label(_ d: InlyComsecKeyDomain) -> Data { Data("inly-comsec/v1 domain \(d.rawValue)".utf8) }

    /// HKDF-SHA256(ikm = root, salt = "inly-comsec/v1|domains", info = "inly-comsec/v1 domain <name>", 32)
    static func domainKey(root: InlySecureBytes, _ d: InlyComsecKeyDomain) throws -> InlySecureBytes {
        guard root.count >= 32 else { throw InlyComsecError.badRoot }
        let k = try root.withBytes { raw in
            HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: raw), salt: InlyComsec.domainSalt,
                                   info: label(d), outputByteCount: 32)
        }
        return k.withUnsafeBytes { InlySecureBytes(copying: $0) }
    }
}

/// Separate Keychain namespaces per domain, ThisDeviceOnly (never in an iCloud or device backup, never synced).
/// Services: com.inly.hub.comsec.vault / com.inly.hub.comsec.sync. Never the Inly Admin services.
nonisolated enum InlyComsecKeychain {
    static func service(_ d: InlyComsecKeyDomain) -> String { "com.inly.hub.comsec.\(d.rawValue)" }

    static func accessibility(_ d: InlyComsecKeyDomain) -> CFString {
        // Vault keys only while unlocked; sync keys after first unlock so background sync can run.
        d == .vault ? kSecAttrAccessibleWhenUnlockedThisDeviceOnly : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    }

    static func baseQuery(_ d: InlyComsecKeyDomain, account: String? = nil) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service(d),
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
        if let account { q[kSecAttrAccount as String] = account }
        return q
    }

    static func addAttributes(_ d: InlyComsecKeyDomain, account: String, data: Data) -> [String: Any] {
        var q = baseQuery(d, account: account)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = accessibility(d)
        return q
    }

    @discardableResult
    static func save(_ key: InlySecureBytes, _ d: InlyComsecKeyDomain, account: String) -> Bool {
        guard var data = try? key.withBytes({ Data($0) }) else { return false }
        defer { InlyZeroize.wipe(&data) }
        SecItemDelete(baseQuery(d, account: account) as CFDictionary)
        return SecItemAdd(addAttributes(d, account: account, data: data) as CFDictionary, nil) == errSecSuccess
    }

    static func load(_ d: InlyComsecKeyDomain, account: String) -> InlySecureBytes? {
        var q = baseQuery(d, account: account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, var data = out as? Data else { return nil }
        return InlySecureBytes(consuming: &data)
    }

    /// Removes every item in one domain (used on revoke: all sync keys go, vault stays).
    @discardableResult
    static func deleteAll(_ d: InlyComsecKeyDomain) -> Bool {
        let st = SecItemDelete(baseQuery(d) as CFDictionary)
        return st == errSecSuccess || st == errSecItemNotFound
    }
}

// MARK: - Key schedule (shared by v1 and v2)

/// Output of the HKDF session key schedule. Its init is private, so a session can only be built from keys that went
/// through `derive` (salt = SHA-256(transcript), info = "<proto> session i2r|r2i|confirm", proto v1 or v2 only).
nonisolated struct InlyComsecDerivedKeys: @unchecked Sendable {
    let i2r: InlySecureBytes
    let r2i: InlySecureBytes
    let confirm: InlySecureBytes
    let transcript: Data
    let proto: String

    private init(i2r: InlySecureBytes, r2i: InlySecureBytes, confirm: InlySecureBytes, transcript: Data, proto: String) {
        self.i2r = i2r; self.r2i = r2i; self.confirm = confirm; self.transcript = transcript; self.proto = proto
    }

    static let versions = ["inly-comsec/v1", "inly-comsec/v2"]

    /// Wipes `ikm` when done.
    static func derive(ikm: InlySecureBytes, transcript: Data, proto: String) throws -> InlyComsecDerivedKeys {
        defer { ikm.wipe() }
        guard versions.contains(proto) else { throw InlyComsecError.badHandshake }
        let salt = Data(SHA256.hash(data: transcript))
        func k(_ name: String) throws -> InlySecureBytes {
            try ikm.withBytes { raw in
                HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: raw), salt: salt,
                                       info: Data("\(proto) session \(name)".utf8), outputByteCount: 32)
                    .withUnsafeBytes { InlySecureBytes(copying: $0) }
            }
        }
        return InlyComsecDerivedKeys(i2r: try k("i2r"), r2i: try k("r2i"), confirm: try k("confirm"),
                                     transcript: transcript, proto: proto)
    }
}

// MARK: - Forward-secret sessions

nonisolated final class InlyComsecSession: @unchecked Sendable {
    enum Role: String, Sendable { case initiator = "i", responder = "r" }

    let role: Role
    let sid: Data
    let deviceId: String
    let created: Date
    let maxAge: TimeInterval
    let maxMessages: Int
    /// Negotiated handshake version ("inly-comsec/v1" or "inly-comsec/v2"). Selects the record AAD prefix;
    /// v1 bytes are unchanged.
    let proto: String
    private let kSend: InlySecureBytes
    private let kRecv: InlySecureBytes
    private let kConfirm: InlySecureBytes
    private let transcript: Data
    private let lock = NSLock()
    private(set) var sendSeq: UInt64 = 0
    private(set) var recvSeq: UInt64 = 0
    /// Records actually sealed or opened (a peer jumping seq ahead cannot inflate this).
    private(set) var records = 0
    private(set) var closed = false
    /// Set only after the peer's key-confirmation tag verifies (phone: confirm_r in complete; responder: confirm_i
    /// in checkConfirm). seal and open throw notConfirmed until then.
    private(set) var confirmed = false

    private init(role: Role, sid: Data, send: InlySecureBytes, recv: InlySecureBytes, confirm: InlySecureBytes,
                 transcript: Data, deviceId: String, now: Date, maxAge: TimeInterval, maxMessages: Int,
                 proto: String = InlyComsec.proto, confirmed: Bool = false) {
        self.role = role; self.sid = sid; kSend = send; kRecv = recv; kConfirm = confirm; self.proto = proto
        self.confirmed = confirmed
        self.transcript = transcript; self.deviceId = deviceId; created = now
        self.maxAge = maxAge; self.maxMessages = maxMessages
    }

    deinit { kSend.wipe(); kRecv.wipe(); kConfirm.wipe() }

    // transcript = "inly-comsec/v1|session|" || sid || eph_i_pub || eph_r_pub
    static func transcript(sid: Data, ephI: Data, ephR: Data) throws -> Data {
        guard sid.count == InlyComsec.sidLength, ephI.count == 32, ephR.count == 32 else { throw InlyComsecError.badHandshake }
        return Data("inly-comsec/v1|session|".utf8) + sid + ephI + ephR
    }

    static func deriveKeys(priv: Curve25519.KeyAgreement.PrivateKey, peer: Data, syncKey: InlySecureBytes,
                           sid: Data, ephI: Data, ephR: Data) throws -> InlyComsecDerivedKeys {
        let t = try transcript(sid: sid, ephI: ephI, ephR: ephR)
        let shared: SharedSecret
        do { shared = try priv.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: peer)) }
        catch { throw InlyComsecError.badHandshake }
        var ikm = shared.withUnsafeBytes { Data($0) }
        defer { InlyZeroize.wipe(&ikm) }
        guard !InlyZeroize.isZero(ikm) else { throw InlyComsecError.badHandshake }
        try syncKey.withBytes { ikm.append(contentsOf: $0) }
        return try InlyComsecDerivedKeys.derive(ikm: InlySecureBytes(copying: ikm), transcript: t, proto: InlyComsec.proto)
    }

    /// The only way to build a session: from keys that came out of the HKDF key schedule (v1 or v2).
    static func established(_ k: InlyComsecDerivedKeys, role: Role, sid: Data, deviceId: String, now: Date,
                            maxAge: TimeInterval, maxMessages: Int) -> InlyComsecSession {
        InlyComsecSession(role: role, sid: sid, send: role == .initiator ? k.i2r : k.r2i,
                          recv: role == .initiator ? k.r2i : k.i2r, confirm: k.confirm, transcript: k.transcript,
                          deviceId: deviceId, now: now, maxAge: maxAge, maxMessages: maxMessages, proto: k.proto)
    }

    #if DEBUG
    /// Tests only (record-layer checks with chosen keys). Not compiled into Release builds.
    static func testOnlySession(role: Role, sid: Data, send: InlySecureBytes, recv: InlySecureBytes,
                                confirm: InlySecureBytes, now: Date, proto: String) -> InlyComsecSession {
        InlyComsecSession(role: role, sid: sid, send: send, recv: recv, confirm: confirm, transcript: Data(),
                          deviceId: "", now: now, maxAge: InlyComsec.rotateAfterSeconds,
                          maxMessages: InlyComsec.rotateAfterMessages, proto: proto, confirmed: true)
    }
    #endif

    static func randomBytes(_ n: Int) -> Data {
        var g = SystemRandomNumberGenerator()
        return Data((0..<n).map { _ in UInt8.random(in: 0...255, using: &g) })
    }

    /// Phone side, step 1: fresh ephemeral key + session id.
    static func initiate() -> (priv: Curve25519.KeyAgreement.PrivateKey, sid: Data, ephPub: Data) {
        let k = Curve25519.KeyAgreement.PrivateKey()
        return (k, randomBytes(InlyComsec.sidLength), k.publicKey.rawRepresentation)
    }

    /// Responder (Mind) side; used by tests and kept for parity with the Python reference.
    static func respond(syncKey: InlySecureBytes, sid: Data, ephIPub: Data, deviceId: String = "", now: Date = .now,
                        priv: Curve25519.KeyAgreement.PrivateKey = .init(),
                        maxAge: TimeInterval = InlyComsec.rotateAfterSeconds,
                        maxMessages: Int = InlyComsec.rotateAfterMessages)
        throws -> (session: InlyComsecSession, ephRPub: Data, confirmR: Data) {
        let rPub = priv.publicKey.rawRepresentation
        let k = try deriveKeys(priv: priv, peer: ephIPub, syncKey: syncKey, sid: sid, ephI: ephIPub, ephR: rPub)
        let s = established(k, role: .responder, sid: sid, deviceId: deviceId, now: now, maxAge: maxAge, maxMessages: maxMessages)
        return (s, rPub, try s.confirmTag("r"))
    }

    /// Phone side, step 2: check Mind's confirm tag, return the session and our confirm tag.
    static func complete(priv: Curve25519.KeyAgreement.PrivateKey, syncKey: InlySecureBytes, sid: Data, ephRPub: Data,
                         confirmR: Data, deviceId: String = "", now: Date = .now,
                         maxAge: TimeInterval = InlyComsec.rotateAfterSeconds,
                         maxMessages: Int = InlyComsec.rotateAfterMessages)
        throws -> (session: InlyComsecSession, confirmI: Data) {
        let iPub = priv.publicKey.rawRepresentation
        let k = try deriveKeys(priv: priv, peer: ephRPub, syncKey: syncKey, sid: sid, ephI: iPub, ephR: ephRPub)
        let s = established(k, role: .initiator, sid: sid, deviceId: deviceId, now: now, maxAge: maxAge, maxMessages: maxMessages)
        try s.checkConfirm("r", confirmR)  // marks the phone session confirmed
        return (s, try s.confirmTag("i"))
    }

    func confirmTag(_ who: String) throws -> Data {
        let key = try kConfirm.symmetricKey()
        return Data(HMAC<SHA256>.authenticationCode(for: Data(who.utf8) + transcript, using: key))
    }

    /// Constant-time check (CryptoKit HMAC verify).
    func isValidConfirm(_ who: String, _ tag: Data) throws -> Bool {
        let key = try kConfirm.symmetricKey()
        return HMAC<SHA256>.isValidAuthenticationCode(tag, authenticating: Data(who.utf8) + transcript, using: key)
    }

    /// Checks the peer's tag ("r" on the phone, "i" on the responder); on success the session becomes usable.
    func checkConfirm(_ who: String, _ tag: Data) throws {
        guard who == (role == .initiator ? "r" : "i") else { throw InlyComsecError.badConfirm }
        guard try isValidConfirm(who, tag) else { close(); throw InlyComsecError.badConfirm }
        lock.lock(); confirmed = true; lock.unlock()
    }

    var messages: Int { records }

    func needsRotation(now: Date = .now) -> Bool {
        now.timeIntervalSince(created) >= maxAge || messages >= maxMessages
    }

    static func nonce(_ seq: UInt64) -> Data { Data(count: 4) + withUnsafeBytes(of: seq.bigEndian) { Data($0) } }

    static func aad(_ dir: String, sid: Data, seq: UInt64, proto: String = InlyComsec.proto) -> Data {
        Data("\(proto)|\(dir)|".utf8) + sid + withUnsafeBytes(of: seq.bigEndian) { Data($0) }
    }

    private var dirSend: String { role == .initiator ? "i2r" : "r2i" }
    private var dirRecv: String { role == .initiator ? "r2i" : "i2r" }

    func seal(_ plaintext: Data, now: Date = .now) throws -> (seq: UInt64, ct: Data) {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { throw InlyComsecError.closed }
        guard confirmed else { throw InlyComsecError.notConfirmed }
        guard !needsRotation(now: now) else { wipeLocked(); throw InlyComsecError.rotateRequired }
        sendSeq += 1
        records += 1
        let seq = sendSeq
        let box = try ChaChaPoly.seal(plaintext, using: kSend.symmetricKey(), nonce: ChaChaPoly.Nonce(data: Self.nonce(seq)),
                                      authenticating: Self.aad(dirSend, sid: sid, seq: seq, proto: proto))
        var out = Data(capacity: plaintext.count + 16)  // zero-based, so callers can index it
        out.append(box.ciphertext)
        out.append(box.tag)
        return (seq, out)
    }

    func open(seq: UInt64, ct: Data, now: Date = .now) throws -> Data {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { throw InlyComsecError.closed }
        guard confirmed else { throw InlyComsecError.notConfirmed }
        guard seq > recvSeq else { throw InlyComsecError.replay }
        guard !needsRotation(now: now) else { wipeLocked(); throw InlyComsecError.rotateRequired }
        guard ct.count >= 16 else { throw InlyComsecError.openFailed }
        do {
            let box = try ChaChaPoly.SealedBox(nonce: ChaChaPoly.Nonce(data: Self.nonce(seq)),
                                               ciphertext: ct.prefix(ct.count - 16), tag: ct.suffix(16))
            let pt = try ChaChaPoly.open(box, using: kRecv.symmetricKey(), authenticating: Self.aad(dirRecv, sid: sid, seq: seq, proto: proto))
            recvSeq = seq
            records += 1
            return pt
        } catch { throw InlyComsecError.openFailed }
    }

    /// Zeroes all three keys (close, rotation, lock, revoke).
    func close() {
        lock.lock(); defer { lock.unlock() }
        wipeLocked()
    }

    private func wipeLocked() {
        kSend.wipe(); kRecv.wipe(); kConfirm.wipe()
        closed = true
    }

    var keysZeroed: Bool { kSend.allZero() && kRecv.allZero() && kConfirm.allZero() }
}

// MARK: - TRANSEC

nonisolated enum InlyTransec {
    static let buckets = [1024, 4096, 16384, 65536, 262144]
    static let lengthPrefix = 4
    static let tagLength = 16
    static var maxPayload: Int { buckets.last! - lengthPrefix }
    static var wireSizes: Set<Int> { Set(buckets.map { $0 + tagLength }) }
    static let envelopeFields: Set<String> = ["v", "sid", "seq", "ct"]

    static func bucket(for n: Int) throws -> Int {
        guard let b = buckets.first(where: { n + lengthPrefix <= $0 }) else { throw InlyComsecError.tooLarge }
        return b
    }

    /// uint32 BE length || payload || zeros up to the bucket.
    static func pad(_ payload: Data) throws -> Data {
        let b = try bucket(for: payload.count)
        var out = Data(count: b)
        let n = UInt32(payload.count).bigEndian
        out.replaceSubrange(0..<4, with: withUnsafeBytes(of: n) { Data($0) })
        out.replaceSubrange(4..<(4 + payload.count), with: payload)
        return out
    }

    static func unpad(_ frame: Data) throws -> Data {
        let f = Data(frame)  // zero-based indices
        guard buckets.contains(f.count) else { throw InlyComsecError.badPadding }
        let n = Int(f[0]) << 24 | Int(f[1]) << 16 | Int(f[2]) << 8 | Int(f[3])
        guard n <= f.count - lengthPrefix else { throw InlyComsecError.badPadding }
        var acc: UInt8 = 0
        for i in (lengthPrefix + n)..<f.count { acc |= f[i] }
        guard acc == 0 else { throw InlyComsecError.badPadding }
        return f.subdata(in: lengthPrefix..<(lengthPrefix + n))
    }

    /// Outer envelope: exactly {"v":1,"sid","seq","ct"}. Nothing else leaves the phone in the clear.
    static func envelope(sid: Data, seq: UInt64, ct: Data) throws -> Data {
        guard wireSizes.contains(ct.count), sid.count == InlyComsec.sidLength else { throw InlyComsecError.badEnvelope }
        let obj: [String: Any] = ["v": 1, "sid": sid.base64EncodedString(), "seq": seq, "ct": ct.base64EncodedString()]
        return try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
    }

    static func parseEnvelope(_ json: Data) throws -> (sid: Data, seq: UInt64, ct: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: json) as? [String: Any], Set(obj.keys) == envelopeFields,
              (obj["v"] as? NSNumber)?.intValue == 1, let n = obj["seq"] as? NSNumber,
              CFGetTypeID(n) != CFBooleanGetTypeID(), n.int64Value >= 1,
              let s = obj["sid"] as? String, let c = obj["ct"] as? String,
              let sid = Data(base64Encoded: s), let ct = Data(base64Encoded: c),
              sid.count == InlyComsec.sidLength, wireSizes.contains(ct.count)
        else { throw InlyComsecError.badEnvelope }
        return (sid, n.uint64Value, ct)
    }

    /// Inner payload (inside the encryption): {"body", "meta", "t", "ts"}. Receivers parse it as JSON.
    static func innerPayload(kind: String, body: Any, meta: [String: Any] = [:], ts: Int) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["t": kind, "ts": ts, "meta": meta, "body": body],
                                   options: [.sortedKeys, .withoutEscapingSlashes])
    }

    static func sealPadded(_ s: InlyComsecSession, _ payload: Data, now: Date = .now) throws -> Data {
        var frame = try pad(payload)
        defer { InlyZeroize.wipe(&frame) }
        let r = try s.seal(frame, now: now)
        return try envelope(sid: s.sid, seq: r.seq, ct: r.ct)
    }

    static func openPadded(_ s: InlyComsecSession, _ envelopeJSON: Data, now: Date = .now) throws -> Data {
        let e = try parseEnvelope(envelopeJSON)
        guard e.sid == s.sid else { throw InlyComsecError.badEnvelope }
        var frame = try s.open(seq: e.seq, ct: e.ct, now: now)
        defer { InlyZeroize.wipe(&frame) }
        return try unpad(frame)
    }
}

/// Background sync batching with a random 2-12 s delay; flushes early at 16 items. RNG and clock are injected.
nonisolated struct InlySyncBatcher<Item> {
    let minDelay: TimeInterval
    let maxDelay: TimeInterval
    let maxBatch: Int
    private(set) var items: [Item] = []
    private(set) var deadline: TimeInterval?

    init(minDelay: TimeInterval = 2, maxDelay: TimeInterval = 12, maxBatch: Int = 16) {
        precondition(minDelay >= 0 && minDelay <= maxDelay && maxBatch >= 1)
        self.minDelay = minDelay; self.maxDelay = maxDelay; self.maxBatch = maxBatch
    }

    func nextDelay(using rng: inout some RandomNumberGenerator) -> TimeInterval {
        minDelay + Double.random(in: 0..<1, using: &rng) * (maxDelay - minDelay)
    }

    mutating func add(_ item: Item, now: TimeInterval, using rng: inout some RandomNumberGenerator) {
        if items.isEmpty { deadline = now + nextDelay(using: &rng) }
        items.append(item)
    }

    func due(now: TimeInterval) -> Bool {
        guard !items.isEmpty else { return false }
        return items.count >= maxBatch || (deadline.map { now >= $0 } ?? false)
    }

    mutating func flush(now: TimeInterval, force: Bool = false, using rng: inout some RandomNumberGenerator) -> [Item] {
        guard force || due(now: now) else { return [] }
        let out = Array(items.prefix(maxBatch))
        items.removeFirst(out.count)
        deadline = items.isEmpty ? nil : now + nextDelay(using: &rng)
        return out
    }
}

// MARK: - Session lifecycle and revocation

/// Holds the live sync session. Locks (zeroes) on background / app lock, rotates on age or count, and on Mind's
/// revocation answer (401/403 + "device_revoked") zeroes and deletes every sync key and pauses sync until re-paired.
@MainActor
final class InlyComsecSyncManager {
    static let shared = InlyComsecSyncManager()
    static let pausedKey = InlySettingsKey.comsecSyncPausedRevoked.rawValue

    private let defaults: UserDefaults
    private let deleteSyncKeys: () -> Void
    private(set) var session: InlyComsecSession?

    init(defaults: UserDefaults = .standard, deleteSyncKeys: @escaping () -> Void = { InlyComsecKeychain.deleteAll(.sync) }) {
        self.defaults = defaults
        self.deleteSyncKeys = deleteSyncKeys
    }

    var syncPaused: Bool { defaults.bool(forKey: Self.pausedKey) }

    func install(_ s: InlyComsecSession) {
        session?.close()
        session = s
    }

    /// The session if it is still inside its rotation window; otherwise it is zeroed and nil is returned.
    func usableSession(now: Date = .now) -> InlyComsecSession? {
        guard !syncPaused, let s = session else { return nil }
        if s.closed || s.needsRotation(now: now) { s.close(); session = nil; return nil }
        return s
    }

    func lock() {
        session?.close()
        session = nil
    }

    nonisolated static func isRevocation(status: Int, body: Data) -> Bool {
        guard status == 401 || status == 403,
              let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return false }
        return obj["error"] as? String == InlyComsec.revokedError
    }

    /// Feed every Mind response here. Returns true when this iPhone was revoked (sync is now paused).
    @discardableResult
    func handle(status: Int, body: Data) -> Bool {
        guard Self.isRevocation(status: status, body: body) else { return false }
        lock()
        deleteSyncKeys()
        _ = InlyComsecFiles.purgeSessionFiles()
        defaults.set(true, forKey: Self.pausedKey)
        return true
    }

    /// Only after a brand-new pairing with Mind.
    func repaired() { defaults.removeObject(forKey: Self.pausedKey) }

    static let revokedNotice = String(localized: "This iPhone was signed out by Inly SI Mind. Pair again to sync.")
}

// MARK: - Private files (scratch, temp, session) — no backup, complete protection, overwrite before unlink

nonisolated enum InlyComsecFiles {
    static func scratchDirectories(_ fm: FileManager = .default) -> [URL] {
        var out = [fm.temporaryDirectory.appendingPathComponent("InlyScratch", isDirectory: true)]
        if let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
            out.append(caches.appendingPathComponent("InlyScratch", isDirectory: true))
        }
        out.append(sessionDirectory(fm))
        return out
    }

    static func sessionDirectory(_ fm: FileManager = .default) -> URL {
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        return support.appendingPathComponent("InlyComsec", isDirectory: true).appendingPathComponent("sessions", isDirectory: true)
    }

    /// Plaintext scratch: never backed up (not to iCloud, not to a computer), complete file protection.
    /// Ry's encrypted iCloud backup is a separate, ciphertext-only path and is not affected.
    @discardableResult
    static func harden(_ url: URL, fm: FileManager = .default) -> Bool {
        do {
            try fm.createDirectory(at: url, withIntermediateDirectories: true,
                                   attributes: [.protectionKey: FileProtectionType.complete])
            try? fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var u = url
            try u.setResourceValues(values)
            return true
        } catch { return false }
    }

    static func prepare(_ fm: FileManager = .default) -> [URL] {
        scratchDirectories(fm).filter { harden($0, fm: fm) }
    }

    static func isExcludedFromBackup(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) ?? false
    }

    /// Writes plaintext scratch with complete protection inside a hardened folder.
    static func writeScratch(_ data: Data, name: String, fm: FileManager = .default) throws -> URL {
        let dir = scratchDirectories(fm)[0]
        _ = harden(dir, fm: fm)
        let url = dir.appendingPathComponent(name.replacingOccurrences(of: "/", with: "_"))
        #if os(iOS)
        try data.write(to: url, options: [.completeFileProtection])
        #else
        try data.write(to: url)
        #endif
        return url
    }

    /// Overwrite with zeros, sync, truncate, then unlink. SSD wear-levelling means this is best effort; file
    /// protection (.complete) keeps the old blocks encrypted with a key the system discards while locked.
    @discardableResult
    static func secureDelete(_ url: URL, fm: FileManager = .default) -> Bool {
        guard let attrs = try? fm.attributesOfItem(atPath: url.path), attrs[.type] as? FileAttributeType == .typeRegular
        else { return false }
        let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
        if let h = try? FileHandle(forWritingTo: url) {
            let chunk = Data(count: min(max(size, 1), 1 << 20))
            var left = size
            while left > 0 {
                let n = min(left, chunk.count)
                try? h.write(contentsOf: chunk.prefix(n))
                left -= n
            }
            try? h.synchronize()
            try? h.truncate(atOffset: 0)
            try? h.synchronize()
            try? h.close()
        }
        return (try? fm.removeItem(at: url)) != nil
    }

    @discardableResult
    static func purge(_ dir: URL, fm: FileManager = .default) -> Int {
        guard let e = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return 0 }
        var n = 0
        for case let u as URL in e where (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            if secureDelete(u, fm: fm) { n += 1 }
        }
        return n
    }

    /// On background / lock: scratch and temp plaintext is scrubbed.
    @discardableResult
    static func purgeScratch(_ fm: FileManager = .default) -> Int {
        scratchDirectories(fm).dropLast().reduce(0) { $0 + purge($1, fm: fm) }
    }

    @discardableResult
    static func purgeSessionFiles(_ fm: FileManager = .default) -> Int { purge(sessionDirectory(fm), fm: fm) }
}
#endif
