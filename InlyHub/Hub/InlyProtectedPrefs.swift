// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Name, bio, poems, Bloodbook state and the weekly check-in records live in the Keychain / encrypted sealed store
// (AES-GCM, see InlySealedStore) after a one-time lossless migration out of UserDefaults (which goes into backups).
// A UserDefaults value is removed only after the encrypted copy reads back identical.

import Foundation

enum InlyProtectedPrefs {
    static let nameKey = "inly.profileName"
    static let bioKey = "inly.profileBio"
    static let poemsKey = "inly.recentPoems"
    static let bbRsiKey = "inly-bb-rsi"
    static let bbSeasonsKey = "inly-bb-seasons"
    static let bbKindsKey = "inly-bb-kinds"
    static let bbHandKey = "inly-hand-bb"
    /// Weekly Bloodbook check-in (plan item 8). Same key names as WeeklyCheckInStore.
    static let weeklyRecordsKey = "inly.weeklyBloodbookCheckIn.records.v1"
    static let weeklyUnlocksKey = "inly.weeklyBloodbookCheckIn.unlocks.v1"
    static let weeklyFreeKey = "inly.weeklyBloodbookCheckIn.free.v1"
    /// Stored as JSON [Int] here; UserDefaults held a plist array.
    static let weeklyDarkHoursKey = "inly.weeklyBloodbookCheckIn.darkHours.v1"

    private static let nameAccount = "inly.profileName"
    private static let bioAccount = "inly.profileBio"
    private static let lock = NSLock()
    private static var cache: [String: Data] = [:]
    private static var loaded = false
    private static var migrated = false

    /// True once the encrypted store has been read this launch. While false (the iPhone is locked or the Keychain
    /// didn't answer), nothing is written over the stored copy.
    static var isAvailable: Bool {
        migrateOnce()
        lock.lock(); defer { lock.unlock() }
        return loaded
    }

    static func migrateOnce() {
        lock.lock()
        defer { lock.unlock() }
        if migrated { return }
        loadLocked()
        // Couldn't open the store: leave every UserDefaults value where it is and try again on the next call.
        guard loaded else { return }
        // Name and bio go to Keychain. Everything else stays in the sealed bag.
        migrateStringLocked(udKey: nameKey, intoKeychain: nameAccount)
        migrateStringLocked(udKey: bioKey, intoKeychain: bioAccount)
        for key in [poemsKey, bbRsiKey, bbSeasonsKey, bbKindsKey, bbHandKey,
                    weeklyRecordsKey, weeklyUnlocksKey, weeklyFreeKey] {
            migrateDataLocked(key)
        }
        migrateIntArrayLocked(weeklyDarkHoursKey)
        persistLocked()
        migrated = true
    }

    static func string(forKey key: String) -> String? {
        migrateOnce()
        lock.lock(); defer { lock.unlock() }
        if key == nameKey { return InlyVault.string(for: nameAccount) }
        if key == bioKey { return InlyVault.string(for: bioAccount) }
        guard let data = cache[key] else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func setString(_ value: String?, forKey key: String) {
        migrateOnce()
        lock.lock(); defer { lock.unlock() }
        let clean = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        if key == nameKey || key == bioKey {
            let account = key == nameKey ? nameAccount : bioAccount
            if let clean, !clean.isEmpty {
                _ = InlyVault.set(Data(clean.utf8), account: account)
            } else {
                InlyVault.delete(account: account)
            }
            UserDefaults.standard.removeObject(forKey: key)
            return
        }
        guard loaded else { return }
        let before = cache[key]
        if let clean, !clean.isEmpty, let data = clean.data(using: .utf8) {
            cache[key] = data
        } else {
            cache.removeValue(forKey: key)
        }
        guard persistLocked() else { cache[key] = before; return }
        UserDefaults.standard.removeObject(forKey: key)
    }

    static func data(forKey key: String) -> Data? {
        migrateOnce()
        lock.lock(); defer { lock.unlock() }
        return cache[key]
    }

    /// Returns false when the encrypted store can't be opened or written right now. The caller keeps its own
    /// copy and tries again; nothing is lost and nothing is written to UserDefaults.
    @discardableResult
    static func setData(_ value: Data?, forKey key: String) -> Bool {
        migrateOnce()
        lock.lock(); defer { lock.unlock() }
        guard loaded else { return false }
        let before = cache[key]
        if let value, !value.isEmpty {
            cache[key] = value
        } else {
            cache.removeValue(forKey: key)
        }
        guard persistLocked() else {
            cache[key] = before
            return false
        }
        UserDefaults.standard.removeObject(forKey: key)
        return true
    }

    static func stringArray(forKey key: String) -> [String]? {
        guard let data = data(forKey: key) else { return nil }
        return (try? JSONDecoder().decode([String].self, from: data))
            ?? String(data: data, encoding: .utf8)?.components(separatedBy: "\u{1e}")
    }

    static func setStringArray(_ value: [String]?, forKey key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            setData(data, forKey: key)
        } else {
            setData(nil, forKey: key)
        }
    }

