// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Keychain (ThisDeviceOnly) and file-protection helpers, and the encrypted sealed store. No network.

import CryptoKit
import Foundation
#if canImport(Security)
import Security
#endif
#if canImport(UIKit)
import UIKit
#endif

/// The only in-memory copy of the vault key. `wipe` zeroes this buffer, not a copy.
nonisolated final class InlyKeyBuffer: @unchecked Sendable {
    private var bytes: [UInt8]
    init(_ data: Data) { bytes = [UInt8](data) }
    func copy() -> Data { Data(bytes) }
    func wipe() { _ = InlyKeyWipe.wipe(&bytes) }
}

enum InlyVault {
    nonisolated private static let hmacAccount = "inly.hmac.v1"
    private static let appleAccount = "inly.appleUserID"
    nonisolated static var service: String {
        #if DEBUG && targetEnvironment(simulator)
        // UI tests: `-inlyProfileStore test` uses a separate, throwaway Keychain service.
        if UserDefaults.standard.string(forKey: InlySettingsKey.profileStore.rawValue) == "test" { return "com.inly.hub.vault.uitest" }
        #endif
        return "com.inly.hub.vault"
    }

    nonisolated struct KeychainBackend: InlyKeyStoreBackend {
        var service: String
        func read(account: String) -> (status: Int32, data: Data?) {
            #if canImport(Security)
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]
            var out: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &out)
            return (status, status == errSecSuccess ? out as? Data : nil)
            #else
            return (-4, nil)
            #endif
        }

        func add(_ data: Data, account: String) -> Int32 {
            #if canImport(Security)
            let attrs: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ]
            return SecItemAdd(attrs as CFDictionary, nil)
            #else
            return -4
            #endif
        }
    }

    nonisolated private static let keyLock = NSLock()
    nonisolated(unsafe) private static var cachedKey: InlyKeyBuffer?
    /// The last reason the key couldn't be used, for Admin diagnostics. Cleared once the key loads.
    nonisolated(unsafe) private(set) static var lastKeyError: InlyVaultKeyError?

    /// Drops the in-memory copy of the vault key. The Keychain copy stays. The cached buffer itself is zeroed.
    nonisolated static func dropCachedKey() {
        keyLock.lock()
        cachedKey?.wipe()
        cachedKey = nil
        keyLock.unlock()
    }

    /// The vault key, or why it can't be used right now. Each call after a failure tries the Keychain again.
    nonisolated static func hmacKey() -> Result<Data, InlyVaultKeyError> {
        keyLock.lock(); defer { keyLock.unlock() }
        if let cachedKey { return .success(cachedKey.copy()) }
        #if !INLY_ADMIN
        if let opened = InlyVaultSeal.openStored(service: service, account: hmacAccount) {
            switch opened {
            case .wrapped(let key):
                cachedKey = InlyKeyBuffer(key)
                lastKeyError = nil
                return .success(key)
            case .failed:
                lastKeyError = .unavailable(-1)
                return .failure(.unavailable(-1))
            case .legacy:
                break
            }
        }
        #endif
        let result = InlyVaultKeyResolver.resolve(account: hmacAccount, backend: KeychainBackend(service: service)) {
            var bytes = [UInt8](repeating: 0, count: 32)
            return SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess ? Data(bytes) : nil
        }
        switch result {
        case .success(let key):
            #if !INLY_ADMIN
            InlyVaultSeal.migrate(key, service: service, account: hmacAccount)
            #endif
            cachedKey = InlyKeyBuffer(key)
            lastKeyError = nil
        case .failure(let error): lastKeyError = error
        }
        return result
    }

    /// Preferences opened with the vault key, so the backup can seal them under the backup key.
    /// Nil when a sealed file is present but cannot be opened. That is not treated as empty.
    /// `.mindMemory` (Zoey's memory) is deliberately not in this list: it never leaves the phone, even sealed.
    static func exportOpenedPrefs() -> [InlyPrefBlob]? {
        let names: [InlySealedStore.Name] = [.lessons, .routerStats, .staySnapshot, .diagnostics, .prefs, .sessions, .sessionHides]
        var blobs: [InlyPrefBlob] = []
        for name in names {
            switch InlySealedStore.readResult(name) {
            case .missing: continue
            case .unavailable: return nil
            case .data(let bytes): blobs.append(InlyPrefBlob(name: name.rawValue, bytes: bytes))
            }
        }
        return blobs
    }

    static func appleUserID() -> String? {
        if let stored = string(for: appleAccount), !stored.isEmpty { return stored }
        return nil
    }

    /// True only when the Keychain holds exactly this value afterwards.
    @discardableResult
    static func setAppleUserID(_ value: String?) -> Bool {
        if let value, !value.isEmpty {
            return set(Data(value.utf8), account: appleAccount) && string(for: appleAccount) == value
        } else {
            delete(account: appleAccount)
            return true
        }
    }

    static func string(for account: String) -> String? {
        guard let data = data(for: account) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func data(for account: String) -> Data? {
        let r = KeychainBackend(service: service).read(account: account)
        return r.status == InlyVaultKeyResolver.errSuccess ? r.data : nil
    }

    /// Update in place, or add if missing. Never deletes first, so a failed write can't lose the old value.
    @discardableResult
    static func set(_ data: Data, account: String) -> Bool {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let st = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if st == errSecSuccess { return true }
        guard st == errSecItemNotFound else { return false }
        return KeychainBackend(service: service).add(data, account: account) == errSecSuccess
        #else
        return false
        #endif
    }

    @discardableResult
    static func delete(account: String) -> Bool {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
        #else
        return false
        #endif
    }

    /// Removes every generic password for one service, including iCloud Keychain items.
    @discardableResult
    static func deleteAll(service name: String) -> Bool {
        #if canImport(Security)
        func once(synchronizable: Bool) -> Bool {
            var query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: name,
            ]
            if synchronizable {
                query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
            }
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        return once(synchronizable: false) && once(synchronizable: true)
        #else
        return false
        #endif
    }
}


