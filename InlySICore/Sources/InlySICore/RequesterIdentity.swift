// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Who's asking (Ry, 18 Nov 2026: "brain b should be able to identify who's asking for what using a secure dynamic and
// unique id code, for different parts of the app, inly admin should be able to peek into it").
//
// Every part of the app that asks Inly SI or its data for something is a requester (Journal, Bloodbook, the Inly SI
// chat, Live Picture, health, widgets, Live Activities, background tasks, Admin, ...). Each request carries a
// short-lived token: HMAC-SHA256 (CryptoKit) over version, component, launch instance, purpose, nonce, issue and expiry
// times and key epoch, under a per-component key derived (HKDF) from one 256-bit master key kept in the Keychain.
// The component key rotates every epoch (15 minutes); tokens live 60 seconds; every nonce is accepted once.
// Brain B and the rules check the token and name the requester before any other decision. Unknown, forged, expired,
// replayed, wrong-component or not-allowed-purpose requests are held ("I'm unsure").
//
// Decisions are written to an encrypted local log (AES-GCM, key derived from the same master) with the requester,
// purpose, verdict and time only: never prompts, drafts or other personal content. Inly Admin reads it in
// "Who's asking". Nothing leaves the device.
//
// Honest limit: every part of one app runs in one process, so this proves *which part of Inly's own code* asked and
// stops spoofed or replayed requests that arrive as data (intents, deep links, widgets, synced or pasted text); it is
// not a wall against code already running inside the app. That is what the OS sandbox is for.

import CryptoKit
import Foundation
#if canImport(Security)
import Security
#endif

// MARK: - Requesters

public enum InlyRequester: String, Sendable, Codable, CaseIterable {
    case journal, bloodbook, inlySIChat, livePicture, health, widgets, liveActivities, backgroundTasks
    case weeklyCheckIn, workFocus, sync, settings, forYou, maps, focusOnMe, threeBrains, admin

    public var title: String {
        switch self {
        case .journal: return "Journal"
        case .bloodbook: return "Bloodbook"
        case .inlySIChat: return "Inly SI chat"
        case .livePicture: return "Live Picture"
        case .health: return "Health"
        case .widgets: return "Widgets"
        case .liveActivities: return "Live Activities"
        case .backgroundTasks: return "Background tasks"
        case .weeklyCheckIn: return "Weekly check-in"
        case .workFocus: return "Work Focus"
        case .sync: return "Sync"
        case .settings: return "Settings"
        case .forYou: return "For You"
        case .maps: return "Maps"
        case .focusOnMe: return "Focus on me"
        case .threeBrains: return "Three brains"
        case .admin: return "Inly Admin"
        }
    }

    /// Two-letter tag for the short id code shown in Admin (e.g. "BB-3F9A-21C7").
    public var tag: String {
        switch self {
        case .journal: return "JN"
        case .bloodbook: return "BB"
        case .inlySIChat: return "SI"
        case .livePicture: return "LP"
        case .health: return "HL"
        case .widgets: return "WG"
        case .liveActivities: return "LA"
        case .backgroundTasks: return "BG"
        case .weeklyCheckIn: return "WC"
        case .workFocus: return "WF"
        case .sync: return "SY"
        case .settings: return "ST"
        case .forYou: return "FY"
        case .maps: return "MP"
        case .focusOnMe: return "FM"
        case .threeBrains: return "TB"
        case .admin: return "AD"
        }
    }

    /// What each part may ask for. Anything else is held, even with a valid token.
    public var allowedPurposes: Set<InlyRequestPurpose> {
        switch self {
        case .journal: return [.inlySIReply, .readMemory, .writeMemory, .readJournal, .writeJournal]
        case .bloodbook: return [.inlySIReply, .readMemory, .readHealthSummary]
        case .inlySIChat: return [.inlySIReply, .readMemory, .writeMemory, .readHealthSummary, .readJournal]
        case .livePicture: return [.readHealthSummary, .readMemory, .writeMemory]
        case .health: return [.readHealthSummary, .writeMemory]
        case .widgets: return [.showGlance]
        case .liveActivities: return [.showGlance]
        case .backgroundTasks: return [.tidy, .writeMemory, .syncState]
        case .weeklyCheckIn: return [.inlySIReply, .readMemory, .writeMemory, .showGlance]
        case .workFocus: return [.readMemory, .writeMemory]
        case .sync: return [.syncState]
        case .settings: return [.readMemory, .exportData, .deleteData]
        case .forYou: return [.inlySIReply, .readMemory]
        case .maps: return [.readMemory]
        case .focusOnMe: return [.inlySIReply, .readMemory, .writeMemory]
        case .threeBrains: return [.inlySIReply]
        case .admin: return Set(InlyRequestPurpose.allCases)
        }
    }
}

