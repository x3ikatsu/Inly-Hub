// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Name, bio, poems, Bloodbook state and the weekly check-in records live in the Keychain / encrypted sealed store
// (AES-GCM, see InlySealedStore) after a one-time lossless migration out of UserDefaults (which goes into backups).
// A UserDefaults value is removed only after the encrypted copy reads back identical.

import Foundation

enum InlyProtectedPrefs {
    static let nameKey = InlySettingsKey.profileName.rawValue
    static let bioKey = InlySettingsKey.profileBio.rawValue
    static let poemsKey = InlySettingsKey.recentPoems.rawValue
    static let bbRsiKey = InlySettingsKey.bbRsi.rawValue
    static let bbSeasonsKey = InlySettingsKey.bbSeasons.rawValue
    static let bbKindsKey = InlySettingsKey.bbKinds.rawValue
    static let bbHandKey = InlySettingsKey.handBb.rawValue
    /// Weekly Bloodbook check-in (plan item 8). Same key names as WeeklyCheckInStore.
    static let weeklyRecordsKey = InlySettingsKey.weeklyBloodbookCheckInRecordsV1.rawValue
    static let weeklyUnlocksKey = InlySettingsKey.weeklyBloodbookCheckInUnlocksV1.rawValue
    static let weeklyFreeKey = InlySettingsKey.weeklyBloodbookCheckInFreeV1.rawValue
    /// Stored as JSON [Int] here; UserDefaults held a plist array.
    static let weeklyDarkHoursKey = InlySettingsKey.weeklyBloodbookCheckInDarkHoursV1.rawValue

    private static let nameAccount = "inly.profileName"
    private static let bioAccount = "inly.profileBio"
    #if INLY_ADMIN
    private static let lock = NSLock()
    private static var cache: [String: Data] = [:]
    private static var loaded = false
    private static var migrated = false
    private static func beginWrite() { lock.lock() }
    private static func endWrite() { lock.unlock() }
    #else
    // Public (GB-27): `lock` guards the in-memory bag and is never held during disk I/O by the background
    // writer. `writeLock` serialises every sealed-file write (main-thread and background) and is always taken
    // before `lock`, so the write that lands last always carries the newest bag: no lost or reordered writes.
    nonisolated private static let lock = NSLock()
    nonisolated private static let writeLock = NSLock()
    nonisolated(unsafe) private static var cache: [String: Data] = [:]
    nonisolated(unsafe) private static var loaded = false
    nonisolated(unsafe) private static var migrated = false
    /// Bumped on every deferred change; `writtenGen` is the newest generation known to be on disk.
    nonisolated(unsafe) private static var dirtyGen = 0
    nonisolated(unsafe) private static var writtenGen = 0
    /// Keys whose UserDefaults copy can go once a write carrying them succeeds.
    nonisolated(unsafe) private static var pendingDefaultsRemovals = Set<String>()
    nonisolated private static let writeQueue = DispatchQueue(label: "com.inly.hub.protectedPrefs.write", qos: .utility)
    private static func beginWrite() { writeLock.lock(); lock.lock() }
    private static func endWrite() { lock.unlock(); writeLock.unlock() }
    #endif

    /// True once the encrypted store has been read this launch. While false (the iPhone is locked or the Keychain
    /// didn't answer), nothing is written over the stored copy.
    static var isAvailable: Bool {
        migrateOnce()
        lock.lock(); defer { lock.unlock() }
        return loaded
    }

