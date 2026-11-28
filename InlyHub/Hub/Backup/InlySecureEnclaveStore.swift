// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Secure Enclave wrapper for the public vault key. The Simulator has no Secure Enclave, so this returns nil
// and the existing Keychain key is left unchanged. No extra biometric prompt; the app lock already ran.

import CryptoKit
import Foundation
#if canImport(Security)
import Security
#endif

nonisolated enum InlySecureEnclaveStore {
    private static let service = "com.inly.hub.vault"
    private static let tokenAccount = "inly.hmac.se.v1"

    static func wrap(_ secret: Data) -> Data? {
        #if targetEnvironment(simulator)
        return nil
        #else
        guard let privateKey = loadOrCreate(),
              let wrapped = InlyKeyWrap.wrap(secret: secret, to: privateKey.publicKey),
              let encoded = try? JSONEncoder().encode(wrapped) else { return nil }
        return encoded
        #endif
    }

    static func unwrap(_ encoded: Data) -> Data? {
        #if targetEnvironment(simulator)
        return nil
        #else
        guard let privateKey = loadOrCreate(),
              let wrapped = try? JSONDecoder().decode(InlyWrappedKey.self, from: encoded),
              let ephemeral = try? P256.KeyAgreement.PublicKey(x963Representation: wrapped.ephemeralPublic),
              let shared = try? privateKey.sharedSecretFromKeyAgreement(with: ephemeral) else { return nil }
        let kek = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("inly.hub.vault.wrap.salt.v1".utf8), sharedInfo: Data("inly.hub.vault.wrap.v1".utf8), outputByteCount: 32)
        guard let box = try? AES.GCM.SealedBox(combined: wrapped.ciphertext) else { return nil }
        return try? AES.GCM.open(box, using: kek)
        #endif
    }

    #if !targetEnvironment(simulator)
    private static func loadOrCreate() -> SecureEnclave.P256.KeyAgreement.PrivateKey? {
        if let token = readToken(), let key = try? SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: token) {
            return key
        }
        guard let created = try? SecureEnclave.P256.KeyAgreement.PrivateKey() else { return nil }
        saveToken(created.dataRepresentation)
        return created
    }

    private static func readToken() -> Data? {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: tokenAccount,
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

    private static func saveToken(_ data: Data) {
        #if canImport(Security)
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: tokenAccount
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
        #endif
    }
    #endif
}
