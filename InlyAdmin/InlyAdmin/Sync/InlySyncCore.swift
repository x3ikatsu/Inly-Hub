// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// InlySyncCore: app-state continuity between Ry's own paired devices. Spec: ios/Shared/sync-protocol/INLY-SYNC-PROTOCOL.md (v1).
//
// The same file is compiled into Inly Admin (iPhone, InlyAdmin/InlyAdmin/Sync/) and the Mac relay
// (Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/). Keep both copies byte-identical: the relay tests check it.
//
// What moves: small app-state fields (where you are, Inly SI chats, the Bloodbook stay point, the Goals review).
// What never moves: model calls. Inly SI always thinks on the device you are holding.
// Who it moves to: only devices paired with a one-time 6-digit code (or, for the Mac, the existing Inly Admin pairing).
//
// Pairing: X25519, authenticated by the 6-digit code with a digit-by-digit commit/reveal (one 1-in-10 guess per digit).
// Session: pairing key K + fresh X25519 ephemerals + fresh nonces -> HKDF -> one AES-256-GCM key per direction,
// strict sequence numbers. Native devices also wrap the TCP stream in TLS 1.2 with a PSK derived from K, so both
// sides prove K before any app bytes flow. Conflicts: last writer wins per field, ordered by a hybrid logical clock.

import CryptoKit
import Foundation
import Network
#if canImport(Darwin)
import Darwin
#endif

// MARK: - Spec constants