public enum InlyRequestPurpose: String, Sendable, Codable, CaseIterable {
    case inlySIReply, readMemory, writeMemory, readJournal, writeJournal, readHealthSummary
    case showGlance, tidy, syncState, exportData, deleteData

    public var title: String {
        switch self {
        case .inlySIReply: return "Inly SI answer"
        case .readMemory: return "Read memory"
        case .writeMemory: return "Write memory"
        case .readJournal: return "Read journal"
        case .writeJournal: return "Write journal"
        case .readHealthSummary: return "Read health summary"
        case .showGlance: return "Show a glance"
        case .tidy: return "Nightly tidy"
        case .syncState: return "Sync state"
        case .exportData: return "Export data"
        case .deleteData: return "Delete data"
        }
    }
}

// MARK: - Token

public struct InlyRequestToken: Sendable, Codable, Equatable {
    public static let version = 1
    public var v: Int
    /// Raw component id. A string on purpose, so an unknown part is detected instead of failing to decode.
    public var component: String
    /// Random per launch of that part; makes the id code dynamic.
    public var instance: String
    public var purpose: String
    public var nonce: String
    public var issuedAt: Double
    public var expiresAt: Double
    public var epoch: Int64
    public var mac: String

    /// "BB-3F9A-21C7": part tag, then the launch instance, then this request. Shown in Admin, never secret.
    public var idCode: String {
        let tag = InlyRequester(rawValue: component)?.tag ?? "??"
        return "\(tag)-\(instance.prefix(4).uppercased())-\(nonce.prefix(4).uppercased())"
    }

    func signedBytes() -> Data {
        // Length-prefixed fields: no two different tokens can produce the same bytes.
        var d = Data()
        for f in ["\(v)", component, instance, purpose, nonce, "\(Int64(issuedAt * 1000))", "\(Int64(expiresAt * 1000))", "\(epoch)"] {
            let b = Data(f.utf8)
            var n = UInt32(b.count).bigEndian
            d.append(Data(bytes: &n, count: 4))
            d.append(b)
        }
        return d
    }
}

// MARK: - Keys

/// Where the master key comes from. The app uses the Keychain; tests pass a fixed key.
public protocol InlyRequesterKeySource: Sendable {
    func masterKey() -> Data?
}

public struct InlyFixedRequesterKey: InlyRequesterKeySource {
    let key: Data
    public init(_ key: Data) { self.key = key }
    public func masterKey() -> Data? { key }
}

/// 256-bit master key in the Keychain (this device only, after first unlock, never synced or backed up in the clear).
/// Created only when the Keychain says it doesn't exist; any other Keychain error returns nil (requests are then held)
/// and never replaces the key.
public final class InlyKeychainRequesterKey: InlyRequesterKeySource, @unchecked Sendable {
    public static let shared = InlyKeychainRequesterKey()
    private let service: String
    private let account = "inly.requester.master.v1"
    private let lock = NSLock()
    private var cached: Data?

    public init(service: String = "com.inly.hub.requesters") { self.service = service }

    public func masterKey() -> Data? {
        lock.lock(); defer { lock.unlock() }
        if let cached { return cached }
        #if canImport(Security)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        let st = SecItemCopyMatching(q as CFDictionary, &out)
        if st == errSecSuccess, let d = out as? Data, d.count == 32 { cached = d; return d }
        guard st == errSecItemNotFound else { return nil }
        let fresh = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        let add: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                  kSecAttrAccount as String: account, kSecValueData as String: fresh,
                                  kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let a = SecItemAdd(add as CFDictionary, nil)
        guard a == errSecSuccess || a == errSecDuplicateItem else { return nil }
        var back: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &back) == errSecSuccess, let d = back as? Data, d.count == 32 { cached = d; return d }
        return nil
        #else
        return nil
        #endif
    }
}

