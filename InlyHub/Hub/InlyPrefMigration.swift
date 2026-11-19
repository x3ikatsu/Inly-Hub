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

        let named = plan(vault: [:], defaults: ["inly.profileName": "Ry"], writeOK: true)
        check("migrate-name", named.vault["inly.profileName"] == "Ry" && named.defaults["inly.profileName"] == nil)

        let failedWrite = plan(vault: [:], defaults: ["inly.profileName": "Ry"], writeOK: false)
        check("migrate-name-keeps-defaults-on-failure", failedWrite.vault["inly.profileName"] == nil && failedWrite.defaults["inly.profileName"] == "Ry")

        let keep = plan(vault: ["inly.profileName": "Ry"], defaults: ["inly.profileName": "Other"], writeOK: true)
        check("migrate-vault-wins", keep.vault["inly.profileName"] == "Ry" && keep.defaults["inly.profileName"] == nil)

        let emptyVaultEmptyUD = plan(vault: [:], defaults: [:], writeOK: true)
        check("migrate-empty", emptyVaultEmptyUD.vault.isEmpty && emptyVaultEmptyUD.defaults.isEmpty)

        let bioPoems = plan(
            vault: [:],
            defaults: ["inly.profileBio": "Founder", "inly.recentPoems": "one\u{1e}two"],
            writeOK: true
        )
        check("migrate-bio-poems", bioPoems.vault["inly.profileBio"] == "Founder" && bioPoems.vault["inly.recentPoems"] != nil && bioPoems.defaults.isEmpty)

        return (passed, failed, lines)
    }
}