public nonisolated enum InlySyncSpec {
    public static let version = 1
    public static let serviceType = "_inlysync._tcp"
    public static let maxFrame = 2 * 1024 * 1024
    public static let maxValueBytes = 512 * 1024
    public static let maxKeyLength = 160
    public static let helloSkew: TimeInterval = 120
    public static let pairIdentity = "inlysync-pair"
    /// Field namespaces. Anything else is dropped on both send and receive.
    public static let prefixes = ["nav.", "si.", "bb.", "rr.", "goals.", "device."]

    public static func validKey(_ k: String) -> Bool {
        guard !k.isEmpty, k.utf8.count <= maxKeyLength, prefixes.contains(where: { k.hasPrefix($0) }) else { return false }
        return k.utf8.allSatisfy { b in
            (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 46 || b == 45 || b == 95 || b == 58
        }
    }

    public static func validId(_ s: String) -> Bool {
        !s.isEmpty && s.utf8.count <= 80 && s.utf8.allSatisfy { b in
            (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 45 || b == 95
        }
    }

    public static func newDeviceId(prefix: String) -> String {
        prefix + "-" + InlySyncCrypto.random(12).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - State model (last writer wins per field, hybrid logical clock)

/// Hybrid logical clock stamp: wall-clock milliseconds, a counter for ties, and the writing device.
public nonisolated struct SyncStamp: Codable, Hashable, Sendable, Comparable {
    public var ms: Int64
    public var c: Int
    public var d: String

    public init(ms: Int64, c: Int, d: String) { self.ms = ms; self.c = c; self.d = d }

    public static func < (a: SyncStamp, b: SyncStamp) -> Bool {
        if a.ms != b.ms { return a.ms < b.ms }
        if a.c != b.c { return a.c < b.c }
        return a.d < b.d
    }
}

/// One field. `v` is JSON text (nil is a delete). `q` is the writing device's own change counter.
public nonisolated struct SyncEntry: Codable, Hashable, Sendable {
    public var k: String
    public var v: String?
    public var s: SyncStamp
    public var q: Int64

    public init(k: String, v: String?, s: SyncStamp, q: Int64) { self.k = k; self.v = v; self.s = s; self.q = q }
}

public nonisolated struct SyncReplica: Codable, Sendable {
    public private(set) var deviceId: String
    public private(set) var last: SyncStamp
    public private(set) var seq: Int64
    public private(set) var entries: [String: SyncEntry]
    /// Highest change counter seen from each device (a version vector), used to send only what a peer lacks.
    public private(set) var vector: [String: Int64]

    public init(deviceId: String) {
        self.deviceId = deviceId
        self.last = SyncStamp(ms: 0, c: 0, d: deviceId)
        self.seq = 0
        self.entries = [:]
        self.vector = [:]
    }

    public func value(_ k: String) -> String? { entries[k]?.v }
    public func entry(_ k: String) -> SyncEntry? { entries[k] }
    public func keys(prefix: String) -> [String] { entries.keys.filter { $0.hasPrefix(prefix) && entries[$0]?.v != nil }.sorted() }

    private mutating func tick(now: Date) -> SyncStamp {
        let ms = Int64(now.timeIntervalSince1970 * 1000)
        last = ms > last.ms ? SyncStamp(ms: ms, c: 0, d: deviceId) : SyncStamp(ms: last.ms, c: last.c + 1, d: deviceId)
        return last
    }

    private mutating func observe(_ s: SyncStamp, now: Date) {
        let ms = Int64(now.timeIntervalSince1970 * 1000)
        let m = max(ms, last.ms, s.ms)
        let c: Int
        if m == last.ms && m == s.ms { c = max(last.c, s.c) + 1 }
        else if m == last.ms { c = last.c + 1 }
        else if m == s.ms { c = s.c + 1 }
        else { c = 0 }
        last = SyncStamp(ms: m, c: c, d: deviceId)
    }

    /// A local write. Returns nil for an invalid key, an oversize value, or a write that changes nothing.
    @discardableResult
    public mutating func set(_ k: String, _ v: String?, now: Date = Date()) -> SyncEntry? {
        guard InlySyncSpec.validKey(k), (v?.utf8.count ?? 0) <= InlySyncSpec.maxValueBytes else { return nil }
        if let cur = entries[k], cur.v == v { return nil }
        if entries[k] == nil, v == nil { return nil }
        let s = tick(now: now)
        seq += 1
        let e = SyncEntry(k: k, v: v, s: s, q: seq)
        entries[k] = e
        vector[deviceId] = seq
        return e
    }

    /// Merges remote entries. Returns the ones that changed this replica (these are applied locally and forwarded).
    @discardableResult
    public mutating func merge(_ incoming: [SyncEntry], now: Date = Date()) -> [SyncEntry] {
        var applied: [SyncEntry] = []
        for e in incoming {
            guard InlySyncSpec.validKey(e.k), (e.v?.utf8.count ?? 0) <= InlySyncSpec.maxValueBytes,
                  e.q > 0, InlySyncSpec.validId(e.s.d), e.s.d != deviceId else { continue }
            vector[e.s.d] = max(vector[e.s.d] ?? 0, e.q)
            observe(e.s, now: now)
            if let cur = entries[e.k], !(cur.s < e.s) { continue }
            entries[e.k] = e
            applied.append(e)
        }
        return applied
    }

    /// Everything a peer with `peer` vector has not seen, ordered by writer then counter.
    public func delta(for peer: [String: Int64]) -> [SyncEntry] {
        entries.values.filter { $0.q > (peer[$0.s.d] ?? 0) }.sorted { a, b in
            a.s.d != b.s.d ? a.s.d < b.s.d : a.q < b.q
        }
    }
}

// MARK: - JSON helpers for field values

public nonisolated enum SyncJSON {
    public static func encode<T: Encodable>(_ v: T) -> String? {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .millisecondsSince1970
        guard let d = try? e.encode(v) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    public static func decode<T: Decodable>(_ t: T.Type, _ s: String?) -> T? {
        guard let s, let d = s.data(using: .utf8) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .millisecondsSince1970
        return try? dec.decode(t, from: d)
    }

    static func wire<T: Encodable>(_ v: T) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dataEncodingStrategy = .base64
        return try e.encode(v)
    }

    static func unwire<T: Decodable>(_ t: T.Type, _ d: Data) throws -> T {
        let dec = JSONDecoder()
        dec.dataDecodingStrategy = .base64
        return try dec.decode(t, from: d)
    }
}

/// Field value shapes (see inly-sync-state.v1.schema.json).
public nonisolated struct SyncFocus: Codable, Equatable, Sendable {
    public var screen: String
    public var tab: String?
    public var her: String?
    public var luv: String?
    public var sheet: String?
    public var chatOpen: Bool?
    public var chat: String?
    public var by: String
    public var byName: String?
    public var at: Int64
    public init(screen: String, tab: String? = nil, her: String? = nil, luv: String? = nil, sheet: String? = nil,
                chatOpen: Bool? = nil, chat: String? = nil, by: String, byName: String? = nil, at: Int64) {
        self.screen = screen; self.tab = tab; self.her = her; self.luv = luv; self.sheet = sheet
        self.chatOpen = chatOpen; self.chat = chat; self.by = by; self.byName = byName; self.at = at
    }
}

public nonisolated struct SyncChat: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var startedAt: Int64
    public var lastAt: Int64
    public init(id: String, title: String, startedAt: Int64, lastAt: Int64) {
        self.id = id; self.title = title; self.startedAt = startedAt; self.lastAt = lastAt
    }
}

public nonisolated struct SyncChatMessage: Codable, Equatable, Sendable {
    public var id: String
    public var chat: String
    public var role: String   // "me" or "inly"
    public var text: String
    public var at: Int64
    public var notice: Bool?
    public init(id: String, chat: String, role: String, text: String, at: Int64, notice: Bool? = nil) {
        self.id = id; self.chat = chat; self.role = role; self.text = text; self.at = at; self.notice = notice
    }
}

/// A message typed on a device that does not run Inly SI (the web). A device with Inly SI answers it on-device.
public nonisolated struct SyncAsk: Codable, Equatable, Sendable {
    public var id: String
    public var chat: String?
    public var text: String
    public var by: String
    public var byName: String?
    public var at: Int64
    public var state: String   // "pending", "answered", "declined"
    public var answeredBy: String?
    public init(id: String, chat: String?, text: String, by: String, byName: String?, at: Int64, state: String, answeredBy: String? = nil) {
        self.id = id; self.chat = chat; self.text = text; self.by = by; self.byName = byName; self.at = at
        self.state = state; self.answeredBy = answeredBy
    }
}

public nonisolated struct SyncDevice: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var kind: String   // "iphone", "ipad", "mac", "web", "android"
    public var app: String?
    public init(id: String, name: String, kind: String, app: String? = nil) { self.id = id; self.name = name; self.kind = kind; self.app = app }
}

// MARK: - Crypto

public nonisolated enum InlySyncCrypto {
    public static let pairInfo = Data("inlysync/pair/v1".utf8)
    public static let sessionLabel = Data("inlysync/session/v1".utf8)

    public static func random(_ n: Int) -> Data {
        var g = SystemRandomNumberGenerator()
        return Data((0..<n).map { _ in UInt8.random(in: 0...255, using: &g) })
    }

    static func lp(_ p: Data) -> Data {
        var n = UInt32(p.count).bigEndian
        return Data(bytes: &n, count: 4) + p
    }

    public static func sha256(_ parts: [Data]) -> Data {
        var h = SHA256()
        for p in parts { h.update(data: lp(p)) }
        return Data(h.finalize())
    }

    public static func hmac(key: Data, _ parts: [Data]) -> Data {
        var m = HMAC<SHA256>(key: SymmetricKey(data: key))
        for p in parts { m.update(data: lp(p)) }
        return Data(m.finalize())
    }

    public static func same(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        var d: UInt8 = 0
        for (x, y) in zip(a, b) { d |= x ^ y }
        return d == 0
    }

    static func hkdf(_ ikm: Data, salt: Data, info: Data) -> Data {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: ikm), salt: salt, info: info, outputByteCount: 32)
            .withUnsafeBytes { Data($0) }
    }

    /// Commitment for one code digit: HMAC(nonce, side, round, digit, pkI, pkA). side is "i" (types the code) or "a" (shows it).
    public static func digitCommit(side: String, round: Int, digit: Character, nonce: Data, pkI: Data, pkA: Data) -> Data {
        hmac(key: nonce, [Data(side.utf8), Data("\(round)".utf8), Data(String(digit).utf8), pkI, pkA])
    }

    public static func pairTranscript(pkI: Data, pkA: Data, idI: String, idA: String) -> Data {
        sha256([pairInfo, pkI, pkA, Data(idI.utf8), Data(idA.utf8)])
    }

    public static func pairKey(shared: Data, transcript: Data, code: String) -> Data {
        hkdf(shared, salt: transcript + Data(code.utf8), info: pairInfo)
    }

    /// Phone and Mac are already paired for Inly Admin. Their sync key is derived from that key, so no second code.
    public static func keyFromAdminPairing(_ adminKey: Data, phoneId: String, macId: String) -> Data {
        hkdf(adminKey, salt: sha256([Data("inlysync/from-admin/v1".utf8), Data(phoneId.utf8), Data(macId.utf8)]), info: pairInfo)
    }

    /// TLS 1.2 PSK for native transport, derived from K. The PSK identity is the connecting device's id.
    public static func tlsPSK(_ key: Data) -> Data {
        hkdf(key, salt: Data("inlysync/tls-psk/v1".utf8), info: pairInfo)
    }

    /// Public PSK for pairing connections only; pairing security comes from the commit/reveal inside.
    public static var pairPSK: Data { sha256([Data("inlysync/pair-psk/v1".utf8)]) }

    public static func fingerprint(_ key: Data) -> String {
        let h = sha256([Data("inlysync/fp".utf8), key]).prefix(4).map { String(format: "%02X", $0) }.joined()
        return String(h.prefix(4)) + "-" + String(h.suffix(4))
    }

    public static func sessionTranscript(idI: String, idA: String, epkI: Data, epkA: Data, nI: Data, nA: Data) -> Data {
        sha256([sessionLabel, Data(idI.utf8), Data(idA.utf8), epkI, epkA, nI, nA])
    }

    public struct Keys: Sendable {
        public let i2a: SymmetricKey
        public let a2i: SymmetricKey
    }

    public static func sessionKeys(pairKey: Data, shared: Data, transcript: Data) -> Keys {
        let ikm = pairKey + shared
        return Keys(i2a: SymmetricKey(data: hkdf(ikm, salt: transcript, info: Data("i2a".utf8))),
                    a2i: SymmetricKey(data: hkdf(ikm, salt: transcript, info: Data("a2i".utf8))))
    }

    static func be8(_ v: UInt64) -> Data {
        var b = v.bigEndian
        return Data(bytes: &b, count: 8)
    }

    /// Sealed frame: seq(8, big-endian) || AES-256-GCM ciphertext || tag(16). Nonce = 4 zero bytes || seq. AAD = direction || seq.
    public static func seal(_ plain: Data, key: SymmetricKey, seq: UInt64, dir: String) throws -> Data {
        let s = be8(seq)
        let box = try AES.GCM.seal(plain, using: key, nonce: try AES.GCM.Nonce(data: Data(count: 4) + s), authenticating: Data(dir.utf8) + s)
        return s + box.ciphertext + box.tag
    }

    public static func open(_ sealed: Data, key: SymmetricKey, expectedSeq: UInt64, dir: String) throws -> Data {
        let b = [UInt8](sealed)
        guard b.count >= 8 + 16 else { throw SyncError.badFrame }
        let seq = b.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        guard seq == expectedSeq else { throw SyncError.replay }
        let s = Data(b[0..<8])
        let box = try AES.GCM.SealedBox(nonce: try AES.GCM.Nonce(data: Data(count: 4) + s),
                                        ciphertext: Data(b[8..<(b.count - 16)]), tag: Data(b[(b.count - 16)...]))
        return try AES.GCM.open(box, using: key, authenticating: Data(dir.utf8) + s)
    }
}

