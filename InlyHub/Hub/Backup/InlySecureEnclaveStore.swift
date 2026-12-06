// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Secure Enclave wrapper for the public vault key. The Simulator has no Secure Enclave, so this returns nil
// and the existing Keychain key is left unchanged. No extra biometric prompt; the app lock already ran.
// Unwrap never creates a key. A transient Keychain miss leaves the stored reference alone.

import CryptoKit
import Foundation
#if canImport(Security)
import Security
#endif

nonisolated enum InlySecureEnclaveStore {
    enum Protection: String { case secureEnclave, keychainOnly, unavailable }

    /// Diagnostic only. Not shown to the person.
    nonisolated(unsafe) private(set) static var protection: Protection = .keychainOnly

    private static let service = "com.inly.hub.vault"
    private static let tokenAccount = "inly.hmac.se.v1"

    static func wrap(_ secret: Data) -> Data? {
        #if targetEnvironment(simulator)
        protection = .keychainOnly
        return nil
        #else
        let read = readToken()
        switch InlyBackupDecisions.enclavePlan(read.kind, purpose: .wrap) {
        case .leaveAlone:
            protection = .unavailable
            return nil
        case .useExisting:
            guard case .found(let token) = read, let privateKey = existingKey(token) else {
                protection = .unavailable
                return nil
            }
            return seal(secret, with: privateKey)
        case .create:
            guard let created = try? SecureEnclave.P256.KeyAgreement.PrivateKey() else {
                protection = .keychainOnly
                return nil
            }
            guard saveToken(created.dataRepresentation) else {
                protection = .keychainOnly
                return nil
            }
            return seal(secret, with: created)
        }
        #endif
    }

    static func unwrap(_ encoded: Data) -> Data? {
        #if targetEnvironment(simulator)
        protection = .keychainOnly
        return nil
        #else
        let read = readToken()
        guard InlyBackupDecisions.enclavePlan(read.kind, purpose: .unwrap) == .useExisting,
              case .found(let token) = read,
              let privateKey = existingKey(token),
              let wrapped = try? JSONDecoder().decode(InlyWrappedKey.self, from: encoded) else {
            protection = read.kind == .failed ? .unavailable : .keychainOnly
            return nil
        }
        guard let ephemeral = try? P256.KeyAgreement.PublicKey(x963Representation: wrapped.ephemeralPublic),
              let shared = try? privateKey.sharedSecretFromKeyAgreement(with: ephemeral),
              let opened = InlyKeyWrap.open(ciphertext: wrapped.ciphertext, shared: shared, ephemeral: wrapped.ephemeralPublic, version: wrapped.version ?? 1) else {
            protection = read.kind == .failed ? .unavailable : .keychainOnly
            return nil
        }
        protection = .secureEnclave
        return opened
        #endif
    }

    #if !targetEnvironment(simulator)
    private static func seal(_ secret: Data, with privateKey: SecureEnclave.P256.KeyAgreement.PrivateKey) -> Data? {
        guard let wrapped = InlyKeyWrap.wrap(secret: secret, to: privateKey.publicKey),
              let encoded = try? JSONEncoder().encode(wrapped) else {
            protection = .unavailable
            return nil
        }
        protection = .secureEnclave
        return encoded
    }

    private static func existingKey(_ token: Data) -> SecureEnclave.P256.KeyAgreement.PrivateKey? {
        try? SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: token)
    }

    private enum TokenRead {
        case found(Data)
        case missing
        case failed(OSStatus)
        var kind: InlyBackupDecisions.Read {
            switch self {
            case .found: return .found
            case .missing: return .notFound
            case .failed: return .failed
            }
        }
    }

    private static func readToken() -> TokenRead {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: tokenAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        if status == errSecSuccess, let data = out as? Data { return .found(data) }
        if status == errSecItemNotFound { return .missing }
        return .failed(status)
        #else
        return .missing
        #endif
    }

    /// Update in place. Add only when the item is absent. Never delete the existing reference.
    @discardableResult
    private static func saveToken(_ data: Data) -> Bool {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: tokenAccount
        ]
        switch readToken() {
        case .found:
            let attrs: [String: Any] = [kSecValueData as String: data]
            return SecItemUpdate(query as CFDictionary, attrs as CFDictionary) == errSecSuccess
        case .missing:
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        case .failed:
            return false
        }
        #else
        return false
        #endif
    }
    #endif
}