enum InlyFileProtection {
    /// Journal, chats and other app files use NSFileProtectionComplete: they are
    /// unavailable while the device is locked. Widgets and Live Activities do not
    /// read the journal or chat store; they only use Live Activity attributes and
    /// the End intent, which do not need this store. No file is left on
    /// CompleteUntilFirstUserAuthentication today. If a future snapshot must be
    /// readable after first unlock (and only then), pass untilFirstAuth: true for
    /// that file alone and document why.
    static func apply(to url: URL, untilFirstAuth: Bool) {
        let level: FileProtectionType = untilFirstAuth ? .completeUntilFirstUserAuthentication : .complete
        try? FileManager.default.setAttributes([.protectionKey: level], ofItemAtPath: url.path)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return }
        if let items = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
            for item in items { apply(to: item, untilFirstAuth: untilFirstAuth) }
        }
    }

    static func excludeFromBackup(_ url: URL) {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var u = url
        try? u.setResourceValues(values)
    }

    static func protectStores() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first
        // Complete protection for journal/chat SwiftData and the rest of the app sandbox.
        for root in [support, docs].compactMap({ $0 }) {
            apply(to: root, untilFirstAuth: false)
            excludeFromBackup(root)
        }
        if let sealed = support?.appendingPathComponent("InlySealed", isDirectory: true) {
            try? fm.createDirectory(at: sealed, withIntermediateDirectories: true)
            apply(to: sealed, untilFirstAuth: false)
            excludeFromBackup(sealed)
        }
        InlyProtectedPrefs.migrateOnce()
    }
}


/// Encrypted snapshots for lessons manifests, router stats, Stay/BBSI state, prefs, sessions and diagnostics.
/// Since 18 Nov 2026 each file is an AES-GCM sealed box (`<name>.sealed`): encrypted *and* authenticated, with
/// the file's name bound in as associated data so files can't be swapped. The key is derived (HKDF-SHA256) from
/// the vault key in the Keychain. Older `<name>.bin` + `<name>.hmac` pairs (integrity only, readable plaintext)
/// are read once, re-written encrypted, checked, and only then removed.
enum InlySealedStore {
    private static var directory: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("InlySealed", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        InlyFileProtection.apply(to: root, untilFirstAuth: false)
        return root
    }