public nonisolated enum SyncError: Error, Sendable, Equatable {
    case badFrame, oversize, replay, auth, notPaired, pairingClosed, wrongCode, stale, refused(String)
}

// MARK: - Framing (4-byte big-endian length + body)

public nonisolated enum SyncFrame {
    public static func frame(_ body: Data) -> Data {
        var n = UInt32(body.count).bigEndian
        return Data(bytes: &n, count: 4) + body
    }

    public static func take(_ buffer: inout Data) throws -> Data? {
        guard buffer.count >= 4 else { return nil }
        let b = [UInt8](buffer.prefix(4))
        let len = Int(UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3]))
        guard len <= InlySyncSpec.maxFrame else { throw SyncError.oversize }
        guard buffer.count >= 4 + len else { return nil }
        let body = Data(buffer.dropFirst(4).prefix(len))
        buffer = Data(buffer.dropFirst(4 + len))
        return body
    }
}

// MARK: - Handshake frames (plain JSON before keys; Data fields are base64)

public nonisolated struct SyncHS: Codable, Sendable {
    public var t: String
    public var v: Int?
    public var id: String?
    public var name: String?
    public var kind: String?
    public var pk: Data?
    public var nonce: Data?
    public var value: Data?
    public var round: Int?
    public var ts: Double?
    public var reason: String?
    public init(t: String) { self.t = t; self.v = InlySyncSpec.version }
}