enum InlyRequesterCrypto {
    static let epochSeconds: Double = 15 * 60

    static func epoch(at t: Double) -> Int64 { Int64((t / epochSeconds).rounded(.down)) }

    static func componentKey(master: Data, component: String, epoch: Int64) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: master),
                               salt: Data("inly.requester.v1".utf8),
                               info: Data("\(component)|\(epoch)".utf8), outputByteCount: 32)
    }

    static func logKey(master: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: master),
                               info: Data("inly.requester.log.v1".utf8), outputByteCount: 32)
    }

    static func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }

    static func random(_ n: Int) -> String {
        var g = SystemRandomNumberGenerator()
        return hex(Data((0..<n).map { _ in UInt8.random(in: 0...255, using: &g) }))
    }
}

// MARK: - Issuing

/// One per part of the app per launch. Its `instance` is random each launch, so the id code changes every launch.
public struct InlyRequestIssuer: Sendable {
    public let requester: InlyRequester
    public let instance: String
    let keys: any InlyRequesterKeySource
    public static let lifetime: Double = 60

    public init(_ requester: InlyRequester, keys: any InlyRequesterKeySource = InlyKeychainRequesterKey.shared,
                instance: String? = nil) {
        self.requester = requester
        self.keys = keys
        self.instance = instance ?? InlyRequesterCrypto.random(8)
    }

    /// nil when the master key can't be read (for example before first unlock); the request is then held.
    public func issue(_ purpose: InlyRequestPurpose, now: Date = Date()) -> InlyRequestToken? {
        guard let master = keys.masterKey() else { return nil }
        let t = now.timeIntervalSince1970
        let epoch = InlyRequesterCrypto.epoch(at: t)
        var tok = InlyRequestToken(v: InlyRequestToken.version, component: requester.rawValue, instance: instance,
                                   purpose: purpose.rawValue, nonce: InlyRequesterCrypto.random(16),
                                   issuedAt: t, expiresAt: t + Self.lifetime, epoch: epoch, mac: "")
        let key = InlyRequesterCrypto.componentKey(master: master, component: requester.rawValue, epoch: epoch)
        tok.mac = InlyRequesterCrypto.hex(Data(HMAC<SHA256>.authenticationCode(for: tok.signedBytes(), using: key)))
        return tok
    }
}

// MARK: - Verifying

public enum InlyRequestVerdict: String, Sendable, Codable, Equatable {
    case ok, missing, unknownComponent, wrongComponent, purposeNotAllowed, forged, expired, notYetValid, replayed, noKey

    public var allowed: Bool { self == .ok }

    /// Plain words for Brain B's reason and the Admin view.
    public var reason: String {
        switch self {
        case .ok: return "Requester verified."
        case .missing: return "No requester token, so Brain B can't tell who's asking."
        case .unknownComponent: return "The token names a part of the app Inly doesn't have."
        case .wrongComponent: return "The token belongs to a different part of the app than the one asking."
        case .purposeNotAllowed: return "That part of the app isn't allowed to ask for this."
        case .forged: return "The token's signature doesn't match. It wasn't made by Inly."
        case .expired: return "The token expired."
        case .notYetValid: return "The token's time is in the future."
        case .replayed: return "This token was already used once."
        case .noKey: return "The requester key isn't available yet (locked after a restart)."
        }
    }
}

public struct InlyRequestCheck: Sendable, Equatable {
    public var verdict: InlyRequestVerdict
    public var requester: InlyRequester?
    public var idCode: String
    public var purpose: String
}

/// Thread-safe. Keeps each nonce until its token expires, so a token works once.
public final class InlyRequestVerifier: @unchecked Sendable {
    let keys: any InlyRequesterKeySource
    private let lock = NSLock()
    private var seen: [String: Double] = [:]   // nonce -> expiresAt
    public static let skew: Double = 5
    public static let maxSeen = 4096

    public init(keys: any InlyRequesterKeySource = InlyKeychainRequesterKey.shared) { self.keys = keys }

