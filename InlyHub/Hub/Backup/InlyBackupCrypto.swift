// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public backup sealing and the 30-day memory window. CryptoKit only. Nothing here is logged.

import CryptoKit
import Foundation

nonisolated struct InlyBackupSnapshot: Codable, Equatable, Sendable {
    static let formatVersion = 2
    var formatVersion: Int = InlyBackupSnapshot.formatVersion
    var revision: Int
    var savedAt: Date
    var journal: [InlyBackupJournal]
    var chats: [InlyBackupChat]
    var memories: [InlyBackupMemory]
    var learned: [InlyBackupMemory]
    /// Preferences opened on this iPhone, then sealed inside the backup. Empty when they could not be opened.
    var prefs: [InlyPrefBlob]
}

nonisolated struct InlyBackupJournal: Codable, Equatable, Sendable {
    var text: String
    var date: Date
    var source: String
}

nonisolated struct InlyBackupLine: Codable, Equatable, Sendable {
    var role: String
    var text: String
    var date: Date
}

nonisolated struct InlyBackupChat: Codable, Equatable, Sendable {
    var title: String
    var startedAt: Date
    var lines: [InlyBackupLine]
}

nonisolated struct InlyBackupMemory: Codable, Equatable, Sendable {
    var id: String
    var text: String
    var forgottenAt: Date?
    var kind: String? = nil
}

nonisolated struct InlyPrefBlob: Codable, Equatable, Sendable {
    var name: String
    var bytes: Data
}

nonisolated enum InlyBackupCrypto {
    /// One record in the person's private database. The name does not depend on the backup key.
    static let recordName = "inly-hub-backup"
    /// Crockford base32. 32 symbols, so a 5-bit index is always in range.
    static let recoverySymbols = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    static func boxKey(_ key: SymmetricKey) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("inly.hub.backup.box.v2".utf8), outputByteCount: 32)
    }

    static func aad(revision: Int) -> Data {
        var data = Data("inly.hub.backup.aad.v2".utf8)
        var rev = Int64(revision).bigEndian
        withUnsafeBytes(of: &rev) { data.append(contentsOf: $0) }
        data.append(contentsOf: Data(recordName.utf8))
        return data
    }

    static func nextRevision(highWater: Int) -> Int { highWater + 1 }

    static func accepts(revision: Int, highWater: Int) -> Bool { revision >= highWater }

    static func shouldUpload(localEmpty: Bool, serverHasRecord: Bool) -> Bool {
        !(localEmpty && serverHasRecord)
    }

    static func mayUpload(enabled: Bool, noticeSeen: Bool, pendingDelete: Bool) -> Bool {
        enabled && noticeSeen && !pendingDelete
    }

    /// A chat or journal line that quotes an Apple Health reading. Those lines stay on this iPhone.
    static func backsUp(text: String, tagged: Bool) -> Bool {
        !tagged && !quotesHealth(text)
    }

    static func quotesHealth(_ text: String) -> Bool {
        let markers = [
            "Apple Health on this iPhone",
            "From Apple Health",
            "Here's what this iPhone has:"
        ]
        return markers.contains { text.localizedCaseInsensitiveContains($0) }
    }

    static func withoutHealthChats(_ chats: [InlyBackupChat]) -> [InlyBackupChat] {
        chats.filter { chat in !chat.lines.contains { quotesHealth($0.text) } }
    }

    static func withoutHealthJournal(_ rows: [InlyBackupJournal]) -> [InlyBackupJournal] {
        rows.filter { !quotesHealth($0.text) }
    }

    static func seal(_ snapshot: InlyBackupSnapshot, key: SymmetricKey) -> Data? {
        guard let plain = try? JSONEncoder().encode(snapshot) else { return nil }
        return try? ChaChaPoly.seal(plain, using: boxKey(key), authenticating: aad(revision: snapshot.revision)).combined
    }

    static func open(_ box: Data, key: SymmetricKey, revision: Int) -> InlyBackupSnapshot? {
        guard let sealed = try? ChaChaPoly.SealedBox(combined: box),
              let plain = try? ChaChaPoly.open(sealed, using: boxKey(key), authenticating: aad(revision: revision)),
              let snapshot = try? JSONDecoder().decode(InlyBackupSnapshot.self, from: plain),
              snapshot.revision == revision else { return nil }
        return snapshot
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
        let body = encodeBase32(raw) + String(recoverySymbols[checksum(raw)])
        return stride(from: 0, to: body.count, by: 4).map { i in
            let start = body.index(body.startIndex, offsetBy: i)
            let end = body.index(start, offsetBy: min(4, body.distance(from: start, to: body.endIndex)))
            return String(body[start..<end])
        }.joined(separator: " ")
    }

    static func recoveryKey(from display: String) -> SymmetricKey? {
        let cleaned = Array(normalizeRecovery(display))
        guard cleaned.count >= 2 else { return nil }
        let check = cleaned.last
        let payload = String(cleaned.dropLast())
        guard let raw = decodeBase32(payload), raw.count >= 32 else { return nil }
        let key = Data(raw.prefix(32))
        guard recoverySymbols[checksum(key)] == check else { return nil }
        return SymmetricKey(data: key)
    }

    static func encodeBase32(_ data: Data) -> String {
        var bits = 0
        var value = 0
        var out = ""
        for byte in data {
            value = (value << 8) | Int(byte)
            bits += 8
            while bits >= 5 {
                out.append(recoverySymbols[(value >> (bits - 5)) & 31])
                bits -= 5
            }
        }
        if bits > 0 { out.append(recoverySymbols[(value << (5 - bits)) & 31]) }
        return out
    }

    static func checksum(_ data: Data) -> Int {
        let digest = Array(SHA256.hash(data: data))
        return Int(digest.first ?? 0) & 31
    }

    private static func normalizeRecovery(_ display: String) -> String {
        var out = ""
        for ch in display.uppercased() {
            switch ch {
            case "I", "L": out.append("1")
            case "O": out.append("0")
            case " ", "-": continue
            default:
                if recoverySymbols.contains(ch) { out.append(ch) }
            }
        }
        return out
    }

    private static func decodeBase32(_ text: String) -> Data? {
        var bits = 0
        var value = 0
        var raw = Data()
        for ch in text {
            guard let index = recoverySymbols.firstIndex(of: ch) else { return nil }
            value = (value << 5) | index
            bits += 5
            if bits >= 8 {
                raw.append(UInt8((value >> (bits - 8)) & 255))
                bits -= 8
            }
        }
        return raw
    }
}