/// A device this one may sync with.
public nonisolated struct SyncPeerRecord: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var kind: String
    public var key: Data
    public var pairedAt: Date
    public var via: String     // "code" or "admin-pairing"
    public init(id: String, name: String, kind: String, key: Data, pairedAt: Date, via: String) {
        self.id = id; self.name = name; self.kind = kind; self.key = key; self.pairedAt = pairedAt; self.via = via
    }
}

// MARK: - Pairing (one-time 6-digit code)

/// The device where the code is typed.
public nonisolated final class SyncPairInitiator: @unchecked Sendable {
    let me: SyncDevice
    let code: [Character]
    private let eph = Curve25519.KeyAgreement.PrivateKey()
    private var pkA = Data()
    private var peer: SyncDevice?
    private var round = 0
    private var myNonce = Data()
    private var peerCommit = Data()
    private var key: Data?
    public private(set) var result: SyncPeerRecord?

    public init(me: SyncDevice, code: String) throws {
        let digits = code.filter(\.isNumber)
        guard digits.count == 6, digits.allSatisfy(\.isASCII) else { throw SyncError.wrongCode }
        self.me = me
        self.code = Array(digits)
    }

    var pkI: Data { eph.publicKey.rawRepresentation }

    public func start() -> SyncHS {
        var f = SyncHS(t: "pair1")
        f.id = me.id; f.name = me.name; f.kind = me.kind; f.pk = pkI
        return f
    }

    private func commit() -> SyncHS {
        myNonce = InlySyncCrypto.random(16)
        var f = SyncHS(t: "pc"); f.round = round
        f.value = InlySyncCrypto.digitCommit(side: "i", round: round, digit: code[round], nonce: myNonce, pkI: pkI, pkA: pkA)
        return f
    }

    public func handle(_ f: SyncHS) throws -> [SyncHS] {
        switch f.t {
        case "fail":
            throw SyncError.refused(f.reason ?? "The other device stopped pairing.")
        case "pair2":
            guard peer == nil, let id = f.id, InlySyncSpec.validId(id), let pk = f.pk, pk.count == 32 else { throw SyncError.badFrame }
            pkA = pk
            peer = SyncDevice(id: id, name: String((f.name ?? "Device").prefix(60)), kind: String((f.kind ?? "device").prefix(20)))
            return [commit()]
        case "pc":
            guard peer != nil, f.round == round, let c = f.value, c.count == 32 else { throw SyncError.badFrame }
            peerCommit = c
            var r = SyncHS(t: "pn"); r.round = round; r.value = myNonce
            return [r]
        case "pn":
            guard let peer, f.round == round, let n = f.value, n.count == 16, !peerCommit.isEmpty else { throw SyncError.badFrame }
            let expect = InlySyncCrypto.digitCommit(side: "a", round: round, digit: code[round], nonce: n, pkI: pkI, pkA: pkA)
            guard InlySyncCrypto.same(expect, peerCommit) else { throw SyncError.wrongCode }
            peerCommit = Data()
            round += 1
            if round < 6 { return [commit()] }
            let shared = try eph.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: pkA)).withUnsafeBytes { Data($0) }
            let t = InlySyncCrypto.pairTranscript(pkI: pkI, pkA: pkA, idI: me.id, idA: peer.id)
            let k = InlySyncCrypto.pairKey(shared: shared, transcript: t, code: String(code))
            key = k
            var r = SyncHS(t: "pok"); r.value = InlySyncCrypto.hmac(key: k, [Data("i-ok".utf8), t])
            return [r]
        case "pok":
            guard let peer, let k = key, let v = f.value else { throw SyncError.badFrame }
            let t = InlySyncCrypto.pairTranscript(pkI: pkI, pkA: pkA, idI: me.id, idA: peer.id)
            guard InlySyncCrypto.same(v, InlySyncCrypto.hmac(key: k, [Data("a-ok".utf8), t])) else { throw SyncError.auth }
            result = SyncPeerRecord(id: peer.id, name: peer.name, kind: peer.kind, key: k, pairedAt: Date(), via: "code")
            return []
        default:
            throw SyncError.badFrame
        }
    }
}

