// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin (pub-sync-icloud). iCloud sync is ON by default (Ry, 18 Nov 2026: "iCloud sync is never optional, it's
// always on by default"). The switch in Devices still lets a person turn it off, and that choice is kept.
// The same sync entries, kept in the user's *private* CloudKit database so devices catch up when they aren't on
// the same Wi-Fi.
//
// End-to-end encrypted before anything leaves the iPhone: each entry is sealed with ChaChaPoly (CryptoKit) under
// a 256-bit sync key that lives only in the Keychain and travels between the user's own devices through iCloud
// Keychain (end-to-end encrypted by Apple). The record name is a keyed hash of the field key, so even field names
// aren't readable. The sealed box also sits in CloudKit's encryptedValues, so Apple stores only ciphertext.
// The Recovery Key backup of this key is part of the encryption plan (post-big-push) and isn't built yet.
//
// INLY_SYNC_ICLOUD is set in both Admin configurations (Debug and Release). It needs the iCloud container on Ry's
// paid Apple Developer account (see ios/CHANGELOG-BIGPUSH/pub-sync-icloud.md).

import CryptoKit
import Foundation
import Security
#if INLY_SYNC_ICLOUD
import CloudKit
#endif

@MainActor
final class InlySyncCloud {
    static let shared = InlySyncCloud()

    #if INLY_SYNC_ICLOUD
    static let containerId = "iCloud.com.inly.hub.admin"
    /// Compiled in AND signed for the container (InlySyncCloudGate). False on unsigned/Personal Team builds.
    /// Always false in Inly Admin: the gate answers .routedThroughMac there (Admin talks only to the Mac).
    static let available: Bool = { if case .ready = InlySyncCloudGate.current(containerId: containerId) { return true }; if case .noAccount = InlySyncCloudGate.current(containerId: containerId) { return true }; return false }()
    private let zone = CKRecordZone.ID(zoneName: "InlySync", ownerName: CKCurrentUserDefaultName)
    private var db: CKDatabase { CKContainer(identifier: Self.containerId).privateCloudDatabase }
    private var enabled = false
    /// True once this iPhone is signed in to iCloud and the zone exists.
    private var accountReady = false
    private var pending: [String: SyncEntry] = [:]
    private var flushTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private static let tokenKey = "inlySync.cloudToken"
    #else
    static let available = false
    #endif

    /// What the Devices screen shows about the iCloud copy ("" when it's working or switched off).
    private(set) var statusText = ""

    private init() {}

    func setEnabled(_ on: Bool, service: InlySyncService) {
        #if INLY_SYNC_ICLOUD
        enabled = on
        accountReady = false
        pollTask?.cancel()
        statusText = ""
        guard on else { return }
        // Crash fix 18 Nov 2026: no CKContainer at all unless this build is signed for the container.
        guard Self.available else {
            statusText = InlySyncCloudGate.current(containerId: Self.containerId) == .routedThroughMac ? InlySyncCloudGate.viaMacText : InlySyncCloudGate.unavailableText
            return
        }
        pollTask = Task { @MainActor [weak self] in
            guard let self else { return }
            // On by default, but nothing is sent until this iPhone is signed in to iCloud (checked every 60 s).
            while !Task.isCancelled, self.enabled {
                if await self.accountAvailable() { break }
                try? await Task.sleep(for: .seconds(60))
            }
            guard !Task.isCancelled, self.enabled else { return }
            await self.ensureZone()
            self.accountReady = true
            await self.uploadAll(service)
            while !Task.isCancelled, self.enabled {
                await self.pull(service)
                try? await Task.sleep(for: .seconds(60))
            }
        }
        #endif
    }

