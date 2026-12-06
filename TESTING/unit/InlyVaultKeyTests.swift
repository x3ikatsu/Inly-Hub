// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for InlyVaultKeyResolver (plan gap d) and InlySealedCrypto (plan gap b). Run: TESTING/unit/run-vault-tests.sh
// Fake Keychain only; nothing touches the real Keychain or the network.

import Foundation

nonisolated final class FakeKeychain: InlyKeyStoreBackend {
    var items: [String: Data] = [:]
    var readStatus: Int32? = nil     // forced status for read (nil = normal behaviour)
    var addStatus: Int32? = nil      // forced status for add
    var reads = 0, adds = 0
    func read(account: String) -> (status: Int32, data: Data?) {
        reads += 1
        if let readStatus { return (readStatus, nil) }
        if let d = items[account] { return (0, d) }
        return (InlyVaultKeyResolver.errNotFound, nil)
    }
    func add(_ data: Data, account: String) -> Int32 {
        adds += 1
        if let addStatus { return addStatus }
        if items[account] != nil { return InlyVaultKeyResolver.errDuplicate }
        items[account] = data
        return 0
    }
}

/// The pre-18-Nov behaviour, reproduced to verify the bug: any failed read made a new key; a failed write still
/// returned it.
nonisolated func legacyHmacKey(_ kc: FakeKeychain, account: String) -> Data {
    let r = kc.read(account: account)
    if r.status == 0, let d = r.data, d.count >= 32 { return d }
    let key = Data((0..<32).map { _ in UInt8.random(in: 0...255) })
    kc.items.removeValue(forKey: account)          // old set() deleted first
    _ = kc.add(key, account: account)
    return key
}

nonisolated func rnd() -> Data? { Data((0..<32).map { _ in UInt8.random(in: 0...255) }) }

@main
nonisolated struct VaultTests {
    nonisolated(unsafe) static var passed = 0
    nonisolated(unsafe) static var failed = 0
    static func check(_ name: String, _ ok: Bool) {
        if ok { passed += 1; print("PASS  \(name)") } else { failed += 1; print("FAIL  \(name)") }
    }

    static func main() {
        let acct = "inly.hmac.v1"
        let locked: Int32 = -25308   // errSecInteractionNotAllowed (device locked)
        let noEnt: Int32 = -34018    // errSecMissingEntitlement

        // Bug verification: read + write both failing gave a different key every launch.
        do {
            let kc = FakeKeychain(); kc.readStatus = locked; kc.addStatus = noEnt
            let a = legacyHmacKey(kc, account: acct), b = legacyHmacKey(kc, account: acct)
            check("bug-verified: old code used a different key each launch", a != b)
            let kc2 = FakeKeychain(); let real = rnd()!; kc2.items[acct] = real; kc2.readStatus = locked
            _ = legacyHmacKey(kc2, account: acct)
            check("bug-verified: old code destroyed the stored key on a locked read", kc2.items[acct] != real)
        }
        // Fixed behaviour.
        do {
            let kc = FakeKeychain(); let real = rnd()!; kc.items[acct] = real
            check("existing key is returned", InlyVaultKeyResolver.resolve(account: acct, backend: kc, random: rnd) == .success(real))
            check("existing key: nothing added", kc.adds == 0)
        }
        do {
            let kc = FakeKeychain(); let real = rnd()!; kc.items[acct] = real; kc.readStatus = locked
            let r = InlyVaultKeyResolver.resolve(account: acct, backend: kc, random: rnd)
            check("locked read -> unavailable, no new key", r == .failure(.unavailable(locked)) && kc.adds == 0)
            check("locked read leaves the stored key untouched", kc.items[acct] == real)
            kc.readStatus = nil
            check("retry after unlock returns the same key", InlyVaultKeyResolver.resolve(account: acct, backend: kc, random: rnd) == .success(real))
        }
        do {
            let kc = FakeKeychain(); kc.addStatus = noEnt
            let a = InlyVaultKeyResolver.resolve(account: acct, backend: kc, random: rnd)
            let b = InlyVaultKeyResolver.resolve(account: acct, backend: kc, random: rnd)
            check("failed write -> writeFailed, never an unsaved key", a == .failure(.writeFailed(noEnt)) && b == a)
        }
        do {
            let kc = FakeKeychain(); kc.readStatus = locked; kc.addStatus = noEnt
            let a = InlyVaultKeyResolver.resolve(account: acct, backend: kc, random: rnd)
            check("failed read + failed write -> error, no key, nothing written", a == .failure(.unavailable(locked)) && kc.adds == 0)
        }
        do {
            let kc = FakeKeychain()
            guard case .success(let k1) = InlyVaultKeyResolver.resolve(account: acct, backend: kc, random: rnd) else { return check("first key created", false) }
            check("first key created and stored", kc.items[acct] == k1 && k1.count == 32)
            check("next launch reuses it", InlyVaultKeyResolver.resolve(account: acct, backend: kc, random: rnd) == .success(k1))
        }
        do {
            // Race: another thread added between our read and add. We must use theirs.
            final class Racy: InlyKeyStoreBackend {
                let other = Data(repeating: 7, count: 32); var n = 0
                func read(account: String) -> (status: Int32, data: Data?) { n += 1; return n == 1 ? (InlyVaultKeyResolver.errNotFound, nil) : (0, other) }
                func add(_ data: Data, account: String) -> Int32 { InlyVaultKeyResolver.errDuplicate }
            }
            let b = Racy()
            check("duplicate on add -> uses the stored key", InlyVaultKeyResolver.resolve(account: acct, backend: b, random: rnd) == .success(b.other))
        }
        do {
            let kc = FakeKeychain(); kc.items[acct] = Data(repeating: 1, count: 8)
            let r = InlyVaultKeyResolver.resolve(account: acct, backend: kc, random: rnd)
            check("short stored key is reported, not overwritten", r == .failure(.unavailable(0)) && kc.items[acct]?.count == 8)
        }
        do {
            let kc = FakeKeychain()
            check("random failure -> randomFailed", InlyVaultKeyResolver.resolve(account: acct, backend: kc, random: { nil }) == .failure(.randomFailed) && kc.adds == 0)
        }
        // Sealed store cipher.
        do {
            let key = rnd()!, other = rnd()!
            let plain = Data("{\"note\":\"private check-in note\"}".utf8)
            let box = InlySealedCrypto.encrypt(plain, name: "prefs", vaultKey: key)!
            check("aes-gcm roundtrip", InlySealedCrypto.decrypt(box, name: "prefs", vaultKey: key) == plain)
            check("ciphertext doesn't contain the plaintext", box.range(of: Data("private".utf8)) == nil)
            var flipped = box; flipped[flipped.count / 2] ^= 0x01
            check("tampered box rejected", InlySealedCrypto.decrypt(flipped, name: "prefs", vaultKey: key) == nil)
            check("wrong file name rejected (no swapping files)", InlySealedCrypto.decrypt(box, name: "sessions", vaultKey: key) == nil)
            check("wrong key rejected", InlySealedCrypto.decrypt(box, name: "prefs", vaultKey: other) == nil)
            check("two seals differ (fresh nonce)", InlySealedCrypto.encrypt(plain, name: "prefs", vaultKey: key) != box)
        }
        print("passed \(passed) failed \(failed)")
        exit(failed == 0 ? 0 : 1)
    }
}