/// The device that shows the code.
public nonisolated final class SyncPairAcceptor: @unchecked Sendable {
    let me: SyncDevice
    let code: [Character]
    private var eph: Curve25519.KeyAgreement.PrivateKey?
    private var pkI = Data()
    private var peer: SyncDevice?
    private var round = 0
    private var initCommit = Data()
    private var myNonce = Data()
    private var key: Data?
    public private(set) var result: SyncPeerRecord?

    public init(me: SyncDevice, code: String) {
        self.me = me
        self.code = Array(code)
    }

    var pkA: Data { eph?.publicKey.rawRepresentation ?? Data() }

    public func handle(_ f: SyncHS) throws -> [SyncHS] {
        switch f.t {
        case "pair1":
            guard eph == nil, code.count == 6, let id = f.id, InlySyncSpec.validId(id), id != me.id, let pk = f.pk, pk.count == 32 else { throw SyncError.badFrame }
            pkI = pk
            peer = SyncDevice(id: id, name: String((f.name ?? "Device").prefix(60)), kind: String((f.kind ?? "device").prefix(20)))
            eph = Curve25519.KeyAgreement.PrivateKey()
            var r = SyncHS(t: "pair2"); r.id = me.id; r.name = me.name; r.kind = me.kind; r.pk = pkA
            return [r]
        case "pc":
            guard eph != nil, f.round == round, round < 6, let c = f.value, c.count == 32 else { throw SyncError.badFrame }
            initCommit = c
            myNonce = InlySyncCrypto.random(16)
            var r = SyncHS(t: "pc"); r.round = round
            r.value = InlySyncCrypto.digitCommit(side: "a", round: round, digit: code[round], nonce: myNonce, pkI: pkI, pkA: pkA)
            return [r]
        case "pn":
            guard let eph, let peer, f.round == round, let n = f.value, n.count == 16, !initCommit.isEmpty else { throw SyncError.badFrame }
            let expect = InlySyncCrypto.digitCommit(side: "i", round: round, digit: code[round], nonce: n, pkI: pkI, pkA: pkA)
            guard InlySyncCrypto.same(expect, initCommit) else { throw SyncError.wrongCode }
            var r = SyncHS(t: "pn"); r.round = round; r.value = myNonce
            initCommit = Data()
            round += 1
            if round == 6 {
                let shared = try eph.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: pkI)).withUnsafeBytes { Data($0) }
                let t = InlySyncCrypto.pairTranscript(pkI: pkI, pkA: pkA, idI: peer.id, idA: me.id)
                key = InlySyncCrypto.pairKey(shared: shared, transcript: t, code: String(code))
            }
            return [r]
        case "pok":
            guard let peer, let k = key, let v = f.value else { throw SyncError.badFrame }
            let t = InlySyncCrypto.pairTranscript(pkI: pkI, pkA: pkA, idI: peer.id, idA: me.id)
            guard InlySyncCrypto.same(v, InlySyncCrypto.hmac(key: k, [Data("i-ok".utf8), t])) else { throw SyncError.auth }
            result = SyncPeerRecord(id: peer.id, name: peer.name, kind: peer.kind, key: k, pairedAt: Date(), via: "code")
            var r = SyncHS(t: "pok"); r.value = InlySyncCrypto.hmac(key: k, [Data("a-ok".utf8), t])
            return [r]
        default:
            throw SyncError.badFrame
        }
    }
}