    func didSet(_ values: [(String, String?)], service: InlySyncService) {
        #if INLY_SYNC_ICLOUD
        guard enabled, accountReady else { return }
        for (k, _) in values {
            if let e = service.snapshotEntries().first(where: { $0.k == k }) { pending[k] = e }
        }
        flushTask?.cancel()
        flushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            let batch = Array(self.pending.values)
            self.pending = [:]
            await self.push(batch)
        }
        #endif
    }

    #if INLY_SYNC_ICLOUD
    private func accountAvailable() async -> Bool {
        switch InlySyncCloudGate.current(containerId: Self.containerId) {
        case .notOnThisBuild: statusText = InlySyncCloudGate.unavailableText; return false
        case .routedThroughMac: statusText = InlySyncCloudGate.viaMacText; return false
        case .noAccount: statusText = InlySyncCloudGate.noAccountText; return false
        case .ready: statusText = ""
        }
        return (try? await CKContainer(identifier: Self.containerId).accountStatus()) == .available
    }

    private func ensureZone() async {
        _ = try? await db.modifyRecordZones(saving: [CKRecordZone(zoneID: zone)], deleting: [])
    }

    /// v2 record: name = keyed hash of the field key; encryptedValues["box"] = ChaChaPoly box of the whole entry,
    /// bound to the record name. Nothing readable is stored, not even the field name.
    private func record(_ e: SyncEntry, key: SymmetricKey) -> CKRecord? {
        let name = InlySyncCloudCrypto.recordName(for: e.k, key: key)
        guard let box = InlySyncCloudCrypto.seal(e, recordName: name, key: key) else { return nil }
        let r = CKRecord(recordType: "SyncEntry", recordID: CKRecord.ID(recordName: name, zoneID: zone))
        r.encryptedValues["box"] = box
        r.encryptedValues["kid"] = InlySyncCloudCrypto.keyId(key)
        r.encryptedValues["fmt"] = Int64(2)
        return r
    }

    private func uploadAll(_ service: InlySyncService) async { await push(service.snapshotEntries()) }

    private func push(_ entries: [SyncEntry]) async {
        // No key, no upload: plaintext never leaves the iPhone. Retries on the next change or the next 60 s pull.
        guard case .success(let key) = InlySyncCloudKey.load() else { return }
        let lid = InlyNetwork.begin(host: "icloud.com", feature: .sync, capability: "icloud",
                                    purpose: "Syncing to iCloud", optedIn: true)
        defer { InlyNetwork.end(lid) }
        for chunk in stride(from: 0, to: entries.count, by: 200).map({ Array(entries[$0..<min($0 + 200, entries.count)]) }) {
            // Last writer wins is decided by the stamps on read, so overwriting the server copy is safe.
            let records = chunk.compactMap { record($0, key: key) }
            _ = try? await db.modifyRecords(saving: records, deleting: [], savePolicy: .allKeys, atomically: false)
        }
    }

    private func pull(_ service: InlySyncService) async {
        guard case .success(let key) = InlySyncCloudKey.load() else { return }
        let lid = InlyNetwork.begin(host: "icloud.com", feature: .sync, capability: "icloud",
                                    purpose: "Syncing to iCloud", optedIn: true)
        defer { InlyNetwork.end(lid) }
        var token: CKServerChangeToken? = UserDefaults.standard.data(forKey: Self.tokenKey).flatMap {
            try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0)
        }
        var more = true
        while more {
            guard let changes = try? await db.recordZoneChanges(inZoneWith: zone, since: token) else { return }
            var got: [SyncEntry] = []
            for (_, result) in changes.modificationResultsByID {
                guard case .success(let mod) = result else { continue }
                let r = mod.record
                if let box = r.encryptedValues["box"] as? Data {
                    // Sealed with another key (a device that hasn't caught up on iCloud Keychain yet): skip, keep it.
                    if let e = InlySyncCloudCrypto.open(box, recordName: r.recordID.recordName, key: key) { got.append(e) }
                    continue
                }
                // v1 records (before 18 Nov 2026) kept fields in encryptedValues only. Read them once so nothing is
                // lost; the next upload rewrites the entry as a sealed v2 record.
                guard let k = r.encryptedValues["k"] as? String, let sText = r.encryptedValues["s"] as? String,
                      let s = SyncJSON.decode(SyncStamp.self, sText), let q = r.encryptedValues["q"] as? Int64 else { continue }
                got.append(SyncEntry(k: k, v: r.encryptedValues["v"] as? String, s: s, q: q))
            }
            if !got.isEmpty { service.mergeFromCloud(got) }
            token = changes.changeToken
            if let data = try? NSKeyedArchiver.archivedData(withRootObject: changes.changeToken, requiringSecureCoding: true) {
                UserDefaults.standard.set(data, forKey: Self.tokenKey)
            }
            more = changes.moreComing
        }
    }
    #endif
}