    /// - expected: the part of the app the caller knows is asking (for example the screen that sent the message).
    public func check(_ token: InlyRequestToken?, expected: InlyRequester? = nil, purpose: InlyRequestPurpose? = nil,
                      now: Date = Date()) -> InlyRequestCheck {
        guard let token else {
            return InlyRequestCheck(verdict: .missing, requester: nil, idCode: "—", purpose: purpose?.rawValue ?? "")
        }
        func out(_ v: InlyRequestVerdict) -> InlyRequestCheck {
            InlyRequestCheck(verdict: v, requester: InlyRequester(rawValue: token.component), idCode: token.idCode, purpose: token.purpose)
        }
        guard token.v == InlyRequestToken.version, let who = InlyRequester(rawValue: token.component) else { return out(.unknownComponent) }
        guard let master = keys.masterKey() else { return out(.noKey) }
        // Signature first, in constant time, so nothing below trusts unsigned fields.
        let key = InlyRequesterCrypto.componentKey(master: master, component: token.component, epoch: token.epoch)
        guard let mac = Self.unhex(token.mac),
              HMAC<SHA256>.isValidAuthenticationCode(mac, authenticating: token.signedBytes(), using: key) else { return out(.forged) }
        if let expected, expected != who { return out(.wrongComponent) }
        guard let p = InlyRequestPurpose(rawValue: token.purpose) else { return out(.purposeNotAllowed) }
        if let purpose, purpose != p { return out(.purposeNotAllowed) }
        guard who.allowedPurposes.contains(p) else { return out(.purposeNotAllowed) }
        let t = now.timeIntervalSince1970
        // Epoch must match the issue time (a key from another epoch can't be borrowed).
        guard InlyRequesterCrypto.epoch(at: token.issuedAt) == token.epoch,
              token.expiresAt - token.issuedAt <= InlyRequestIssuer.lifetime + 0.001 else { return out(.forged) }
        if token.issuedAt > t + Self.skew { return out(.notYetValid) }
        if t > token.expiresAt + Self.skew { return out(.expired) }
        lock.lock(); defer { lock.unlock() }
        if seen.count > Self.maxSeen { seen = seen.filter { $0.value + Self.skew >= t } }
        if seen[token.nonce] != nil { return out(.replayed) }
        seen[token.nonce] = token.expiresAt
        return out(.ok)
    }

    static func unhex(_ s: String) -> Data? {
        guard s.count == 64 else { return nil }
        var d = Data(capacity: 32)
        var i = s.startIndex
        while i < s.endIndex {
            let j = s.index(i, offsetBy: 2)
            guard let b = UInt8(s[i..<j], radix: 16) else { return nil }
            d.append(b); i = j
        }
        return d
    }
}

// MARK: - Encrypted decision log

public struct InlyRequestLogEntry: Sendable, Codable, Equatable, Identifiable {
    public var id: UUID
    public var at: Date
    public var idCode: String
    public var component: String
    public var purpose: String
    public var verdict: InlyRequestVerdict
    /// What happened next: "checked", "sent", "held (I'm unsure)", "allowed", "denied". Never content.
    public var decision: String

    public var requesterTitle: String { InlyRequester(rawValue: component)?.title ?? "Unknown part (\(component.prefix(24)))" }
}

/// AES-GCM sealed file, at most 500 entries, newest first. Holds no prompts, drafts or personal content.
public final class InlyRequestLog: @unchecked Sendable {
    public static let maxEntries = 500
    private let url: URL?
    private let keys: any InlyRequesterKeySource
    private let lock = NSLock()
    private var entries: [InlyRequestLogEntry] = []
    private var loaded = false

    /// url nil = memory only (tests, previews).
    public init(url: URL?, keys: any InlyRequesterKeySource = InlyKeychainRequesterKey.shared) {
        self.url = url
        self.keys = keys
    }

    public static func standardURL() -> URL {
        CoreStorage.standardDirectory().appendingPathComponent("requests.v1.sealed")
    }

    public func record(_ check: InlyRequestCheck, decision: String, at: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        loadLocked()
        let e = InlyRequestLogEntry(id: UUID(), at: at, idCode: String(check.idCode.prefix(16)),
                                    component: String((check.requester?.rawValue ?? "unknown").prefix(32)),
                                    purpose: String(check.purpose.prefix(32)), verdict: check.verdict,
                                    decision: String(decision.prefix(40)))
        entries.insert(e, at: 0)
        if entries.count > Self.maxEntries { entries.removeLast(entries.count - Self.maxEntries) }
        persistLocked()
    }