// MARK: - Session handshake (paired devices)

public nonisolated struct SyncSessionKeys: Sendable {
    public let send: SymmetricKey
    public let recv: SymmetricKey
    public let sendDir: String
    public let recvDir: String
}

public nonisolated final class SyncSessionInitiator: @unchecked Sendable {
    let me: String
    let peer: SyncPeerRecord
    private let eph = Curve25519.KeyAgreement.PrivateKey()
    private let nI = InlySyncCrypto.random(32)

    public init(me: String, peer: SyncPeerRecord) { self.me = me; self.peer = peer }

    public func start(now: Date = Date()) -> SyncHS {
        var f = SyncHS(t: "hello")
        f.id = me; f.pk = eph.publicKey.rawRepresentation; f.nonce = nI; f.ts = now.timeIntervalSince1970
        return f
    }

    public func finish(_ f: SyncHS) throws -> SyncSessionKeys {
        if f.t == "fail" { throw SyncError.refused(f.reason ?? "Not paired.") }
        guard f.t == "hello2", let id = f.id, id == peer.id, let epkA = f.pk, epkA.count == 32,
              let nA = f.nonce, nA.count == 32, let proof = f.value else { throw SyncError.badFrame }
        let shared = try eph.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: epkA)).withUnsafeBytes { Data($0) }
        let t = InlySyncCrypto.sessionTranscript(idI: me, idA: peer.id, epkI: eph.publicKey.rawRepresentation, epkA: epkA, nI: nI, nA: nA)
        guard InlySyncCrypto.same(proof, InlySyncCrypto.hmac(key: peer.key, [Data("a-ok".utf8), t])) else { throw SyncError.auth }
        let k = InlySyncCrypto.sessionKeys(pairKey: peer.key, shared: shared, transcript: t)
        return SyncSessionKeys(send: k.i2a, recv: k.a2i, sendDir: "i2a", recvDir: "a2i")
    }
}

