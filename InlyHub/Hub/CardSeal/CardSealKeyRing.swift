// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// CONCEPT (Dec 13 2026): the public keys Hub trusts for card seals, keyed by key ID so keys can rotate.
// PUBLIC keys only. The private signing keys live on Inly's servers (Inly Security) and are never in the app.
// File: CardSealPublicKeys.json in the app bundle. Hybrid only: every key entry carries BOTH an Ed25519 and an
// ML-DSA-65 public key, or the whole file is refused. A bad, missing or empty file means no key verifies anything
// (fails closed); it never falls back to a weaker check.
#if !INLY_ADMIN
import Foundation

nonisolated struct CardSealPublicKey: Equatable, Sendable {
    static let ed25519Length = 32
    static let mldsa65Length = 1952   // FIPS 204 ML-DSA-65 public key
    let keyID: String
    let ed25519: Data
    let mldsa65: Data
    /// A compromised key: kept in the list so its cards fail on purpose instead of "unknown key".
    let revoked: Bool
}

nonisolated struct CardSealKeyRing: Equatable, Sendable {
    nonisolated enum LoadError: Error, Equatable, Sendable {
        case unreadable, unsupportedVersion, badKeyID, duplicateKeyID, badKeyLength, badBase64, placeholderHasKeyMaterial
    }

    private(set) var keys: [String: CardSealPublicKey]
    /// True when the file carries the clearly marked slot for Security's production key but nothing is filled in yet.
    private(set) var hasEmptyProductionSlot: Bool

    init(keys: [CardSealPublicKey] = [], hasEmptyProductionSlot: Bool = false) {
        var d: [String: CardSealPublicKey] = [:]
        for k in keys { d[k.keyID] = k }
        self.keys = d
        self.hasEmptyProductionSlot = hasEmptyProductionSlot
    }

    static let empty = CardSealKeyRing()
    static let resourceName = "CardSealPublicKeys"

    func key(for keyID: String) -> CardSealPublicKey? { keys[keyID] }

    // MARK: JSON (version 1)
    // { "version": 1, "keys": [ { "keyID": "...", "ed25519": "<base64 32 bytes>", "mldsa65": "<base64 1952 bytes>",
    //                              "revoked": false }, { "keyID": "...", "placeholder": true } ] }

    private struct File: Decodable { let version: Int; let keys: [Entry] }
    private struct Entry: Decodable {
        let keyID: String
        let ed25519: String?
        let mldsa65: String?
        let revoked: Bool?
        let placeholder: Bool?
    }

    static func parse(json: Data) throws -> CardSealKeyRing {
        let file: File
        do { file = try JSONDecoder().decode(File.self, from: json) } catch { throw LoadError.unreadable }
        guard file.version == 1 else { throw LoadError.unsupportedVersion }
        var out: [CardSealPublicKey] = []
        var seen = Set<String>()
        var slot = false
        for e in file.keys {
            guard !e.keyID.isEmpty, e.keyID.utf8.count <= 32, e.keyID.utf8.allSatisfy({
                (0x30...0x39).contains($0) || (0x61...0x7A).contains($0) || $0 == 0x2E || $0 == 0x2D || $0 == 0x5F
            }) else { throw LoadError.badKeyID }
            guard seen.insert(e.keyID).inserted else { throw LoadError.duplicateKeyID }
            if e.placeholder == true {
                // The marked slot for the production key. It never verifies anything.
                guard (e.ed25519 ?? "").isEmpty, (e.mldsa65 ?? "").isEmpty else { throw LoadError.placeholderHasKeyMaterial }
                slot = true
                continue
            }
            guard let ed = e.ed25519, let pq = e.mldsa65,
                  let edData = Data(base64Encoded: ed), let pqData = Data(base64Encoded: pq) else { throw LoadError.badBase64 }
            guard edData.count == CardSealPublicKey.ed25519Length, pqData.count == CardSealPublicKey.mldsa65Length else {
                throw LoadError.badKeyLength
            }
            out.append(CardSealPublicKey(keyID: e.keyID, ed25519: edData, mldsa65: pqData, revoked: e.revoked ?? false))
        }
        return CardSealKeyRing(keys: out, hasEmptyProductionSlot: slot)
    }

    /// The ring shipped in the app bundle. Missing or invalid file = empty ring (everything fails closed).
    static func loadBundled(_ bundle: Bundle = .main) -> CardSealKeyRing {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let ring = try? parse(json: data) else { return .empty }
        return ring
    }
}
#endif