/// Sealing for iCloud sync records. CryptoKit only; nothing homemade.
nonisolated enum InlySyncCloudCrypto {
    static func recordName(for fieldKey: String, key: SymmetricKey) -> String {
        let nameKey = HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("inly.sync.cloud.name.v1".utf8), outputByteCount: 32)
        let mac = HMAC<SHA256>.authenticationCode(for: Data(fieldKey.utf8), using: nameKey)
        return "e2-" + Data(mac).prefix(20).map { String(format: "%02x", $0) }.joined()
    }

    static func keyId(_ key: SymmetricKey) -> String {
        let idKey = HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("inly.sync.cloud.kid.v1".utf8), outputByteCount: 32)
        return idKey.withUnsafeBytes { Data($0) }.prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    private static func boxKey(_ key: SymmetricKey) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("inly.sync.cloud.box.v1".utf8), outputByteCount: 32)
    }

    static func seal(_ e: SyncEntry, recordName: String, key: SymmetricKey) -> Data? {
        guard let plain = try? JSONEncoder().encode(e) else { return nil }
        return try? ChaChaPoly.seal(plain, using: boxKey(key), authenticating: Data(recordName.utf8)).combined
    }

    static func open(_ box: Data, recordName: String, key: SymmetricKey) -> SyncEntry? {
        guard let sealed = try? ChaChaPoly.SealedBox(combined: box),
              let plain = try? ChaChaPoly.open(sealed, using: boxKey(key), authenticating: Data(recordName.utf8)),
              let e = try? JSONDecoder().decode(SyncEntry.self, from: plain),
              InlySyncCloudCrypto.recordName(for: e.k, key: key) == recordName else { return nil }
        return e
    }
}

/// The iCloud sync key. Shared only between the user's own devices through iCloud Keychain (synchronizable,
/// end-to-end encrypted by Apple). It is created only when the Keychain says no key exists anywhere; any other
/// Keychain error (for example the iPhone is locked) means "try again later", never "make a new key".
nonisolated enum InlySyncCloudKey {
    enum Failure: Error, Equatable { case keychain(OSStatus), unreadable }

    private static let service = "com.inly.hub.admin.sync.cloud"
    private static let account = "cloud-key.v1"

    static func load() -> Result<SymmetricKey, Failure> {
        switch read() {
        case .success(let d): return .success(SymmetricKey(data: d))
        case .failure(.keychain(errSecItemNotFound)):
            let fresh = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            let st = add(fresh)
            if st == errSecSuccess || st == errSecDuplicateItem {
                // Re-read so a key another device synced in at the same moment wins over ours.
                if case .success(let d) = read() { return .success(SymmetricKey(data: d)) }
            }
            return .failure(.keychain(st))
        case .failure(let f): return .failure(f)
        }
    }

    private static func read() -> Result<Data, Failure> {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        let st = SecItemCopyMatching(q as CFDictionary, &out)
        guard st == errSecSuccess else { return .failure(.keychain(st)) }
        guard let d = out as? Data, d.count == 32 else { return .failure(.unreadable) }
        return .success(d)
    }

    private static func add(_ data: Data) -> OSStatus {
        // Add only. Never delete-then-add: that would destroy a key another device is still using.
        let a: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: data,
                                kSecAttrSynchronizable as String: true,
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        return SecItemAdd(a as CFDictionary, nil)
    }
}