public nonisolated enum SyncSessionAcceptor {
    /// Answers a hello from a paired device. `fresh` rejects a replayed hello nonce.
    public static func answer(_ f: SyncHS, me: String, lookup: (String) -> SyncPeerRecord?, fresh: (Data) -> Bool,
                              now: Date = Date()) throws -> (reply: SyncHS, keys: SyncSessionKeys, peer: SyncPeerRecord) {
        guard f.t == "hello", let id = f.id, let peer = lookup(id) else { throw SyncError.notPaired }
        guard let epkI = f.pk, epkI.count == 32, let nI = f.nonce, nI.count == 32, let ts = f.ts,
              abs(now.timeIntervalSince1970 - ts) < InlySyncSpec.helloSkew else { throw SyncError.stale }
        guard fresh(nI) else { throw SyncError.replay }
        let eph = Curve25519.KeyAgreement.PrivateKey()
        let nA = InlySyncCrypto.random(32)
        let shared = try eph.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: epkI)).withUnsafeBytes { Data($0) }
        let t = InlySyncCrypto.sessionTranscript(idI: id, idA: me, epkI: epkI, epkA: eph.publicKey.rawRepresentation, nI: nI, nA: nA)
        var r = SyncHS(t: "hello2")
        r.id = me; r.pk = eph.publicKey.rawRepresentation; r.nonce = nA
        r.value = InlySyncCrypto.hmac(key: peer.key, [Data("a-ok".utf8), t])
        let k = InlySyncCrypto.sessionKeys(pairKey: peer.key, shared: shared, transcript: t)
        return (r, SyncSessionKeys(send: k.a2i, recv: k.i2a, sendDir: "a2i", recvDir: "i2a"), peer)
    }
}

// MARK: - Sealed messages

public nonisolated struct SyncPresence: Codable, Equatable, Sendable {
    public var device: SyncDevice
    public var screen: String?
    public var at: Int64
    public init(device: SyncDevice, screen: String?, at: Int64) { self.device = device; self.screen = screen; self.at = at }
}

public nonisolated struct SyncMessage: Codable, Sendable {
    /// "hello" (device + vector, first sealed message each way), "delta", "presence", "bye",
    /// "webpair-open" (ask the Mac for a browser pairing code), "webpair-code" (the Mac's answer).
    public var t: String
    public var v: Int?
    public var device: SyncDevice?
    public var vector: [String: Int64]?
    public var entries: [SyncEntry]?
    public var presence: [SyncPresence]?
    public var code: String?
    public var note: String?
    /// With "webpair-code": where browsers on Ry's network open the web app (never a public address).
    public var url: String?
    public init(t: String) { self.t = t; self.v = InlySyncSpec.version }
}

// MARK: - Network policy (same rules as the Admin relay)