/// Public iCloud backup choice. Off until the person opts in.
/// Someone who already saw the notice and left backup on keeps that setting.
nonisolated struct InlyBackupInstall: Equatable {
    /// Nil when the setting has never been written.
    var enabled: Bool?
    var noticeSeen: Bool
}

nonisolated struct InlyBackupChoice: Equatable {
    var enabled: Bool
    var noticeSeen: Bool
    var uploads: Bool
}

nonisolated enum InlyBackupOptIn {
    static func migrate(_ install: InlyBackupInstall) -> InlyBackupChoice {
        if install.noticeSeen, install.enabled == true {
            return InlyBackupChoice(enabled: true, noticeSeen: true, uploads: true)
        }
        if install.noticeSeen {
            return InlyBackupChoice(enabled: false, noticeSeen: true, uploads: false)
        }
        return InlyBackupChoice(enabled: false, noticeSeen: false, uploads: false)
    }

    static func optIn() -> InlyBackupChoice {
        InlyBackupChoice(enabled: true, noticeSeen: true, uploads: true)
    }

    static func dismiss() -> InlyBackupChoice {
        InlyBackupChoice(enabled: false, noticeSeen: true, uploads: false)
    }
}

nonisolated enum InlyBackupDecisions {
    enum Read: Equatable, Error { case found, notFound, failed }
    enum KeyPlan: Equatable { case useExisting, createNew, retryLater }
    enum StorePlan: Equatable { case add, update, abort }
    enum EnclavePurpose: Equatable { case wrap, unwrap }
    enum EnclavePlan: Equatable { case useExisting, create, leaveAlone }
    enum RestoreMark: Equatable { case restored, confirmedNone, notReady }
    enum SwitchEvent: Equatable { case userOn, userOff, confirmOff, cancelOff }
    struct SwitchState: Equatable { var on: Bool; var asking: Bool; var deleting: Bool }

    /// True only while this save still owns the launch. Checked immediately before the CloudKit write.
    static func mayCommitSave(mine: Int, runID: Int, enabled: Bool, pendingDelete: Bool, pendingErase: Bool) -> Bool {
        mine == runID && enabled && !pendingDelete && !pendingErase
    }

    /// A write that already landed after Off or Delete All must be removed, even if the delete flag was cleared.
    static func mustDropStaleSave(wrote: Bool, mine: Int, runID: Int, enabled: Bool, pendingDelete: Bool, pendingErase: Bool) -> Bool {
        wrote && !mayCommitSave(mine: mine, runID: runID, enabled: enabled, pendingDelete: pendingDelete, pendingErase: pendingErase)
    }

    static func keyPlan(_ read: Read) -> KeyPlan {
        switch read {
        case .found: return .useExisting
        case .notFound: return .createNew
        case .failed: return .retryLater
        }
    }

    static func storePlan(_ read: Read) -> StorePlan {
        switch read {
        case .found: return .update
        case .notFound: return .add
        case .failed: return .abort
        }
    }

    static func enclavePlan(_ read: Read, purpose: EnclavePurpose) -> EnclavePlan {
        switch (purpose, read) {
        case (.unwrap, .found): return .useExisting
        case (.unwrap, _): return .leaveAlone
        case (.wrap, .found): return .useExisting
        case (.wrap, .notFound): return .create
        case (.wrap, .failed): return .leaveAlone
        }
    }

    static func markRestoreTried(_ mark: RestoreMark) -> Bool {
        switch mark {
        case .restored, .confirmedNone: return true
        case .notReady: return false
        }
    }

    static func reduceSwitch(_ state: SwitchState, _ event: SwitchEvent) -> SwitchState {
        switch event {
        case .userOn: return SwitchState(on: true, asking: false, deleting: false)
        case .userOff: return SwitchState(on: true, asking: true, deleting: false)
        case .confirmOff: return SwitchState(on: false, asking: false, deleting: true)
        case .cancelOff: return SwitchState(on: true, asking: false, deleting: false)
        }
    }
}

