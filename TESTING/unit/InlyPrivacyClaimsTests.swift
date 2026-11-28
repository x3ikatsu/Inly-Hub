// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Logic tests for public backup sealing, Recovery Key wrap, and the 30-day memory window.
import CryptoKit
import Foundation

@main
struct InlyPrivacyClaimsTests {
    static func main() {
        var failed = 0
        func check(_ name: String, _ ok: Bool) {
            if ok { print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") }
        }

        let key = InlyBackupCrypto.randomKey()
        let snap = InlyBackupSnapshot(revision: 3, savedAt: Date(timeIntervalSince1970: 1_700_000_000), journal: ["a note"], chats: [InlyBackupChat(title: "Hello", lines: ["hi"])], memories: [InlyBackupMemory(id: "1", text: "kept", forgottenAt: nil)], sealedPrefs: Data([1, 2, 3]))
        let box = InlyBackupCrypto.seal(snap, key: key)
        check("seal produces a box", box != nil)
        let opened = box.flatMap { InlyBackupCrypto.open($0, key: key) }
        check("open returns the snapshot", opened == snap)
        check("wrong key does not open", InlyBackupCrypto.open(box ?? Data(), key: InlyBackupCrypto.randomKey()) == nil)

        let recovery = InlyBackupCrypto.randomKey()
        let wrap = InlyBackupCrypto.wrapBackupKey(key, recovery: recovery)
        let unwrapped = wrap.flatMap { InlyBackupCrypto.unwrapBackupKey($0, recovery: recovery) }
        let same = unwrapped.map { $0.withUnsafeBytes { Data($0) } } == key.withUnsafeBytes { Data($0) }
        check("recovery wrap round trip", same)
        check("wrong recovery key fails", InlyBackupCrypto.unwrapBackupKey(wrap ?? Data(), recovery: InlyBackupCrypto.randomKey()) == nil)
        let shown = InlyBackupCrypto.displayRecoveryKey(recovery)
        let parsed = InlyBackupCrypto.recoveryKey(from: shown)
        check("recovery words parse", parsed.map { $0.withUnsafeBytes { Data($0) } } == recovery.withUnsafeBytes { Data($0) })

        let secret = Data(repeating: 7, count: 32)
        let pair = P256.KeyAgreement.PrivateKey()
        let wrapped = InlyKeyWrap.wrap(secret: secret, to: pair.publicKey)
        check("key wrap round trip", wrapped.flatMap { InlyKeyWrap.unwrap($0, using: pair) } == secret)

        let legacy = Data(repeating: 9, count: 32)
        let stored = InlyVaultMigration.storedForm(legacyKey: legacy) { data in
            InlyKeyWrap.wrap(secret: data, to: pair.publicKey).flatMap { try? JSONEncoder().encode($0) }
        }
        check("migration stores a wrap", stored.starts(with: InlyVaultMigration.wrappedMagic))
        let back = InlyVaultMigration.open(stored: stored) { encoded in
            guard let wrapped = try? JSONDecoder().decode(InlyWrappedKey.self, from: encoded) else { return nil }
            return InlyKeyWrap.unwrap(wrapped, using: pair)
        }
        check("migration opens the same key", back == legacy)
        check("legacy 32 bytes stay readable", InlyVaultMigration.open(stored: legacy) { _ in nil } == legacy)

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let recent = now.addingTimeInterval(-29 * 24 * 60 * 60)
        let old = now.addingTimeInterval(-31 * 24 * 60 * 60)
        check("29 days is recoverable", InlyForgotten.isRecoverable(forgottenAt: recent, now: now))
        check("31 days is expired", InlyForgotten.isExpired(forgottenAt: old, now: now))
        check("active note is not forgotten", !InlyForgotten.isRecoverable(forgottenAt: nil, now: now))

        if failed == 0 { print("ALL PASS") } else { print("FAILED \(failed)"); exit(1) }
    }
}
