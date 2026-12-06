// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Lossless plan for moving name, bio, poems and Bloodbook state out of UserDefaults.

import Foundation

enum InlyPrefMigration: Sendable {
    /// Vault wins if it already has a non-empty value. Otherwise the UserDefaults value is copied.
    /// UserDefaults is only dropped when `writeOK` is true and the vault readback matches.
    /// A failed write leaves UserDefaults untouched so a saved name is never lost.
    static func plan(
        vault: [String: String],
        defaults: [String: String],
        writeOK: Bool
    ) -> (vault: [String: String], defaults: [String: String], wrote: [String]) {
        var nextVault = vault
        var nextDefaults = defaults
        var wrote: [String] = []
        let keys = Set(vault.keys).union(defaults.keys)
        for key in keys.sorted() {
            let existing = vault[key].flatMap { $0.isEmpty ? nil : $0 }
            let incoming = defaults[key].flatMap { $0.isEmpty ? nil : $0 }
            if existing != nil {
                if writeOK, nextDefaults[key] != nil {
                    nextDefaults.removeValue(forKey: key)
                }
                continue
            }
            if let incoming {
                if writeOK {
                    nextVault[key] = incoming
                    nextDefaults.removeValue(forKey: key)
                    wrote.append(key)
                }
                // write failed: leave defaults as they are
            }
        }
        return (nextVault, nextDefaults, wrote)
    }

    static func evals() -> (passed: Int, failed: Int, lines: [String]) {
        var passed = 0
        var failed = 0
        var lines: [String] = []
        func check(_ id: String, _ ok: Bool, _ reason: String = "") {
            if ok { passed += 1; lines.append("PASS  \(id)  prefs") }
            else { failed += 1; lines.append("FAIL  \(id)  prefs  \(reason)") }
        }

        let named = plan(vault: [:], defaults: [InlySettingsKey.profileName.rawValue: "Ry"], writeOK: true)
        check("migrate-name", named.vault[InlySettingsKey.profileName.rawValue] == "Ry" && named.defaults[InlySettingsKey.profileName.rawValue] == nil)

        let failedWrite = plan(vault: [:], defaults: [InlySettingsKey.profileName.rawValue: "Ry"], writeOK: false)
        check("migrate-name-keeps-defaults-on-failure", failedWrite.vault[InlySettingsKey.profileName.rawValue] == nil && failedWrite.defaults[InlySettingsKey.profileName.rawValue] == "Ry")

        let keep = plan(vault: [InlySettingsKey.profileName.rawValue: "Ry"], defaults: [InlySettingsKey.profileName.rawValue: "Other"], writeOK: true)
        check("migrate-vault-wins", keep.vault[InlySettingsKey.profileName.rawValue] == "Ry" && keep.defaults[InlySettingsKey.profileName.rawValue] == nil)

        let emptyVaultEmptyUD = plan(vault: [:], defaults: [:], writeOK: true)
        check("migrate-empty", emptyVaultEmptyUD.vault.isEmpty && emptyVaultEmptyUD.defaults.isEmpty)

        let bioPoems = plan(
            vault: [:],
            defaults: [InlySettingsKey.profileBio.rawValue: "Founder", InlySettingsKey.recentPoems.rawValue: "one\u{1e}two"],
            writeOK: true
        )
        check("migrate-bio-poems", bioPoems.vault[InlySettingsKey.profileBio.rawValue] == "Founder" && bioPoems.vault[InlySettingsKey.recentPoems.rawValue] != nil && bioPoems.defaults.isEmpty)

        return (passed, failed, lines)
    }
}
