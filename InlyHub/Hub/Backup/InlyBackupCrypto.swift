// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public backup sealing and the 30-day memory window. CryptoKit only. Nothing here is logged.

import CryptoKit
import Foundation

nonisolated struct InlyBackupSnapshot: Codable, Equatable, Sendable {
    var revision: Int
    var savedAt: Date
    var journal: [String]
    var chats: [InlyBackupChat]
    var memories: [InlyBackupMemory]
    var sealedPrefs: Data
}

nonisolated struct InlyBackupChat: Codable, Equatable, Sendable {
    var title: String
    var lines: [String]
}

nonisolated struct InlyBackupMemory: Codable, Equatable, Sendable {
    var id: String
    var text: String
    var forgottenAt: Date?
}

nonisolated enum InlyBackupCrypto {
    static let recordStem = "hub-backup"

    static func boxKey(_ key: SymmetricKey) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("inly.hub.backup.box.v1".utf8), outputByteCount: 32)
    }

    static func recordName(key: SymmetricKey) -> String {
        let nameKey = HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("inly.hub.backup.name.v1".utf8), outputByteCount: 32)
        let mac = HMAC<SHA256>.authenticationCode(for: Data(recordStem.utf8), using: nameKey)
        return "hb-" + Data(mac).prefix(20).map { String(format: "%02x", $0) }.joined()
    }

    static func seal(_ snapshot: InlyBackupSnapshot, key: SymmetricKey) -> Data? {
        guard let plain = try? JSONEncoder().encode(snapshot) else { return nil }
        let name = recordName(key: key)
        return try? ChaChaPoly.seal(plain, using: boxKey(key), authenticating: Data(name.utf8)).combined
    }

    static func open(_ box: Data, key: SymmetricKey) -> InlyBackupSnapshot? {
        let name = recordName(key: key)
        guard let sealed = try? ChaChaPoly.SealedBox(combined: box),
              let plain = try? ChaChaPoly.open(sealed, using: boxKey(key), authenticating: Data(name.utf8)) else { return nil }
        return try? JSONDecoder().decode(InlyBackupSnapshot.self, from: plain)
    }

    static func wrapBackupKey(_ backup: SymmetricKey, recovery: SymmetricKey) -> Data? {
        let raw = backup.withUnsafeBytes { Data($0) }
        let kek = HKDF<SHA256>.deriveKey(inputKeyMaterial: recovery, info: Data("inly.hub.backup.recovery.v1".utf8), outputByteCount: 32)
        return try? ChaChaPoly.seal(raw, using: kek, authenticating: Data("inly.hub.backup.recovery.aad.v1".utf8)).combined
    }

    static func unwrapBackupKey(_ box: Data, recovery: SymmetricKey) -> SymmetricKey? {
        let kek = HKDF<SHA256>.deriveKey(inputKeyMaterial: recovery, info: Data("inly.hub.backup.recovery.v1".utf8), outputByteCount: 32)
        guard let sealed = try? ChaChaPoly.SealedBox(combined: box),
              let raw = try? ChaChaPoly.open(sealed, using: kek, authenticating: Data("inly.hub.backup.recovery.aad.v1".utf8)),
              raw.count == 32 else { return nil }
        return SymmetricKey(data: raw)
    }

    static func randomKey() -> SymmetricKey { SymmetricKey(size: .bits256) }

    static func displayRecoveryKey(_ key: SymmetricKey) -> String {
        let raw = key.withUnsafeBytes { Data($0) }
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ234567")
        var bits = 0
        var value = 0
        var out = ""
        for byte in raw {
            value = (value << 8) | Int(byte)
            bits += 8
            while bits >= 5 {
                out.append(alphabet[(value >> (bits - 5)) & 31])
                bits -= 5
            }
        }
        if bits > 0 { out.append(alphabet[(value << (5 - bits)) & 31]) }
        return stride(from: 0, to: out.count, by: 4).map { i in
            let start = out.index(out.startIndex, offsetBy: i)
            let end = out.index(start, offsetBy: min(4, out.distance(from: start, to: out.endIndex)))
            return String(out[start..<end])
        }.joined(separator: " ")
    }

    static func recoveryKey(from display: String) -> SymmetricKey? {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ234567")
        let cleaned = display.uppercased().filter { alphabet.contains($0) }
        guard !cleaned.isEmpty else { return nil }
        var bits = 0
        var value = 0
        var raw = Data()
        for ch in cleaned {
            guard let index = alphabet.firstIndex(of: ch) else { return nil }
            value = (value << 5) | index
            bits += 5
            if bits >= 8 {
                raw.append(UInt8((value >> (bits - 8)) & 255))
                bits -= 8
            }
        }
        guard raw.count >= 32 else { return nil }
        return SymmetricKey(data: raw.prefix(32))
    }
}

nonisolated enum InlyForgotten {
    static let window: TimeInterval = 30 * 24 * 60 * 60

    static func isRecoverable(forgottenAt: Date?, now: Date) -> Bool {
        guard let forgottenAt else { return false }
        return now.timeIntervalSince(forgottenAt) < window
    }

    static func isExpired(forgottenAt: Date?, now: Date) -> Bool {
        guard let forgottenAt else { return false }
        return now.timeIntervalSince(forgottenAt) >= window
    }
}

nonisolated struct InlyWrappedKey: Codable, Equatable, Sendable {
    var ephemeralPublic: Data
    var ciphertext: Data
}

nonisolated enum InlyKeyWrap {
    private static let salt = Data("inly.hub.vault.wrap.salt.v1".utf8)
    private static let info = Data("inly.hub.vault.wrap.v1".utf8)

    static func wrap(secret: Data, to publicKey: P256.KeyAgreement.PublicKey) -> InlyWrappedKey? {
        guard let ephemeral = try? P256.KeyAgreement.PrivateKey(),
              let shared = try? ephemeral.sharedSecretFromKeyAgreement(with: publicKey) else { return nil }
        let kek = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt, sharedInfo: info, outputByteCount: 32)
        guard let sealed = try? AES.GCM.seal(secret, using: kek).combined else { return nil }
        return InlyWrappedKey(ephemeralPublic: ephemeral.publicKey.x963Representation, ciphertext: sealed)
    }

    static func unwrap(_ wrapped: InlyWrappedKey, using privateKey: P256.KeyAgreement.PrivateKey) -> Data? {
        guard let ephemeral = try? P256.KeyAgreement.PublicKey(x963Representation: wrapped.ephemeralPublic),
              let shared = try? privateKey.sharedSecretFromKeyAgreement(with: ephemeral) else { return nil }
        let kek = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt, sharedInfo: info, outputByteCount: 32)
        guard let box = try? AES.GCM.SealedBox(combined: wrapped.ciphertext) else { return nil }
        return try? AES.GCM.open(box, using: kek)
    }
}

nonisolated enum InlyVaultMigration {
    static let wrappedMagic = Data("SEW1".utf8)

    static func storedForm(legacyKey: Data, wrap: (Data) -> Data?) -> Data {
        guard legacyKey.count == 32, let wrapped = wrap(legacyKey) else { return legacyKey }
        return wrappedMagic + wrapped
    }

    static func open(stored: Data, unwrap: (Data) -> Data?) -> Data? {
        if stored.starts(with: wrappedMagic) {
            return unwrap(Data(stored.dropFirst(wrappedMagic.count)))
        }
        return stored.count == 32 ? stored : nil
    }
}