    public func recent(_ n: Int = 200) -> [InlyRequestLogEntry] {
        lock.lock(); defer { lock.unlock() }
        loadLocked()
        return Array(entries.prefix(n))
    }

    private func loadLocked() {
        guard !loaded else { return }
        guard let url else { loaded = true; return }
        guard FileManager.default.fileExists(atPath: url.path) else { loaded = true; return }
        guard let master = keys.masterKey(), let box = try? Data(contentsOf: url) else { return }  // retry later
        if let sealed = try? AES.GCM.SealedBox(combined: box),
           let plain = try? AES.GCM.open(sealed, using: InlyRequesterCrypto.logKey(master: master), authenticating: Data("inly.requests.v1".utf8)),
           let list = try? JSONDecoder().decode([InlyRequestLogEntry].self, from: plain) {
            entries = list + entries
        }
        loaded = true
    }

    private func persistLocked() {
        guard loaded, let url, let master = keys.masterKey(), let plain = try? JSONEncoder().encode(entries),
              let box = try? AES.GCM.seal(plain, using: InlyRequesterCrypto.logKey(master: master),
                                          authenticating: Data("inly.requests.v1".utf8)).combined else { return }
        let storage = CoreStorage(directory: url.deletingLastPathComponent())
        try? storage.writeAtomic(box, to: url)
    }
}

// MARK: - Gate used by the brains

/// Issuers for each part, one verifier, one log. Brain B and the rules call `check` before deciding anything.
public final class InlyRequestGate: @unchecked Sendable {
    public let verifier: InlyRequestVerifier
    public let log: InlyRequestLog
    private let keys: any InlyRequesterKeySource
    private let lock = NSLock()
    private var issuers: [InlyRequester: InlyRequestIssuer] = [:]
    /// Last 30 checks in memory for the live list in Admin.
    private var live: [InlyRequestLogEntry] = []

    public init(keys: any InlyRequesterKeySource = InlyKeychainRequesterKey.shared, logURL: URL? = InlyRequestLog.standardURL()) {
        self.keys = keys
        self.verifier = InlyRequestVerifier(keys: keys)
        self.log = InlyRequestLog(url: logURL, keys: keys)
    }

    public func issuer(_ r: InlyRequester) -> InlyRequestIssuer {
        lock.lock(); defer { lock.unlock() }
        if let i = issuers[r] { return i }
        let i = InlyRequestIssuer(r, keys: keys)
        issuers[r] = i
        return i
    }

    public func token(for r: InlyRequester, _ purpose: InlyRequestPurpose, now: Date = Date()) -> InlyRequestToken? {
        issuer(r).issue(purpose, now: now)
    }

    /// Verify only (no log line yet). Call `record` once the decision is known.
    public func verify(_ token: InlyRequestToken?, expected: InlyRequester?, purpose: InlyRequestPurpose,
                       now: Date = Date()) -> InlyRequestCheck {
        verifier.check(token, expected: expected, purpose: purpose, now: now)
    }

    @discardableResult
    public func check(_ token: InlyRequestToken?, expected: InlyRequester?, purpose: InlyRequestPurpose,
                      decision: String = "checked", now: Date = Date()) -> InlyRequestCheck {
        let c = verify(token, expected: expected, purpose: purpose, now: now)
        record(c, decision: decision, now: now)
        return c
    }

    public func record(_ c: InlyRequestCheck, decision: String, now: Date = Date()) {
        log.record(c, decision: decision, at: now)
        lock.lock()
        live.insert(InlyRequestLogEntry(id: UUID(), at: now, idCode: c.idCode, component: c.requester?.rawValue ?? "unknown",
                                        purpose: c.purpose, verdict: c.verdict, decision: decision), at: 0)
        if live.count > 30 { live.removeLast(live.count - 30) }
        lock.unlock()
    }

    public func liveRequests() -> [InlyRequestLogEntry] {
        lock.lock(); defer { lock.unlock() }
        return live
    }
}