    enum Name: String {
        case lessons, routerStats, staySnapshot, diagnostics, prefs, sessions, sessionHides, wrapped
        /// Zoey's sealed memory (InlyMindMemory/). Never exported, never backed up, never restored from a backup.
        case mindMemory
    }

    /// What a read found. `.unavailable` means the data is there but can't be opened right now (the iPhone is
    /// locked, or the Keychain didn't answer). Callers must not treat it as empty or write over it.
    enum ReadResult: Equatable {
        case data(Data)
        case missing
        case unavailable
    }

    static func encrypt(_ data: Data, name: Name, vaultKey: Data) -> Data? {
        InlySealedCrypto.encrypt(data, name: name.rawValue, vaultKey: vaultKey)
    }

    static func decrypt(_ box: Data, name: Name, vaultKey: Data) -> Data? {
        InlySealedCrypto.decrypt(box, name: name.rawValue, vaultKey: vaultKey)
    }

    /// Write an encrypted blob. Never used for journal entries (those live in SwiftData).
    /// Returns false (and writes nothing) when the key can't be used; the caller keeps its copy and retries.
    @discardableResult
    static func write(_ name: Name, data: Data) -> Bool {
        guard data.count <= InlyHardening.maxJSONBytes else { return false }
        guard case .success(let key) = InlyVault.hmacKey() else {
            reportKeyProblem("write \(name.rawValue)")
            return false
        }
        guard let box = encrypt(data, name: name, vaultKey: key) else { return false }
        let dir = directory
        let url = dir.appendingPathComponent(name.rawValue + ".sealed")
        do { try box.write(to: url, options: [.atomic, .completeFileProtection]) } catch { return false }
        InlyFileProtection.apply(to: url, untilFirstAuth: false)
        // The encrypted copy replaces any older readable pair.
        for ext in ["bin", "hmac"] {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(name.rawValue).\(ext)"))
        }
        return true
    }

    /// Where a sealed file lives, for hardening and tests. Does not read or write it.
    static func fileURL(_ name: Name) -> URL { directory.appendingPathComponent(name.rawValue + ".sealed") }

    /// Data, or nil for missing / unavailable / quarantined. Use `readResult` when the difference matters.
    static func read(_ name: Name) -> Data? {
        if case .data(let d) = readResult(name) { return d }
        return nil
    }

    /// A failed check quarantines the files (moved aside, never deleted). Journal is never touched.
    static func readResult(_ name: Name) -> ReadResult {
        let dir = directory
        let fm = FileManager.default
        let sealedURL = dir.appendingPathComponent(name.rawValue + ".sealed")
        let url = dir.appendingPathComponent(name.rawValue + ".bin")
        let macURL = dir.appendingPathComponent(name.rawValue + ".hmac")
        let hasSealed = fm.fileExists(atPath: sealedURL.path)
        let hasLegacy = fm.fileExists(atPath: url.path) && fm.fileExists(atPath: macURL.path)
        guard hasSealed || hasLegacy else { return .missing }
        guard case .success(let key) = InlyVault.hmacKey() else {
            reportKeyProblem("read \(name.rawValue)")
            return .unavailable   // files stay exactly where they are
        }
        if hasSealed {
            // Exists but can't be read: Data Protection while locked. Not corruption.
            guard let box = try? Data(contentsOf: sealedURL) else { return .unavailable }
            if box.count <= InlyHardening.maxJSONBytes + 64, let plain = decrypt(box, name: name, vaultKey: key) {
                return .data(plain)
            }
            quarantine(name)
            return .missing
        }
        guard let payload = try? Data(contentsOf: url), let mac = try? Data(contentsOf: macURL) else { return .unavailable }
        switch InlyHardening.open(payload: payload, mac: mac, key: key) {
        case .ok(let data):
            migrateLegacy(name, plain: data, key: key)
            return .data(data)
        case .quarantined, .rejected:
            quarantine(name)
            return .missing
        }
    }