    static func remove(_ key: String) {
        setData(nil, forKey: key)
        if key == nameKey { InlyVault.delete(account: nameAccount) }
        if key == bioKey { InlyVault.delete(account: bioAccount) }
    }

    /// Poems and Bloodbook state only. Never drops the saved name or bio.
    static func clearSessionPreferences() {
        migrateOnce()
        lock.lock(); defer { lock.unlock() }
        guard loaded else { return }
        cache.removeValue(forKey: poemsKey)
        cache.removeValue(forKey: bbRsiKey)
        cache.removeValue(forKey: bbSeasonsKey)
        cache.removeValue(forKey: bbKindsKey)
        cache.removeValue(forKey: bbHandKey)
        persistLocked()
        for key in [poemsKey, bbRsiKey, bbSeasonsKey, bbKindsKey, bbHandKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private static func migrateStringLocked(udKey: String, intoKeychain account: String) {
        let vault = InlyVault.string(for: account) ?? ""
        let incoming = UserDefaults.standard.string(forKey: udKey) ?? ""
        var mapV: [String: String] = [:]
        var mapD: [String: String] = [:]
        if !vault.isEmpty { mapV[udKey] = vault }
        if !incoming.isEmpty { mapD[udKey] = incoming }
        let planned = InlyPrefMigration.plan(vault: mapV, defaults: mapD, writeOK: true)
        if let keep = planned.vault[udKey], !keep.isEmpty {
            let ok = InlyVault.set(Data(keep.utf8), account: account)
            let readback = InlyVault.string(for: account)
            if ok, readback == keep {
                UserDefaults.standard.removeObject(forKey: udKey)
            }
            // If the write failed, leave UserDefaults as it is.
        }
    }

    private static func migrateDataLocked(_ key: String) {
        if cache[key] != nil {
            if UserDefaults.standard.object(forKey: key) != nil {
                UserDefaults.standard.removeObject(forKey: key)
            }
            return
        }
        guard let incoming = UserDefaults.standard.data(forKey: key) ?? UserDefaults.standard.string(forKey: key)?.data(using: .utf8) else { return }
        cache[key] = incoming
        persistLocked()
        if let stored = sealedBagLocked()[key], stored == incoming {
            UserDefaults.standard.removeObject(forKey: key)
        }
        // Failed persist: UserDefaults stays.
    }

    /// Plist [Int] in UserDefaults → JSON [Int] in the encrypted bag. Same keep-until-verified rule.
    private static func migrateIntArrayLocked(_ key: String) {
        guard let raw = UserDefaults.standard.array(forKey: key) else { return }
        if cache[key] != nil { UserDefaults.standard.removeObject(forKey: key); return }
        let ints = raw.compactMap { ($0 as? NSNumber)?.intValue }
        guard let incoming = try? JSONEncoder().encode(ints) else { return }
        cache[key] = incoming
        persistLocked()
        if let stored = sealedBagLocked()[key], stored == incoming {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private static func loadLocked() {
        if loaded { return }
        switch InlySealedStore.readResult(.prefs) {
        case .data(let data):
            if let bag = try? JSONDecoder().decode([String: Data].self, from: data) { cache = bag }
            loaded = true
        case .missing:
            loaded = true
        case .unavailable:
            // Locked or no key yet: don't pretend the bag is empty, or the next write would replace it.
            break
        }
    }

    @discardableResult
    private static func persistLocked() -> Bool {
        guard loaded, let data = try? JSONEncoder().encode(cache) else { return false }
        return InlySealedStore.write(.prefs, data: data)
    }

    private static func sealedBagLocked() -> [String: Data] {
        guard let data = InlySealedStore.read(.prefs),
              let bag = try? JSONDecoder().decode([String: Data].self, from: data)
        else { return [:] }
        return bag
    }
}