nonisolated enum InlyKeyWipe {
    /// Zeroes this buffer in place. Returns the buffer so a test can see the zeros before it is dropped.
    static func zeroInPlace(_ bytes: inout [UInt8]) -> [UInt8] {
        for index in bytes.indices { bytes[index] = 0 }
        return bytes
    }

    static func wipe(_ bytes: inout [UInt8]) -> Bool {
        guard !bytes.isEmpty else { return false }
        let cleared = zeroInPlace(&bytes)
        let ok = cleared.count == bytes.count && cleared.allSatisfy { $0 == 0 }
        bytes.removeAll()
        return ok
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

    static func includeInBackup(forgottenAt: Date?, now: Date) -> Bool {
        !isExpired(forgottenAt: forgottenAt, now: now)
    }
}

nonisolated struct InlyWrappedKey: Codable, Equatable, Sendable {
    var ephemeralPublic: Data
    var ciphertext: Data
    /// Missing on wraps made before the ephemeral public key was mixed in. Those still open.
    var version: Int? = nil
}

nonisolated enum InlyKeyWrap {
    private static let salt = Data("inly.hub.vault.wrap.salt.v1".utf8)

    static func wrap(secret: Data, to publicKey: P256.KeyAgreement.PublicKey) -> InlyWrappedKey? {
        let ephemeral = P256.KeyAgreement.PrivateKey()
        guard let shared = try? ephemeral.sharedSecretFromKeyAgreement(with: publicKey) else { return nil }
        let pub = ephemeral.publicKey.x963Representation
        let kek = key(shared: shared, ephemeral: pub, version: 2)
        guard let sealed = try? AES.GCM.seal(secret, using: kek).combined else { return nil }
        return InlyWrappedKey(ephemeralPublic: pub, ciphertext: sealed, version: 2)
    }

    static func unwrap(_ wrapped: InlyWrappedKey, using privateKey: P256.KeyAgreement.PrivateKey) -> Data? {
        guard let ephemeral = try? P256.KeyAgreement.PublicKey(x963Representation: wrapped.ephemeralPublic),
              let shared = try? privateKey.sharedSecretFromKeyAgreement(with: ephemeral) else { return nil }
        return open(ciphertext: wrapped.ciphertext, shared: shared, ephemeral: wrapped.ephemeralPublic, version: wrapped.version ?? 1)
    }

    static func open(ciphertext: Data, shared: SharedSecret, ephemeral: Data, version: Int) -> Data? {
        let kek = key(shared: shared, ephemeral: ephemeral, version: version)
        guard let box = try? AES.GCM.SealedBox(combined: ciphertext) else { return nil }
        return try? AES.GCM.open(box, using: kek)
    }

    /// Version 2 mixes the ephemeral public key into the derivation. Version 1 opens older wraps.
    private static func key(shared: SharedSecret, ephemeral: Data, version: Int) -> SymmetricKey {
        var info = Data(version >= 2 ? "inly.hub.vault.wrap.v2".utf8 : "inly.hub.vault.wrap.v1".utf8)
        if version >= 2 { info.append(ephemeral) }
        return shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt, sharedInfo: info, outputByteCount: 32)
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