public nonisolated enum InlySyncNet {
    public struct Subnet: Equatable, Sendable {
        public let name: String
        public let family: Int32
        public let address: Data
        public let netmask: Data
        public init(name: String, family: Int32, address: Data, netmask: Data) {
            self.name = name; self.family = family; self.address = address; self.netmask = netmask
        }
        func contains(_ peer: Data) -> Bool {
            guard peer.count == address.count, peer.count == netmask.count else { return false }
            for i in 0..<peer.count where (peer[i] & netmask[i]) != (address[i] & netmask[i]) { return false }
            return true
        }
    }

    public static func localSubnets() -> [Subnet] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return [] }
        defer { freeifaddrs(ifaddr) }
        var out: [Subnet] = []
        var cursor = ifaddr
        while let p = cursor {
            cursor = p.pointee.ifa_next
            guard (Int32(p.pointee.ifa_flags) & IFF_UP) != 0, let sa = p.pointee.ifa_addr, let nm = p.pointee.ifa_netmask else { continue }
            let name = String(cString: p.pointee.ifa_name)
            let family = Int32(sa.pointee.sa_family)
            if family == AF_INET {
                var a = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                var m = nm.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                let ad = withUnsafeBytes(of: &a) { Data($0) }, md = withUnsafeBytes(of: &m) { Data($0) }
                if md.contains(where: { $0 != 0 }) { out.append(Subnet(name: name, family: AF_INET, address: ad, netmask: md)) }
            } else if family == AF_INET6 {
                var a = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
                var m = nm.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
                let ad = withUnsafeBytes(of: &a) { Data($0) }, md = withUnsafeBytes(of: &m) { Data($0) }
                if md.contains(where: { $0 != 0 }) { out.append(Subnet(name: name, family: AF_INET6, address: ad, netmask: md)) }
            }
        }
        return out
    }

    /// Loopback, RFC 1918, link-local, IPv6 unique-local, and any address on the same subnet as an active
    /// interface (this covers base Wi-Fi on 100.64.0.0/10). Everything else is dropped.
    public static func allowed(_ ep: NWEndpoint, subnets: [Subnet]? = nil) -> Bool {
        let nets = subnets ?? localSubnets()
        switch ep {
        case .hostPort(let host, _):
            switch host {
            case .ipv4(let a):
                let raw = a.rawValue
                guard raw.count == 4 else { return false }
                let x = Int(raw[0]), y = Int(raw[1])
                if x == 127 || x == 10 || (x == 192 && y == 168) || (x == 172 && (16...31).contains(y)) || (x == 169 && y == 254) { return true }
                return nets.contains { $0.family == AF_INET && $0.contains(raw) }
            case .ipv6(let a):
                let s = String(describing: a).lowercased()
                if s == "::1" || s.hasPrefix("::1%") { return true }
                if nets.contains(where: { $0.family == AF_INET6 && $0.contains(a.rawValue) }) { return true }
                if s.hasPrefix("fe8") || s.hasPrefix("fe9") || s.hasPrefix("fea") || s.hasPrefix("feb") { return true }
                if s.hasPrefix("fc") || s.hasPrefix("fd") { return true }
                if s.hasPrefix("::ffff:") {
                    let parts = s.dropFirst(7).split(separator: ".").compactMap { UInt8($0) }
                    if parts.count == 4, let v4 = IPv4Address(Data(parts)) { return allowed(.hostPort(host: .ipv4(v4), port: 1), subnets: nets) }
                }
                return false
            case .name(let n, _):
                let l = n.lowercased()
                return l == "localhost" || l.hasSuffix(".local") || l.hasSuffix(".local.")
            @unknown default:
                return false
            }
        case .service:
            return true
        default:
            return false
        }
    }

    /// Short, non-reversible tag advertised over Bonjour so paired devices recognise each other.
    public static func tag(_ deviceId: String) -> String {
        InlySyncCrypto.sha256([Data("inlysync/tag".utf8), Data(deviceId.utf8)]).prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    public static func tlsParameters(psks: [(identity: String, key: Data)]) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        for p in psks {
            let k = p.key.withUnsafeBytes { DispatchData(bytes: $0) }
            let i = Data(p.identity.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
            sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions, k as __DispatchData, i as __DispatchData)
        }
        sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.connectionTimeout = 8
        let params = NWParameters(tls: tls, tcp: tcp)
        params.includePeerToPeer = false
        params.allowLocalEndpointReuse = true
        return params
    }
}