    /// One-time move from the readable HMAC pair to the encrypted file. The pair is removed only after the
    /// encrypted file decrypts back to exactly the same bytes; otherwise the pair stays and this runs again later.
    private static func migrateLegacy(_ name: Name, plain: Data, key: Data) {
        guard let box = encrypt(plain, name: name, vaultKey: key) else { return }
        let dir = directory
        let sealedURL = dir.appendingPathComponent(name.rawValue + ".sealed")
        do { try box.write(to: sealedURL, options: [.atomic, .completeFileProtection]) } catch { return }
        guard let back = try? Data(contentsOf: sealedURL), decrypt(back, name: name, vaultKey: key) == plain else {
            try? FileManager.default.removeItem(at: sealedURL)
            return
        }
        InlyFileProtection.apply(to: sealedURL, untilFirstAuth: false)
        for ext in ["bin", "hmac"] {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(name.rawValue).\(ext)"))
        }
    }

    @discardableResult
    static func remove(_ name: Name) -> Bool {
        let dir = directory
        var ok = true
        for ext in ["sealed", "bin", "hmac"] {
            let url = dir.appendingPathComponent("\(name.rawValue).\(ext)")
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                ok = false
            }
            if FileManager.default.fileExists(atPath: url.path) { ok = false }
        }
        return ok
    }

    /// Deletes every sealed file, including quarantined copies. An empty folder is fine.
    @discardableResult
    static func removeAllFiles() -> Bool {
        let dir = directory
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return false }
        var ok = true
        for item in items {
            do { try fm.removeItem(at: item) } catch { ok = false }
        }
        let left = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [dir]
        return ok && left.isEmpty
    }

    /// True when a sealed file or a quarantined copy of it is still in the folder.
    static func stillHas(_ name: Name) -> Bool {
        let dir = directory
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return true }
        return items.contains { $0.lastPathComponent.contains(name.rawValue) }
    }

    static func quarantine(_ name: Name) {
        let dir = directory
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let box = dir.appendingPathComponent("quarantine-\(name.rawValue)-\(stamp)", isDirectory: true)
        try? FileManager.default.createDirectory(at: box, withIntermediateDirectories: true)
        for ext in ["sealed", "bin", "hmac"] {
            let src = dir.appendingPathComponent("\(name.rawValue).\(ext)")
            guard FileManager.default.fileExists(atPath: src.path) else { continue }
            let dest = box.appendingPathComponent(src.lastPathComponent)
            try? FileManager.default.moveItem(at: src, to: dest)
        }
        InlyFileProtection.apply(to: box, untilFirstAuth: false)
        Task { @MainActor in
            BugWatchRuntime.shared.capture(kind: .corruptCache, detail: "sealed check failed \(name.rawValue); quarantined and rebuilt", mitigate: true)
        }
    }

    private static var reportedKeyProblem = false
    private static func reportKeyProblem(_ what: String) {
        guard !reportedKeyProblem else { return }
        reportedKeyProblem = true
        let why = InlyVault.lastKeyError.map { "\($0)" } ?? "unknown"
        Task { @MainActor in
            BugWatchRuntime.shared.capture(kind: .failedSave, detail: "vault key unavailable (\(why)) on \(what); data kept, will retry", mitigate: false)
        }
    }
}


#if !INLY_ADMIN
nonisolated enum InlyVaultSeal {
    enum Opened { case legacy, wrapped(Data), failed }

    static func openStored(service: String, account: String) -> Opened? {
        guard let stored = read(service: service, account: account) else { return nil }
        if stored.starts(with: InlyVaultMigration.wrappedMagic) {
            if let key = InlySecureEnclaveStore.unwrap(Data(stored.dropFirst(InlyVaultMigration.wrappedMagic.count))), key.count == 32 {
                return .wrapped(key)
            }
            return .failed
        }
        return .legacy
    }

    static func migrate(_ key: Data, service: String, account: String) {
        guard key.count == 32, let wrapped = InlySecureEnclaveStore.wrap(key) else { return }
        guard InlySecureEnclaveStore.unwrap(wrapped) == key else { return }
        replace(InlyVaultMigration.wrappedMagic + wrapped, service: service, account: account)
    }

    private static func read(service: String, account: String) -> Data? {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
        #else
        return nil
        #endif
    }

    private static func replace(_ data: Data, service: String, account: String) {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attrs: [String: Any] = [kSecValueData as String: data]
        if SecItemUpdate(query as CFDictionary, attrs as CFDictionary) != errSecSuccess {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
        #endif
    }
}
#endif