    static func migrateOnce() {
        #if !INLY_ADMIN
        // Fast path that never waits on a background write.
        lock.lock(); let done = migrated; lock.unlock()
        if done { return }
        #endif
        beginWrite()
        defer { endWrite() }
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
        beginWrite(); defer { endWrite() }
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
        beginWrite(); defer { endWrite() }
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

    #if !INLY_ADMIN
    /// Public (GB-27): like `setData`, but the encrypted write happens on a background queue so the main thread
    /// never waits on encryption or file protection (WeeklyCheckInStore.noteUnlock ran this during the first
    /// SwiftUI commit at launch). Readers see the new value at once through the in-memory bag. Writes stay in
    /// order: each background write snapshots the newest bag under `writeLock`. A failed write leaves the change
    /// marked dirty; the next write of any key, or `flush()` when the app leaves the foreground, carries it.
    @discardableResult
    static func setDataDeferred(_ value: Data?, forKey key: String) -> Bool {
        migrateOnce()
        lock.lock()
        guard loaded else { lock.unlock(); return false }
        if let value, !value.isEmpty {
            cache[key] = value
        } else {
            cache.removeValue(forKey: key)
        }
        dirtyGen += 1
        pendingDefaultsRemovals.insert(key)
        lock.unlock()
        InlyPrefsLifecycle.installOnce()
        writeQueue.async { _ = flushPending() }
        return true
    }

    /// Writes any deferred change now, on the caller's thread. Returns false only if a write was needed and failed.
    @discardableResult
    static func flush() -> Bool { flushPending() }

    nonisolated private static func flushPending() -> Bool {
        writeLock.lock(); defer { writeLock.unlock() }
        lock.lock()
        let gen = dirtyGen
        guard loaded, gen != writtenGen, let data = try? JSONEncoder().encode(cache) else {
            lock.unlock()
            return true
        }
        let keys = pendingDefaultsRemovals
        lock.unlock()
        let ok = InlySealedBackgroundWriter.writePrefs(data)
        guard ok else { return false }
        lock.lock()
        writtenGen = max(writtenGen, gen)
        pendingDefaultsRemovals.subtract(keys)
        lock.unlock()
        for k in keys { UserDefaults.standard.removeObject(forKey: k) }
        return true
    }
    #endif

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

    /// Name, bio, weekly check-ins, music consent, and the rest of the sealed bag.
    /// Returns false when the name or bio is still readable afterwards.
    @discardableResult
    static func discardAll() -> Bool {
        beginWrite()
        loadLocked()
        cache.removeAll()
        #if !INLY_ADMIN
        writtenGen = dirtyGen
        pendingDefaultsRemovals.removeAll()
        #endif
        if loaded { _ = persistLocked() }
        let empty = cache.isEmpty
        endWrite()
        let nameGone = InlyVault.delete(account: nameAccount)
        let bioGone = InlyVault.delete(account: bioAccount)
        let defaults = UserDefaults.standard
        for key in [nameKey, bioKey, poemsKey, bbRsiKey, bbSeasonsKey, bbKindsKey, bbHandKey,
                    weeklyRecordsKey, weeklyUnlocksKey, weeklyFreeKey, weeklyDarkHoursKey,
                    "inly.weeklyCheckIn.mood.v1", "inly-music-consent", "inly-music-offered-day"] {
            defaults.removeObject(forKey: key)
        }
        let nameLeft = !(InlyVault.string(for: nameAccount) ?? "").isEmpty || !(defaults.string(forKey: nameKey) ?? "").isEmpty
        let bioLeft = !(InlyVault.string(for: bioAccount) ?? "").isEmpty || !(defaults.string(forKey: bioKey) ?? "").isEmpty
        return nameGone && bioGone && !nameLeft && !bioLeft && empty
    }

    static func clearSessionPreferences() {
        migrateOnce()
        beginWrite(); defer { endWrite() }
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
        #if INLY_ADMIN
        return InlySealedStore.write(.prefs, data: data)
        #else
        let ok = InlySealedStore.write(.prefs, data: data)
        if ok {
            // This write carried the whole bag, deferred changes included.
            writtenGen = dirtyGen
            let keys = pendingDefaultsRemovals
            pendingDefaultsRemovals.removeAll()
            for k in keys { UserDefaults.standard.removeObject(forKey: k) }
        }
        return ok
        #endif
    }

    private static func sealedBagLocked() -> [String: Data] {
        guard let data = InlySealedStore.read(.prefs),
              let bag = try? JSONDecoder().decode([String: Data].self, from: data)
        else { return [:] }
        return bag
    }
}
