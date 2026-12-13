// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// CONCEPT (Dec 13 2026): on-phone verification of a member card's signed seal record. Public Inly Hub only.
// CryptoKit only (iOS 26+; Hub targets iOS 27, so ML-DSA-65 is available): Curve25519.Signing (Ed25519) AND MLDSA65.
// Hybrid, no fallback: BOTH signatures must verify. If either is missing, short, wrong or bad, the card is rejected.
// So a forger has to break Ed25519 and ML-DSA-65, and a future quantum computer alone cannot forge a card.
// Pure and local: no network, no UI, no prompts, no storage. The photo-to-dot-code reader (waiting on Research's
// phone-photo test) calls `verify(record:)` later; nothing calls it yet.
#if !INLY_ADMIN
import CryptoKit
import Foundation

nonisolated enum CardSealVerdict: Equatable, Sendable {
    /// Signed by a key Inly published, with the record's own fields unchanged. `keyID` is the key that signed it.
    case genuine(keyID: String)
    case rejected(CardSealRejection)
    var isGenuine: Bool { if case .genuine = self { return true } else { return false } }
}

/// Why a record was refused. For tests and logs only; the app never shows it, a failed seal is simply "not genuine".
nonisolated enum CardSealRejection: Equatable, Sendable {
    case malformed(CardSealRecord.FormatError)
    case unknownKey
    case revokedKey
    case badSignatureLength
    case badEd25519
    case badMLDSA65
    case badBothSignatures
}

nonisolated struct CardSealVerifier: Sendable {
    let ring: CardSealKeyRing

    init(ring: CardSealKeyRing) { self.ring = ring }

    /// The verifier over the bundled public key list.
    static func bundled(_ bundle: Bundle = .main) -> CardSealVerifier { CardSealVerifier(ring: .loadBundled(bundle)) }

    func verify(record: CardSealRecord) -> CardSealVerdict {
        let message: Data
        do { message = try record.signingBytes() }
        catch let e as CardSealRecord.FormatError { return .rejected(.malformed(e)) }
        catch { return .rejected(.malformed(.notCanonical)) }

        guard let key = ring.key(for: record.keyID) else { return .rejected(.unknownKey) }
        guard !key.revoked else { return .rejected(.revokedKey) }
        guard record.ed25519Signature.count == CardSealRecord.ed25519SignatureLength,
              record.mldsa65Signature.count == CardSealRecord.mldsa65SignatureLength else {
            return .rejected(.badSignatureLength)
        }
        // Both checks always run and both must pass (hybrid; never either-or).
        guard let edKey = try? Curve25519.Signing.PublicKey(rawRepresentation: key.ed25519),
              let pqKey = try? MLDSA65.PublicKey(rawRepresentation: key.mldsa65) else { return .rejected(.unknownKey) }
        let edOK = edKey.isValidSignature(record.ed25519Signature, for: message)
        let pqOK = pqKey.isValidSignature(record.mldsa65Signature, for: message)
        switch (edOK, pqOK) {
        case (true, true): return .genuine(keyID: key.keyID)
        case (false, true): return .rejected(.badEd25519)
        case (true, false): return .rejected(.badMLDSA65)
        case (false, false): return .rejected(.badBothSignatures)
        }
    }

    /// Parses the signed JSON (what the dot-code reader will produce) and verifies it.
    func verify(signedJSON: Data) -> CardSealVerdict {
        do { return verify(record: try CardSealRecord(signedJSON: signedJSON)) }
        catch let e as CardSealRecord.FormatError { return .rejected(.malformed(e)) }
        catch { return .rejected(.malformed(.notCanonical)) }
    }
}
#endif
