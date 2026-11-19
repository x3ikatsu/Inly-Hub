// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Vault key resolution and the sealed-store cipher, kept free of app types so TESTING/unit can compile and test
// them on their own (TESTING/unit/run-vault-tests.sh). CryptoKit only. No network.

import CryptoKit
import Foundation

/// Why the vault key couldn't be used. Never answered by making a new key.
nonisolated enum InlyVaultKeyError: Error, Equatable, Sendable {
    /// The Keychain answered something other than "found" or "not found" (for example the iPhone is still locked
    /// after a restart). The existing key is still there; try again later.
    case unavailable(Int32)
    /// No key existed, a new one was made, but the Keychain wouldn't keep it. Nothing is sealed with it.
    case writeFailed(Int32)
    /// The system random generator failed.
    case randomFailed
}

/// Keychain access the key resolver needs. Real calls in the app; a fake in the unit test.
nonisolated protocol InlyKeyStoreBackend {
    func read(account: String) -> (status: Int32, data: Data?)
    func add(_ data: Data, account: String) -> Int32
}

/// Finds the vault key, or makes the first one. Before 18 Nov 2026, `hmacKey()` treated *any* failed read as
/// "no key": it made a new key, deleted the stored one and wrote the new one, and if that write failed too it
/// used a different throwaway key every launch, so every sealed file failed its check and was quarantined.
/// Now a new key is made only when the Keychain says the item doesn't exist, it is added without deleting
/// anything, and it is used only after it reads back from the Keychain.
nonisolated enum InlyVaultKeyResolver {
    static let errSuccess: Int32 = 0              // errSecSuccess
    static let errNotFound: Int32 = -25300        // errSecItemNotFound
    static let errDuplicate: Int32 = -25299       // errSecDuplicateItem

    static func resolve(account: String, backend: InlyKeyStoreBackend,
                        random: () -> Data?) -> Result<Data, InlyVaultKeyError> {
        let first = backend.read(account: account)
        if first.status == errSuccess {
            if let d = first.data, d.count >= 32 { return .success(d) }
            // A stored item that is too short is kept as it is (never overwritten) and reported.
            return .failure(.unavailable(first.status))
        }
        guard first.status == errNotFound else { return .failure(.unavailable(first.status)) }
        guard let fresh = random(), fresh.count >= 32 else { return .failure(.randomFailed) }
        let added = backend.add(fresh, account: account)
        guard added == errSuccess || added == errDuplicate else { return .failure(.writeFailed(added)) }
        // Use whatever the Keychain actually holds (another thread may have added first).
        let again = backend.read(account: account)
        if again.status == errSuccess, let d = again.data, d.count >= 32 { return .success(d) }
        return .failure(.writeFailed(again.status))
    }
}

/// AES-GCM-256 for InlySealedStore. The key is HKDF-SHA256 of the vault key; the file's name is bound in as
/// associated data, so one sealed file can't be swapped for another. Encrypts and authenticates in one step.
nonisolated enum InlySealedCrypto {
    static func encKey(_ vaultKey: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: vaultKey),
                               info: Data("inly.sealed.aesgcm.v2".utf8), outputByteCount: 32)
    }

    static func aad(_ name: String) -> Data { Data("inly.sealed.\(name).v2".utf8) }

    static func encrypt(_ data: Data, name: String, vaultKey: Data) -> Data? {
        try? AES.GCM.seal(data, using: encKey(vaultKey), authenticating: aad(name)).combined
    }

    static func decrypt(_ box: Data, name: String, vaultKey: Data) -> Data? {
        guard let sealed = try? AES.GCM.SealedBox(combined: box) else { return nil }
        return try? AES.GCM.open(sealed, using: encKey(vaultKey), authenticating: aad(name))
    }
}
